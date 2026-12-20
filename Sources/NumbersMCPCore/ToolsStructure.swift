import Foundation

extension NumbersTools {

    private func page(
        _ result: StoreResult, key: String, offset: Int, things: String, notices: [String]
    ) -> Reply {
        let fields = result.value.objectValue ?? [:]
        let rows = fields[key]?.arrayValue ?? []
        let total = fields["total"]?.intValue ?? rows.count
        let output = rowsPage(rows, offset: offset, total: total, things: things, notices: notices) { shown in
            var all = fields
            all[key] = .array(shown)
            return .object(all)
        }
        return Reply(text: output.text, objects: result.objects, count: output.shown.count)
    }

    func listSheets(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments, expecting: nil)
        let paging = try arguments.page(
            defaultLimit: Configuration.defaultSheetLimit, limits: Configuration.sheetLimitRange)
        request["limit"] = .int(paging.limit)
        request["offset"] = .int(paging.offset)
        return page(
            try await call(.listSheets, request), key: "sheets", offset: paging.offset, things: "sheets",
            notices: arguments.notices)
    }

    func createSheet(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments, expecting: nil)
        if let name = try arguments.optionalString("name") { request["name"] = .string(name) }
        return reply(try await call(.createSheet, request))
    }

    func updateSheet(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        let name = try arguments.optionalString("name")
        let active = try arguments.bool("active")
        guard name != nil || active else {
            throw ToolError.badArgument(name: "name", reason: "give a new name, or active=true, or both")
        }
        if let name { request["name"] = .string(name) }
        request["active"] = .bool(active)
        return reply(try await call(.updateSheet, request))
    }

    func deleteSheet(_ arguments: Arguments) async throws -> Reply {
        let request = try sheetAddress(arguments, expecting: "expectedSheetName")
        return reply(try await call(.deleteSheet, request))
    }

    func listTables(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        let paging = try arguments.page(
            defaultLimit: Configuration.defaultListLimit, limits: Configuration.listLimitRange)
        request["limit"] = .int(paging.limit)
        request["offset"] = .int(paging.offset)
        return page(
            try await call(.listTables, request), key: "tables", offset: paging.offset, things: "tables",
            notices: arguments.notices)
    }

    func getTable(_ arguments: Arguments) async throws -> Reply {
        reply(try await call(.getTable, try tableAddress(arguments, expecting: nil)))
    }

    private func tableValues(_ arguments: Arguments, extended: Bool) throws -> [String: Value] {
        var properties: [String: Value] = [:]
        if let name = try arguments.optionalString("name") { properties["name"] = .string(name) }
        let counts: [(String, ClosedRange<Int>)] = [
            ("rowCount", Configuration.tableRows), ("columnCount", Configuration.tableColumns),
            ("headerRowCount", Configuration.headerOrFooterCount),
            ("headerColumnCount", Configuration.headerOrFooterCount),
            ("footerRowCount", Configuration.headerOrFooterCount),
        ]
        for (key, range) in counts {
            if let number = try arguments.quantity(key, in: range) { properties[key] = .int(number) }
        }
        guard extended else { return properties }
        for key in ["filtered", "headerRowsFrozen", "headerColumnsFrozen", "locked"] {
            if let flag = try arguments.optionalBool(key) { properties[key] = .bool(flag) }
        }
        if let position = try arguments.point("position") { properties["position"] = position }
        for key in ["width", "height"] {
            if let number = try arguments.quantity(key, in: Configuration.itemExtent) {
                properties[key] = .int(number)
            }
        }
        return properties
    }

    func createTable(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        request["properties"] = .object(try tableValues(arguments, extended: false))
        return reply(try await call(.createTable, request), notices: arguments.notices)
    }

    func updateTable(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments, expecting: nil)
        let properties = try tableValues(arguments, extended: true)
        guard !properties.isEmpty else {
            throw ToolError.badArgument(name: "name", reason: "give at least one property to change")
        }
        request["properties"] = .object(properties)
        return reply(try await call(.updateTable, request), notices: arguments.notices)
    }

    func deleteTable(_ arguments: Arguments) async throws -> Reply {
        reply(try await call(.deleteTable, try tableAddress(arguments, expecting: "expectedTableName")))
    }

    func addRows(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments, expecting: nil)
        request["row"] = .int(try arguments.requiredInt("row", in: Configuration.tableRows))
        request["side"] = .string(try arguments.requiredChoice("side", among: ["above", "below"]))
        request["count"] = .int(try arguments.int("count", default: 1, in: 1...Configuration.maximumRowsToAdd))
        return reply(try await call(.addRows, request), notices: arguments.notices)
    }

    func addColumns(_ arguments: Arguments) async throws -> Reply {
        var request = try tableAddress(arguments, expecting: nil)
        request["column"] = .int(try arguments.requiredInt("column", in: Configuration.tableColumns))
        request["side"] = .string(try arguments.requiredChoice("side", among: ["before", "after"]))
        request["count"] = .int(try arguments.int("count", default: 1, in: 1...Configuration.maximumRowsToAdd))
        return reply(try await call(.addColumns, request), notices: arguments.notices)
    }

    private func lines(
        _ arguments: Arguments, first: String, last: String, limit: ClosedRange<Int>, named: Bool
    ) throws -> [String: Value] {
        var request = try tableAddress(arguments, expecting: named ? "expectedDocumentName" : nil)
        let start = try arguments.requiredInt(first, in: limit)
        let end = try arguments.strictInt(last, in: limit) ?? start
        guard end >= start else {
            throw ToolError.badArgument(name: last, reason: "\(end) is before \(first)=\(start)")
        }
        guard end - start + 1 <= Configuration.maximumLinesPerCall else {
            throw ToolError.badArgument(
                name: last, reason: "at most \(Configuration.maximumLinesPerCall) at a time, one Apple event each")
        }
        request[first] = .int(start)
        request[last] = .int(end)
        return request
    }

    func updateRows(_ arguments: Arguments) async throws -> Reply {
        var request = try lines(arguments, first: "firstRow", last: "lastRow", limit: Configuration.tableRows, named: false)
        guard let height = try arguments.sizeValue("height", in: 1...10_000) else {
            throw ToolError.missingArgument("height")
        }
        request["height"] = .double(height)
        return reply(try await call(.updateRows, request), notices: arguments.notices)
    }

    func updateColumns(_ arguments: Arguments) async throws -> Reply {
        var request = try lines(arguments, first: "firstColumn", last: "lastColumn", limit: Configuration.tableColumns, named: false)
        guard let width = try arguments.sizeValue("width", in: 1...10_000) else {
            throw ToolError.missingArgument("width")
        }
        request["width"] = .double(width)
        return reply(try await call(.updateColumns, request), notices: arguments.notices)
    }

    func removeRows(_ arguments: Arguments) async throws -> Reply {
        reply(
            try await call(
                .removeRows,
                try lines(arguments, first: "firstRow", last: "lastRow", limit: Configuration.tableRows, named: true)))
    }

    func removeColumns(_ arguments: Arguments) async throws -> Reply {
        reply(
            try await call(
                .removeColumns,
                try lines(arguments, first: "firstColumn", last: "lastColumn", limit: Configuration.tableColumns, named: true)))
    }
}
