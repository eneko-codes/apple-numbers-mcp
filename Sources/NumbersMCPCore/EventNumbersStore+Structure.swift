import Foundation

extension EventNumbersStore {

    func makeCounted(
        _ kind: Code, in container: Specifier, things: String, properties: [RecordField] = []
    ) async throws -> Int {
        let before = try await session.count(kind, of: container)
        try await session.make(kind, in: container, properties: properties)
        let after = try await session.count(kind, of: container)
        guard after == before + 1 else {
            throw ToolError.numbersFailure(
                after == before
                    ? "Numbers answered the make command without an error and created nothing: it still holds \(after) \(things)."
                    : "Numbers answered the make command but now holds \(after) \(things), not \(before + 1).")
        }
        return after
    }

    func sheet(_ document: DocumentHandle, _ number: Int, expecting expected: String? = nil) async throws -> SheetHandle {
        let count = try await session.count(NumbersTerms.sheet, of: document.specifier)
        guard number >= 1, number <= count else { throw Self.outOfRange("sheet", number, count) }
        let specifier = document.specifier.element(NumbersTerms.sheet, number)
        let name = try await session.get(specifier.property(NumbersTerms.name)).textValue ?? ""
        if let expected, !sameName(expected, name) {
            throw ToolError.nameMismatch(
                subject: "Sheet \(number) of the document '\(ToolStandard.echo(document.name))'", expected: expected, present: name)
        }
        return SheetHandle(document: document, specifier: specifier, number: number, name: name)
    }

    func table(_ sheet: SheetHandle, _ number: Int, expecting expected: String? = nil) async throws -> TableHandle {
        let count = try await session.count(NumbersTerms.table, of: sheet.specifier)
        guard number >= 1, number <= count else { throw Self.outOfRange("table", number, count) }
        let specifier = sheet.specifier.element(NumbersTerms.table, number)
        let name = try await session.get(specifier.property(NumbersTerms.name)).textValue ?? ""
        if let expected, !sameName(expected, name) {
            throw ToolError.nameMismatch(
                subject: "Table \(number) of sheet \(sheet.number) ('\(ToolStandard.echo(sheet.name))') of the document '\(ToolStandard.echo(sheet.document.name))'",
                expected: expected, present: name)
        }
        return TableHandle(sheet: sheet, specifier: specifier, number: number, name: name)
    }

    func sheetOf(_ request: Request) async throws -> SheetHandle {
        let document = try await document(request)
        let handle = try await sheet(document, request.int("sheet"), expecting: request.string("expectedSheetName"))
        request.trace.note(Place(handle).touched)
        return handle
    }

    func tableOf(_ request: Request) async throws -> TableHandle {
        let handle = try await table(
            try await sheetOf(request), request.int("table"), expecting: request.string("expectedTableName"))
        request.trace.note(Place(handle).touched)
        return handle
    }

    func renamed(_ handle: SheetHandle, to name: String) -> SheetHandle {
        SheetHandle(document: handle.document, specifier: handle.specifier, number: handle.number, name: name)
    }

    func renamed(_ handle: TableHandle, to name: String) -> TableHandle {
        TableHandle(sheet: handle.sheet, specifier: handle.specifier, number: handle.number, name: name)
    }

    static let sheetElementNames: [(key: String, kind: Code)] = [
        ("tables", NumbersTerms.table), ("shapes", ItemClass.shape.code), ("textItems", ItemClass.textItem.code),
        ("lines", ItemClass.line.code), ("images", ItemClass.image.code), ("charts", ItemClass.chart.code),
        ("groups", ItemClass.group.code), ("movies", ItemClass.movie.code), ("audioClips", ItemClass.audioClip.code),
    ]

    func sheetRow(_ sheet: Specifier, _ index: Int) async throws -> [String: Value] {
        var row: [String: Value] = ["index": .int(index)]
        do {
            row["name"] = .string((try await session.get(sheet.property(NumbersTerms.name))).textValue ?? "")
        } catch let failure as EventFailure where !failure.numbersIsLost {
            row["name"] = .string("")
        }
        for (key, kind) in Self.sheetElementNames {
            do {
                row[key] = .int(try await session.count(kind, of: sheet))
            } catch let failure as EventFailure where !failure.numbersIsLost {
                row[key] = .null
            }
        }
        return row
    }

