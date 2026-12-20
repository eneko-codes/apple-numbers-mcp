import Foundation

extension EventNumbersStore {

    static func rangeName(_ firstRow: Int, _ firstColumn: Int, _ lastRow: Int, _ lastColumn: Int) -> String {
        "\(RangeAddress.cellName(row: firstRow, column: firstColumn)):\(RangeAddress.cellName(row: lastRow, column: lastColumn))"
    }

    struct Bounds {
        let firstRow: Int
        let firstColumn: Int
        let lastRow: Int
        let lastColumn: Int

        init(_ request: Request) {
            firstRow = request.has("firstRow") ? request.int("firstRow") : 1
            firstColumn = request.has("firstColumn") ? request.int("firstColumn") : 1
            lastRow = request.has("lastRow") ? request.int("lastRow") : request.int("firstRow")
            lastColumn = request.has("lastColumn") ? request.int("lastColumn") : request.int("firstColumn")
        }

        init(firstRow: Int, firstColumn: Int, lastRow: Int, lastColumn: Int) {
            self.firstRow = firstRow
            self.firstColumn = firstColumn
            self.lastRow = lastRow
            self.lastColumn = lastColumn
        }

        var name: String { EventNumbersStore.rangeName(firstRow, firstColumn, lastRow, lastColumn) }

        var shown: String {
            firstRow == lastRow && firstColumn == lastColumn ? RangeAddress.cellName(row: firstRow, column: firstColumn) : name
        }
    }

    func checkInside(_ table: Specifier, _ bounds: Bounds) async throws -> (rows: Int, columns: Int) {
        let (rows, columns) = try await sizes(table)
        guard bounds.firstRow >= 1, bounds.firstColumn >= 1, bounds.lastRow <= rows, bounds.lastColumn <= columns else {
            throw ToolError.badArgument(
                name: "range",
                reason:
                    "The range reaches row \(bounds.lastRow) and column \(bounds.lastColumn), and the table has \(rows) rows and \(columns) columns. Rows and columns are counted from the table's first row and column, header rows and columns included."
            )
        }
        return (rows, columns)
    }

    func rangeSpecifier(_ table: Specifier, _ bounds: Bounds) -> Specifier {
        table.named(NumbersTerms.range, bounds.name)
    }

    func cellList(_ range: Specifier, _ definition: PropertyDefinition, width: Int) async throws -> [EventValue] {
        let reply = try await session.get(range.every(NumbersTerms.cell).property(definition.code))
        let cells = reply.listValue ?? [reply]
        guard cells.count == width else {
            throw ToolError.numbersFailure("Numbers returned \(cells.count) cells for a row of \(width).")
        }
        return cells
    }

    func readFormat(_ range: Specifier, keys: [String]) async throws -> [String: Value] {
        var format: [String: Value] = [:]
        for key in keys {
            guard let definition = NumbersTerms.rangeFormatting.first(where: { $0.name == key }) else { continue }
            let reply = try await session.get(range.property(definition.code))
            format[key] = json(reply, kind: definition.kind)
        }
        return format
    }

    func readRange(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let bounds = Bounds(request)
        let (rows, columns) = try await checkInside(table, bounds)
        let width = bounds.lastColumn - bounds.firstColumn + 1
        let deadline = ContinuousClock.now + .seconds(request.int("budget"))
        let properties = request.strings("properties")
        var matrices: [String: [Value]] = Dictionary(uniqueKeysWithValues: properties.map { ($0, []) })
        var read = 0
        for row in bounds.firstRow...max(bounds.firstRow, bounds.lastRow) {
            if ContinuousClock.now >= deadline || row > bounds.lastRow { break }
            let range = table.named(NumbersTerms.range, Self.rangeName(row, bounds.firstColumn, row, bounds.lastColumn))
            for property in properties {
                guard let definition = NumbersTerms.cellProperties.first(where: { $0.name == property }) else { continue }
                let cells = try await cellList(range, definition, width: width)
                matrices[property, default: []].append(
                    .array(
                        cells.map { cell in
                            property == "value" ? cellJSON(cell) : (cell.textValue.map(Value.string) ?? .null)
                        }))
            }
            read += 1
        }
        var result: [String: Value] = ["rowCount": .int(rows), "columnCount": .int(columns), "rowsRead": .int(read)]
        if let values = matrices["value"] { result["values"] = .array(values) }
        if let values = matrices["formattedValue"] { result["formattedValues"] = .array(values) }
        if let values = matrices["formula"] { result["formulas"] = .array(values) }
        let formatKeys = request.strings("formatProperties")
        if !formatKeys.isEmpty {
            result["format"] = .object(try await readFormat(rangeSpecifier(table, bounds), keys: formatKeys))
        }
        return done(.object(result), Place(handle, detail: bounds.shown), request: request, count: read * width)
    }

