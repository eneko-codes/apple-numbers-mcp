import Foundation

extension NumbersTools {

    private func address(_ address: RangeAddress) -> [String: Value] {
        [
            "firstRow": .int(address.firstRow), "lastRow": .int(address.lastRow),
            "firstColumn": .int(address.firstColumn), "lastColumn": .int(address.lastColumn),
        ]
    }

    private func requireNarrow(_ range: RangeAddress, name: String = "range") throws {
        guard range.columnCount <= Configuration.maximumColumnsPerCall else {
            throw ToolError.badArgument(
                name: name,
                reason: "\(range.columnCount) columns is more than the \(Configuration.maximumColumnsPerCall) one call takes: split the range by columns")
        }
    }

    func readRange(_ arguments: Arguments) async throws -> Reply {
        let table = try tableAddress(arguments, expecting: nil)
        let range = try arguments.range("range")
        try requireNarrow(range)
        let asked =
            try arguments.choices("properties", among: ToolCatalog.cellProperties + ToolCatalog.formatProperties)
            ?? ["value"]
        let cellProperties = asked.filter { ToolCatalog.cellProperties.contains($0) }
        let formatProperties = asked.filter { ToolCatalog.formatProperties.contains($0) }
        let page = try arguments.page(
            defaultLimit: Configuration.defaultRowLimit, limits: Configuration.rowLimitRange)
        let rowsPerPage = min(page.limit, max(1, Configuration.maximumCellsPerRead / range.columnCount))
        let pastTheEnd = page.offset >= range.rowCount
        let first = pastTheEnd ? range.lastRow + 1 : range.firstRow + page.offset
        let last = pastTheEnd ? range.lastRow : min(range.lastRow, first + rowsPerPage - 1)
        var request = table
        request.merge(
            address(
                RangeAddress(
                    firstRow: first, firstColumn: range.firstColumn, lastRow: last,
                    lastColumn: range.lastColumn))
        ) { _, new in new }
        request["properties"] = .array(cellProperties.map { .string($0) })
        request["formatProperties"] = .array(formatProperties.map { .string($0) })
        request["budget"] = .int(Configuration.cellBudgetSeconds)
        let stored = try await call(.readRange, request)
        let result = stored.value.objectValue ?? [:]
        let rowsRead = result["rowsRead"]?.intValue ?? 0
        let rowsRequested = max(last - first + 1, 0)
        let matrices = ["values", "formattedValues", "formulas"]
        let text = ToolStandard.fitting(max(rowsRead, 1)) { size in
            let shown = min(size, rowsRead)
            var fields: [String: Value] = [
                "range": .string(range.name), "firstRow": .int(first),
                "firstColumn": .int(range.firstColumn), "rowsReturned": .int(shown),
                "tableRowCount": result["rowCount"] ?? .null,
                "tableColumnCount": result["columnCount"] ?? .null,
            ]
            for key in matrices {
                if let matrix = result[key]?.arrayValue { fields[key] = .array(Array(matrix.prefix(shown))) }
            }
            if let format = result["format"] { fields["format"] = format }
            for key in ["document", "sheet", "table"] { fields[key] = result[key] }
            var notices = arguments.notices
            if shown > 0 || pastTheEnd,
                let position = Notice.page(offset: page.offset, count: shown, total: range.rowCount, things: "rows")
            {
                notices.append(position)
            }
            if rowsRead < rowsRequested, shown == rowsRead {
                notices.append(
                    Notice.partial(after: rowsRead, things: "rows", narrowBy: "range or limit")
                        + (shown == 0 ? " Pass offset=\(page.offset) again." : ""))
            }
            return ToolStandard.withNotices(notices, Format.json(.object(fields)))
        }
        guard text.utf16.count <= ToolStandard.longestResult else {
            throw ToolError.badArgument(
                name: "range",
                reason: "even one row of \(range.name) holds more text than a result may (\(ToolStandard.longestResult) characters). Read fewer columns of it.")
        }
        return Reply(text: text, objects: stored.objects, count: stored.count)
    }

    private func cell(_ value: Value, row: Int, column: Int) throws -> Value {
        switch value {
        case .null, .bool, .int, .double, .string:
            return value
        case .object(let fields):
            guard fields.count == 1, let text = fields["date"]?.stringValue else {
                throw ToolError.badArgument(
                    name: "values",
                    reason: "row \(row), column \(column): an object must be {\"date\": ISO 8601}, in one of these forms: \(DateParsing.acceptedForms)")
            }
            do {
                return .object(["date": .string(try DateParsing.canonical(text))])
            } catch DateParsing.Failure.nonexistent {
                throw ToolError.badArgument(
                    name: "values",
                    reason: "row \(row), column \(column): \"\(ToolStandard.echo(text))\" is a day or a time that does not exist, and is not moved to one that does. Use one of these forms: \(DateParsing.acceptedForms)")
            } catch {
                throw ToolError.badArgument(
                    name: "values",
                    reason: "row \(row), column \(column): \"\(ToolStandard.echo(text))\" is not a date in one of these forms: \(DateParsing.acceptedForms)")
            }
        case .array:
            throw ToolError.badArgument(name: "values", reason: "row \(row), column \(column) is a list: a cell holds one value")
        }
    }