    func listSheets(_ request: Request) async throws -> StoreResult {
        let document = try await document(request)
        let total = try await session.count(NumbersTerms.sheet, of: document.specifier)
        let offset = request.int("offset")
        let limit = request.int("limit")
        var rows: [Value] = []
        var index = offset + 1
        while index <= min(total, offset + limit) {
            rows.append(.object(try await sheetRow(document.specifier.element(NumbersTerms.sheet, index), index)))
            index += 1
        }
        return done(.object(["total": .int(total), "sheets": .array(rows)]), Place(document), request: request)
    }

    func createSheet(_ request: Request) async throws -> StoreResult {
        let document = try await document(request)
        var properties: [RecordField] = []
        if let name = request.string("name"), !name.isEmpty {
            properties.append(RecordField(NumbersTerms.name, .text(name)))
        }
        let count = try await makeCounted(NumbersTerms.sheet, in: document.specifier, things: "sheets", properties: properties)
        let row = try await sheetRow(document.specifier.element(NumbersTerms.sheet, count), count)
        let made = SheetHandle(
            document: document, specifier: document.specifier.element(NumbersTerms.sheet, count), number: count,
            name: row["name"]?.stringValue ?? "")
        return done(.object(row), Place(made), request: request)
    }

    func updateSheet(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let document = handle.document.specifier
        let sheet = handle.specifier
        if let name = request.string("name") { try await session.set(sheet.property(NumbersTerms.name), to: .text(name)) }
        if request.bool("active") {
            try await session.set(document.property(NumbersTerms.activeSheet.code), to: .specifier(sheet))
        }
        let found = try await session.get(sheet.property(NumbersTerms.name)).textValue
        if let name = request.string("name"), found != name {
            throw ToolError.numbersFailure("Numbers accepted the new name but reads back a different one.")
        }
        if request.bool("active") {
            guard case .specifier(let active) = try await session.get(document.property(NumbersTerms.activeSheet.code)),
                try await session.get(active.property(NumbersTerms.name)).textValue == found
            else { throw ToolError.numbersFailure("Numbers accepted the command but another sheet is still active.") }
        }
        return done(
            .object(try await sheetRow(sheet, handle.number)), Place(renamed(handle, to: found ?? handle.name)), request: request)
    }

    func deleteSheet(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let document = handle.document.specifier
        let record = try await sheetRow(handle.specifier, handle.number)
        let before = try await session.count(NumbersTerms.sheet, of: document)
        try await session.delete(handle.specifier)
        guard try await session.count(NumbersTerms.sheet, of: document) == before - 1 else {
            throw ToolError.numbersFailure("Numbers accepted the command but the sheet is still there.")
        }
        return done(.object(record), Place(handle), request: request)
    }

    func tableRow(_ table: Specifier, _ index: Int) async throws -> [String: Value] {
        let names = ["name", "rowCount", "columnCount", "headerRowCount", "headerColumnCount", "footerRowCount"]
        let definitions = NumbersTerms.tableProperties.filter { names.contains($0.name) }
        let values = try await session.readProperties(definitions, of: table)
        var row: [String: Value] = ["index": .int(index)]
        for definition in definitions { row[definition.name] = json(values[definition.name] ?? .missing, kind: definition.kind) }
        if row["name"] == .null { row["name"] = .string("") }
        return row
    }

    func tableRecord(_ table: Specifier, _ index: Int) async throws -> [String: Value] {
        var record = try await tableRow(table, index)
        let rest = NumbersTerms.tableProperties.filter { record[$0.name] == nil } + NumbersTerms.itemFrameProperties
        let values = try await session.readProperties(rest, of: table)
        for definition in rest { record[definition.name] = json(values[definition.name] ?? .missing, kind: definition.kind) }
        for reference in [NumbersTerms.tableCellRange, NumbersTerms.tableSelectionRange] {
            if case .specifier(let range)? = try? await session.get(table.property(reference.code)) {
                record[reference.name] = (try? await session.get(range.property(NumbersTerms.name)).textValue).map(Value.string) ?? .null
            }
        }
        return record
    }