    func cellEventValue(_ value: Value) throws -> EventValue? {
        switch value {
        case .null: return nil
        case .bool(let flag): return .boolean(flag)
        case .int(let number): return .integer(number)
        case .double(let number): return .real(number)
        case .string(let text): return .text(text)
        case .object(let fields):
            guard let text = fields["date"]?.stringValue, let date = appDate(text) else {
                throw ToolError.badArgument(name: "values", reason: "a date object must be {\"date\": ISO 8601}")
            }
            return .date(date)
        case .array:
            throw ToolError.badArgument(name: "values", reason: "a cell holds one value")
        }
    }

    static func flattened(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "") }

    func writeRange(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let grid = (request.arguments["values"]?.arrayValue ?? []).map { $0.arrayValue ?? [] }
        let firstRow = request.int("firstRow")
        let firstColumn = request.int("firstColumn")
        let width = grid.first?.count ?? 0
        _ = try await checkInside(
            table,
            Bounds(firstRow: firstRow, firstColumn: firstColumn, lastRow: firstRow + grid.count - 1, lastColumn: firstColumn + width - 1))
        let deadline = ContinuousClock.now + .seconds(request.int("budget"))
        var written = 0
        var skipped = 0
        var rowsTouched = 0
        var writtenCells = Set<String>()
        var complete = true
        var stoppedAt: String?
        rows: for (r, line) in grid.enumerated() {
            for (c, value) in line.enumerated() {
                guard let event = try cellEventValue(value) else {
                    skipped += 1
                    continue
                }
                let name = RangeAddress.cellName(row: firstRow + r, column: firstColumn + c)
                if ContinuousClock.now >= deadline {
                    complete = false
                    stoppedAt = name
                    break rows
                }
                try await session.set(table.named(NumbersTerms.cell, name).property(NumbersTerms.cellValue.code), to: event)
                written += 1
                writtenCells.insert("\(r),\(c)")
            }
            rowsTouched = r + 1
        }
        var differences: [Value] = []
        var differenceCount = 0
        var emptyCount = 0
        for r in 0..<rowsTouched {
            let rowNumber = firstRow + r
            let range = table.named(NumbersTerms.range, Self.rangeName(rowNumber, firstColumn, rowNumber, firstColumn + width - 1))
            let values = try await cellList(range, NumbersTerms.cellValue, width: width)
            let formulas = try await cellList(range, NumbersTerms.formula, width: width)
            for (c, asked) in grid[r].enumerated() where writtenCells.contains("\(r),\(c)") {
                let found = values[c]
                let same: Bool
                var reported = cellJSON(found)
                switch asked {
                case .string(let text) where text.hasPrefix("="):
                    same = formulas[c].textValue.map { Self.flattened($0) == Self.flattened(text) } ?? false
                    reported = formulas[c].textValue.map(Value.string) ?? .null
                case .object(let fields):
                    let wanted = fields["date"]?.stringValue.flatMap(appDate)
                    if case .date(let date) = found, let wanted { same = abs(wanted.timeIntervalSince(date)) < 1 } else { same = false }
                case .bool(let flag):
                    switch found {
                    case .boolean(let stored): same = stored == flag
                    default: same = found.realValue == (flag ? 1 : 0)
                    }
                case .int, .double:
                    if let wanted = asked.doubleValue, let stored = found.realValue, found.booleanValue == nil {
                        same = abs(wanted - stored) <= 1e-9 * max(1, abs(wanted))
                    } else {
                        same = false
                    }
                default:
                    same = Self.plain(found) == asked
                }
                if reported == .null { emptyCount += 1 }
                if !same {
                    differenceCount += 1
                    if differences.count < 20 {
                        var askedJSON = asked
                        if case .object = asked { askedJSON = asked }
                        differences.append(
                            .object([
                                "cell": .string(RangeAddress.cellName(row: rowNumber, column: firstColumn + c)),
                                "asked": Self.clipped(askedJSON), "found": Self.clipped(reported),
                            ]))
                    }
                }
            }
        }
        if written > 0, emptyCount == written {
            throw ToolError.numbersFailure(
                "Numbers accepted every cell write but reads every written cell back empty, so nothing is known to have been written.")
        }
        let touched = Bounds(firstRow: firstRow, firstColumn: firstColumn, lastRow: firstRow + grid.count - 1, lastColumn: firstColumn + width - 1)
        return done(
            .object([
                "range": .string(touched.shown),
                "cellsWritten": .int(written), "cellsSkipped": .int(skipped), "complete": .bool(complete),
                "stoppedAt": stoppedAt.map(Value.string) ?? .null, "differenceCount": .int(differenceCount),
                "differences": .array(differences),
            ]), Place(handle, detail: touched.shown), request: request, count: written)
    }

    static let colorProfileTolerance = Double(Configuration.colorProfileTolerance)

    static func clipped(_ value: Value) -> Value {
        if case .string(let text) = value, text.count > 80 { return .string(String(text.prefix(80)) + "…") }
        return value
    }

    func formatRange(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let bounds = Bounds(request)
        _ = try await checkInside(table, bounds)
        let range = rangeSpecifier(table, bounds)
        let properties = request.object("properties")
        for key in properties.keys.sorted() {
            guard let definition = NumbersTerms.rangeFormatting.first(where: { $0.name == key && $0.writable }),
                let value = encode(properties[key] ?? .null, as: definition.kind)
            else { throw ToolError.badArgument(name: key, reason: "The value for '\(key)' is not one Numbers accepts.") }
            try await session.set(range.property(definition.code), to: value)
        }
        let readBack = try await readFormat(range, keys: Array(properties.keys))
        var differing: [String] = []
        for (key, asked) in properties {
            let found = readBack[key] ?? .null
            let same: Bool
            if key.hasSuffix("Color") {
                same = ["red", "green", "blue"].allSatisfy {
                    abs((asked.objectValue?[$0]?.doubleValue ?? 0) - (found.objectValue?[$0]?.doubleValue ?? .infinity)) <= Self.colorProfileTolerance
                }
            } else if key == "fontSize" {
                same = abs((asked.doubleValue ?? 0) - (found.doubleValue ?? .infinity)) < 0.01
            } else {
                same = asked == found
            }
            if !same { differing.append(key) }
        }
        guard differing.isEmpty else { throw Self.difference(differing) }
        return done(
            .object(["range": .string(bounds.shown), "format": .object(readBack)]), Place(handle, detail: bounds.shown), request: request,
            count: (bounds.lastRow - bounds.firstRow + 1) * (bounds.lastColumn - bounds.firstColumn + 1))
    }

    func clearRange(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let bounds = Bounds(request)
        _ = try await checkInside(table, bounds)
        try await session.send(NumbersTerms.Commands.clear.event(direct: .specifier(rangeSpecifier(table, bounds))))
        let byRow = (bounds.lastRow - bounds.firstRow) <= (bounds.lastColumn - bounds.firstColumn)
        let lines = byRow ? bounds.lastRow - bounds.firstRow + 1 : bounds.lastColumn - bounds.firstColumn + 1
        for line in 0..<lines {
            let name =
                byRow
                ? Self.rangeName(bounds.firstRow + line, bounds.firstColumn, bounds.firstRow + line, bounds.lastColumn)
                : Self.rangeName(bounds.firstRow, bounds.firstColumn + line, bounds.lastRow, bounds.firstColumn + line)
            let width = byRow ? bounds.lastColumn - bounds.firstColumn + 1 : bounds.lastRow - bounds.firstRow + 1
            for value in try await cellList(table.named(NumbersTerms.range, name), NumbersTerms.cellValue, width: width) {
                switch value {
                case .integer, .real, .text, .date, .boolean:
                    throw ToolError.numbersFailure("Numbers accepted the command but a cell of the range still holds a value.")
                default: continue
                }
            }
        }
        return done(
            .object([:]), Place(handle, detail: bounds.shown), request: request,
            count: (bounds.lastRow - bounds.firstRow + 1) * (bounds.lastColumn - bounds.firstColumn + 1))
    }

    func mergeOrUnmerge(_ request: Request, merge: Bool) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let bounds = Bounds(request)
        _ = try await checkInside(table, bounds)
        let command = merge ? NumbersTerms.Commands.merge : NumbersTerms.Commands.unmerge
        try await session.send(command.event(direct: .specifier(rangeSpecifier(table, bounds))))
        return done(
            .object([:]), Place(handle, detail: bounds.shown), request: request,
            count: (bounds.lastRow - bounds.firstRow + 1) * (bounds.lastColumn - bounds.firstColumn + 1))
    }

    func sortTable(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let (rows, columns) = try await sizes(table)
        let headers = try await session.get(table.property("NmHr")).integerValue ?? 0
        let footers = try await session.get(table.property("NmFr")).integerValue ?? 0
        let column = request.int("column")
        guard column >= 1, column <= columns else { throw Self.outOfRange("column", column, columns) }
        let descending = request.string("direction") == "descending"
        var firstRow = headers + 1
        var lastRow = rows - footers
        var parameters: [(String, EventValue)] = [
            ("by", .specifier(table.element(NumbersTerms.column, column))),
            ("direction", .enumerated(NumbersTerms.sortDirections.code(named: descending ? "descending" : "ascending"))),
        ]
        if request.has("firstRow") {
            let bounds = Bounds(request)
            _ = try await checkInside(table, bounds)
            parameters.append(("in rows", .specifier(rangeSpecifier(table, bounds))))
            firstRow = bounds.firstRow
            lastRow = bounds.lastRow
        }
        try await session.send(NumbersTerms.Commands.sort.event(direct: .specifier(table), parameters))
        var verification = "Numbers accepted the command; the column holds no numbers to check the order of."
        if lastRow > firstRow {
            let range = table.named(NumbersTerms.range, Self.rangeName(firstRow, column, lastRow, column))
            let values = try await cellList(range, NumbersTerms.cellValue, width: lastRow - firstRow + 1)
            var previous: Double?
            var checked = false
            for value in values {
                guard let number = value.realValue, value.booleanValue == nil else { continue }
                if let previous {
                    if descending ? previous < number : previous > number {
                        throw ToolError.numbersFailure("Numbers accepted the command but the numbers of the column are not in order.")
                    }
                    checked = true
                }
                previous = number
            }
            if checked { verification = "The numbers of the sorted column read back in order." }
        }
        var answer: [String: Value] = [
            "by": .string(RangeAddress.columnLetters(column)), "direction": .string(descending ? "descending" : "ascending"),
            "rows": .string(request.has("firstRow") ? "rows \(firstRow)–\(lastRow)" : "every row"),
            "verification": .string(verification),
        ]
        if headers > 0, !request.has("firstRow") {
            answer["headerRows"] = .string(
                "The table has \(headers) header rows and Numbers was sent no row range, so it decided which rows moved. To sort only the rows below the header rows, pass inRows from row \(headers + 1).")
        }
        return done(
            .object(answer),
            Place(handle, detail: "by column \(RangeAddress.columnLetters(column))"), request: request)
    }

    func transposeTable(_ request: Request) async throws -> StoreResult {
        let handle = try await tableOf(request)
        let table = handle.specifier
        let (rows, columns) = try await sizes(table)
        try await session.send(NumbersTerms.Commands.transpose.event(direct: .specifier(table)))
        let after = try await sizes(table)
        guard after.rows == columns, after.columns == rows else {
            throw ToolError.numbersFailure("Numbers accepted the command but the table's size did not swap.")
        }
        return done(
            .object(["rowCount": .int(after.rows), "columnCount": .int(after.columns)]), Place(handle), request: request)
    }
}