    func writeRange(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments)
        let range = try arguments.range("range")
        let grid = try arguments.rows("values")
        let rows = grid.count
        let columns = grid[0].count
        if range.cellCount > 1, range.rowCount != rows || range.columnCount != columns {
            throw ToolError.badArgument(
                name: "values",
                reason: "the range \(range.name) is \(range.rowCount) rows by \(range.columnCount) columns and the values are \(rows) by \(columns)")
        }
        guard rows * columns <= Configuration.maximumCellsPerWrite else {
            throw ToolError.badArgument(
                name: "values",
                reason: "\(rows * columns) cells is more than the \(Configuration.maximumCellsPerWrite) one call writes: split it")
        }
        try requireNarrow(range, name: "values")
        guard columns <= Configuration.maximumColumnsPerCall else {
            throw ToolError.badArgument(name: "values", reason: "at most \(Configuration.maximumColumnsPerCall) columns")
        }
        var text = 0
        let converted = try grid.enumerated().map { rowIndex, line in
            try line.enumerated().map { columnIndex, value -> Value in
                let checked = try cell(value, row: rowIndex + 1, column: columnIndex + 1)
                if case .string(let string) = checked { text += string.utf16.count }
                return checked
            }
        }
        guard text <= Configuration.maximumTextPerWrite else {
            throw ToolError.badArgument(name: "values", reason: "more than \(Configuration.maximumTextPerWrite) characters of text in one call")
        }
        request["firstRow"] = .int(range.firstRow)
        request["firstColumn"] = .int(range.firstColumn)
        request["values"] = .array(converted.map { .array($0) })
        request["budget"] = .int(Configuration.cellBudgetSeconds)
        let result = try await call(.writeRange, request)
        var notices: [String] = []
        let written = result.value.objectValue?["cellsWritten"]?.intValue ?? 0
        if result.value.objectValue?["complete"]?.boolValue == false {
            notices.append(Notice.partial(after: written, things: "cells written", narrowBy: "values, then write the rest"))
            if let stopped = result.value.objectValue?["stoppedAt"]?.stringValue {
                notices.append("Writing stopped before \(stopped). Every cell with a value before it, reading across each row from the left, was written; \(stopped) and the cells after it were not.")
            }
        }
        let differing = result.value.objectValue?["differenceCount"]?.intValue ?? 0
        let listed = result.value.objectValue?["differences"]?.arrayValue?.count ?? 0
        if differing > listed {
            notices.append("Showing the first \(listed) of \(differing) differing cells; each text is cut at 80 characters.")
        }
        return reply(result, notices: notices)
    }

    func formatRange(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments, expecting: nil)
        let range = try arguments.range("range")
        var properties: [String: Value] = [:]
        if let name = try arguments.optionalString("fontName") { properties["fontName"] = .string(name) }
        if let size = try arguments.sizeValue("fontSize", in: 1...1000) { properties["fontSize"] = .double(size) }
        if let name = try arguments.choice("format", among: ToolCatalog.formatNames) { properties["format"] = .string(name) }
        if let name = try arguments.choice("alignment", among: ToolCatalog.horizontalAlignments) { properties["alignment"] = .string(name) }
        if let name = try arguments.choice("verticalAlignment", among: ToolCatalog.verticalAlignments) {
            properties["verticalAlignment"] = .string(name)
        }
        if let color = try arguments.color("textColor") { properties["textColor"] = color }
        if let color = try arguments.color("backgroundColor") { properties["backgroundColor"] = color }
        if let flag = try arguments.optionalBool("textWrap") { properties["textWrap"] = .bool(flag) }
        guard !properties.isEmpty else {
            throw ToolError.badArgument(name: "fontName", reason: "give at least one format property")
        }
        request.merge(address(range)) { _, new in new }
        request["properties"] = .object(properties)
        return reply(try await call(.formatRange, request), notices: arguments.notices)
    }

    private func rangeCall(
        _ operation: StoreOperation, _ arguments: Arguments, named: Bool, limitCells: Bool = false, field: String
    ) async throws -> Reply {
        var request = try tableAddress(arguments, expecting: named ? "expectedDocumentName" : nil)
        let range = try arguments.range("range")
        if limitCells {
            guard range.cellCount <= Configuration.maximumCellsPerRead else {
                throw ToolError.badArgument(
                    name: "range",
                    reason: "\(range.cellCount) cells is more than the \(Configuration.maximumCellsPerRead) one call clears and checks: split the range")
            }
        }
        request.merge(address(range)) { _, new in new }
        let done = try await call(operation, request)
        var receipt = done.value.objectValue ?? [:]
        receipt[field] = .string(range.name)
        receipt["accepted"] = .bool(true)
        return reply(StoreResult(.object(receipt), objects: done.objects, count: done.count))
    }

    func clearRange(_ arguments: Arguments) async throws -> Reply {
        try await rangeCall(.clearRange, arguments, named: true, limitCells: true, field: "range")
    }

    func mergeRange(_ arguments: Arguments) async throws -> Reply {
        try await rangeCall(.mergeRange, arguments, named: true, field: "range")
    }

    func unmergeRange(_ arguments: Arguments) async throws -> Reply {
        try await rangeCall(.unmergeRange, arguments, named: false, field: "range")
    }

    func sortTable(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments)
        request["column"] = .int(try arguments.column("by"))
        request["direction"] = .string(try arguments.choice("direction", among: ["ascending", "descending"]) ?? "ascending")
        if arguments.has("inRows") {
            request.merge(address(try arguments.range("inRows"))) { _, new in new }
        }
        return reply(try await call(.sortTable, request))
    }

    func transposeTable(_ arguments: Arguments) async throws -> Reply {
        reply(try await call(.transposeTable, try tableAddress(arguments, expecting: nil)))
    }
}