    func listTables(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let total = try await session.count(NumbersTerms.table, of: handle.specifier)
        let offset = request.int("offset")
        let limit = request.int("limit")
        var rows: [Value] = []
        var index = offset + 1
        while index <= min(total, offset + limit) {
            rows.append(.object(try await tableRow(handle.specifier.element(NumbersTerms.table, index), index)))
            index += 1
        }
        return done(.object(["total": .int(total), "tables": .array(rows)]), Place(handle), request: request)
    }

    func getTable(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        return done(.object(try await tableRecord(handle.specifier, handle.number)), Place(handle), request: request)
    }

    static let tableDefinitions = NumbersTerms.tableProperties + NumbersTerms.itemFrameProperties
    static let tableOrder = [
        "rowCount", "columnCount", "headerRowCount", "headerColumnCount", "footerRowCount", "name", "filtered",
        "headerRowsFrozen", "headerColumnsFrozen", "locked", "width", "height", "position",
    ]

    func tableAssignments(_ properties: [String: Value]) throws -> [(PropertyDefinition, EventValue)] {
        try Self.tableOrder.compactMap { key in
            guard let value = properties[key], let definition = Self.tableDefinitions.first(where: { $0.name == key })
            else { return nil }
            guard let encoded = encode(value, as: definition.kind) else {
                throw ToolError.badArgument(name: key, reason: "the value for '\(key)' is not one Numbers accepts.")
            }
            return (definition, encoded)
        }
    }

    func verifyTable(_ table: Specifier, _ properties: [String: Value]) async throws {
        let record = try await tableRecord(table, 0)
        let differing = properties.filter { key, value in !Self.same(value, record[key] ?? .null) }.keys.sorted()
        guard differing.isEmpty else { throw Self.difference(differing) }
    }

    func createTable(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let properties = request.object("properties")
        let fields = try tableAssignments(properties).map { RecordField($0.0.code, $0.1) }
        let count = try await makeCounted(NumbersTerms.table, in: handle.specifier, things: "tables", properties: fields)
        let created = handle.specifier.element(NumbersTerms.table, count)
        do {
            try await verifyTable(created, properties)
        } catch let failure as ToolError {
            throw ToolError.numbersFailure("Numbers made table \(count) of this sheet, so do not make it again, but \(failure.message)")
        }
        let record = try await tableRecord(created, count)
        let made = TableHandle(sheet: handle, specifier: created, number: count, name: record["name"]?.stringValue ?? "")
        return done(.object(record), Place(made), request: request)
    }

    func updateTable(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let properties = request.object("properties")
        let (rows, columns) = try await sizes(handle.specifier)
        if let smaller = properties["rowCount"]?.intValue, smaller < rows {
            throw ToolError.badArgument(
                name: "rowCount",
                reason: "\(smaller) is fewer than the table's \(rows) rows, and updating never removes rows. Call numbers_delete_rows to remove rows with their cells.")
        }
        if let smaller = properties["columnCount"]?.intValue, smaller < columns {
            throw ToolError.badArgument(
                name: "columnCount",
                reason: "\(smaller) is fewer than the table's \(columns) columns, and updating never removes columns. Call numbers_delete_columns to remove columns with their cells.")
        }
        for (definition, value) in try tableAssignments(properties) {
            try await session.set(handle.specifier.property(definition.code), to: value)
        }
        try await verifyTable(handle.specifier, properties)
        let record = try await tableRecord(handle.specifier, handle.number)
        return done(
            .object(record), Place(renamed(handle, to: record["name"]?.stringValue ?? handle.name)), request: request)
    }

    func deleteTable(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let record = try await tableRow(handle.specifier, handle.number)
        let before = try await session.count(NumbersTerms.table, of: handle.sheet.specifier)
        try await session.delete(handle.specifier)
        guard try await session.count(NumbersTerms.table, of: handle.sheet.specifier) == before - 1 else {
            throw ToolError.numbersFailure("Numbers accepted the command but the table is still there.")
        }
        return done(.object(record), Place(handle), request: request)
    }

    func sizes(_ table: Specifier) async throws -> (rows: Int, columns: Int) {
        (try await session.count(NumbersTerms.row, of: table), try await session.count(NumbersTerms.column, of: table))
    }

    func sizeValue(_ table: Specifier, adding extra: [String: Value] = [:]) async throws -> Value {
        let (rows, columns) = try await sizes(table)
        return .object(extra.merging(["rowCount": .int(rows), "columnCount": .int(columns)]) { first, _ in first })
    }

    func addLines(_ request: Request, rows: Bool) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let kind = rows ? NumbersTerms.row : NumbersTerms.column
        let before = try await session.count(kind, of: table)
        let reference = request.int(rows ? "row" : "column")
        guard reference >= 1, reference <= before else { throw Self.outOfRange(rows ? "row" : "column", reference, before) }
        let count = request.int("count")
        let later = request.string("side") == (rows ? "below" : "after")
        let command =
            rows
            ? (later ? NumbersTerms.Commands.addRowBelow : NumbersTerms.Commands.addRowAbove)
            : (later ? NumbersTerms.Commands.addColumnAfter : NumbersTerms.Commands.addColumnBefore)
        for _ in 0..<count {
            try await session.send(command.event(direct: .specifier(table.element(kind, reference))))
        }
        let after = try await session.count(kind, of: table)
        guard after == before + count else {
            throw ToolError.numbersFailure(
                "Numbers accepted the command but the table has \(after) \(rows ? "rows" : "columns"), not \(before + count).")
        }
        return done(
            try await sizeValue(table, adding: [
                "added": .int(count), "nextTo": .string("\(rows ? "row" : "column") \(reference)"),
                "side": .string(request.string("side") ?? ""),
            ]), Place(handle, detail: "\(rows ? "row" : "column") \(reference)"), request: request, count: count)
    }

    func removeLines(_ request: Request, rows: Bool) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let kind = rows ? NumbersTerms.row : NumbersTerms.column
        let before = try await session.count(kind, of: table)
        let first = request.int(rows ? "firstRow" : "firstColumn")
        let last = request.int(rows ? "lastRow" : "lastColumn")
        guard first >= 1, last <= before else { throw Self.outOfRange(rows ? "row" : "column", last, before) }
        for index in stride(from: last, through: first, by: -1) {
            try await session.send(NumbersTerms.Commands.remove.event(direct: .specifier(table.element(kind, index))))
        }
        let after = try await session.count(kind, of: table)
        let expected = before - (last - first + 1)
        guard after == expected else {
            throw ToolError.numbersFailure(
                "Numbers accepted the command but the table has \(after) \(rows ? "rows" : "columns"), not \(expected).")
        }
        return done(
            try await sizeValue(table, adding: ["removed": .string("\(rows ? "rows" : "columns") \(first)–\(last)")]),
            Place(handle, detail: "\(rows ? "rows" : "columns") \(first)–\(last)"), request: request, count: last - first + 1)
    }

    func resizeLines(_ request: Request, rows: Bool) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let kind = rows ? NumbersTerms.row : NumbersTerms.column
        let count = try await session.count(kind, of: table)
        let first = request.int(rows ? "firstRow" : "firstColumn")
        let last = request.int(rows ? "lastRow" : "lastColumn")
        guard first >= 1, last <= count else { throw Self.outOfRange(rows ? "row" : "column", last, count) }
        let size = request.arguments[rows ? "height" : "width"]?.doubleValue ?? 0
        let code = (rows ? NumbersTerms.rowHeight : NumbersTerms.columnWidth).code
        for index in first...last {
            try await session.set(table.element(kind, index).property(code), to: .real(size))
        }
        var sizes: [Value] = []
        for index in first...last {
            let read = try await session.get(table.element(kind, index).property(code)).realValue ?? .nan
            guard abs(read - size) <= 0.5 else {
                throw ToolError.numbersFailure(
                    "Numbers accepted the new size but \(rows ? "row" : "column") \(index) reads back \(read).")
            }
            sizes.append(.double((read * 100).rounded() / 100))
        }
        return done(
            .object([rows ? "rows" : "columns": .string("\(first)–\(last)"), rows ? "heights" : "widths": .array(sizes)]),
            Place(handle, detail: "\(rows ? "rows" : "columns") \(first)–\(last)"), request: request, count: last - first + 1)
    }
}
