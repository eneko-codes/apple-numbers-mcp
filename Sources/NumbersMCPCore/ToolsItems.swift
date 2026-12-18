import Foundation

extension NumbersTools {

    private func itemClass(_ arguments: Arguments, among classes: [ItemClass] = ItemClass.allCases) throws -> ItemClass {
        let name = try arguments.requiredChoice("class", among: classes.map(\.rawValue))
        return ItemClass(rawValue: name) ?? .shape
    }

    private func properties(_ arguments: Arguments, of itemClass: ItemClass) throws -> [String: Value] {
        var values: [String: Value] = [:]
        for key in ToolCatalog.itemProperties.keys.sorted() where arguments.has(key) {
            guard itemClass.writable.contains(key) else {
                throw ToolError.badArgument(
                    name: key,
                    reason: "a \(itemClass.rawValue) has no writable '\(key)'. It takes: \(itemClass.writable.joined(separator: ", "))")
            }
            switch key {
            case "position", "startPoint", "endPoint":
                values[key] = try arguments.point(key)
            case "width", "height":
                values[key] = try arguments.quantity(key, in: Configuration.itemExtent).map { .int($0) }
            case "rotation":
                values[key] = try arguments.quantity(key, in: Configuration.rotation).map { .int($0) }
            case "opacity", "reflectionValue", "movieVolume", "clipVolume":
                values[key] = try arguments.quantity(key, in: Configuration.percentage).map { .int($0) }
            case "locked", "reflectionShowing":
                values[key] = try arguments.optionalBool(key).map { .bool($0) }
            case "objectText", "description":
                values[key] = try arguments.verbatimString(key).map { .string($0) }
            case "fileName":
                values[key] = try mediaFile(arguments, key).map { .string($0) }
            case "repetitionMethod":
                values[key] = try arguments.choice(key, among: ToolCatalog.repetitionMethods).map { .string($0) }
            default:
                break
            }
        }
        return values
    }

    private func mediaFile(_ arguments: Arguments, _ name: String) throws -> String? {
        guard let path = try arguments.path(name) else { return nil }
        try requireReadableFolder(path, argument: name)
        guard try files.state(atPath: path) != nil else {
            throw ToolError.badArgument(name: name, reason: "no file is at \"\(ToolStandard.echo(path))\"")
        }
        return path
    }

    func listItems(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        let only = try arguments.choice("class", among: ItemClass.allCases.map(\.rawValue))
        let page = try arguments.page(
            defaultLimit: Configuration.defaultListLimit, limits: Configuration.listLimitRange)
        request["classes"] = .array((only.map { [$0] } ?? ItemClass.allCases.map(\.rawValue)).map { .string($0) })
        request["properties"] = .array(ItemClass.frame.map { .string($0) })
        request["limit"] = .int(page.limit)
        request["offset"] = .int(page.offset)
        let result = try await call(.listItems, request)
        let fields = result.value.objectValue ?? [:]
        let rows = fields["items"]?.arrayValue ?? []
        let output = rowsPage(
            rows, offset: page.offset, total: fields["total"]?.intValue ?? rows.count, things: "items",
            notices: arguments.notices
        ) { shown in
            var all = fields
            all["items"] = .array(shown)
            return .object(all)
        }
        return Reply(text: output.text, objects: result.objects, count: output.shown.count)
    }

    func getItem(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        let kind = try itemClass(arguments)
        request["class"] = .string(kind.rawValue)
        request["index"] = .int(try arguments.index("index"))
        request["properties"] = .array(kind.readable.map { .string($0) })
        let window = (
            try arguments.int("character_offset", default: 0, in: Configuration.offsetRange),
            try arguments.int("max_characters", default: ToolStandard.usualPage, in: 1...(ToolStandard.longestResult / 2))
        )
        let stored = try await call(.getItem, request)
        let record = stored.value.objectValue ?? [:]
        let text = ToolStandard.fitting(window.1) { size in
            var shown = record
            var notices = arguments.notices
            if let text = record["objectText"]?.stringValue {
                let part = ToolStandard.window(
                    of: text, characterOffset: window.0, maxCharacters: size, label: "objectText")
                shown["objectText"] = .string(part.text)
                if let position = part.notice { notices.append(position) }
            }
            return ToolStandard.withNotices(notices, Format.json(.object(shown)))
        }
        return Reply(text: text, objects: stored.objects, count: stored.count)
    }

    func createItem(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments, expecting: nil)
        let kind = try itemClass(arguments, among: ItemClass.creatable)
        request["class"] = .string(kind.rawValue)
        request["properties"] = .object(try properties(arguments, of: kind))
        if let file = try arguments.path("file") {
            guard kind == .image else {
                throw ToolError.badArgument(name: "file", reason: "only an image takes a source file")
            }
            try requireReadableFolder(file, argument: "file")
            guard try files.state(atPath: file) != nil else {
                throw ToolError.badArgument(name: "file", reason: "no file is at \"\(ToolStandard.echo(file))\"")
            }
            request["file"] = .string(file)
        }
        request["readProperties"] = .array(kind.readable.filter { $0 != "objectText" }.map { .string($0) })
        return reply(try await call(.createItem, request), notices: arguments.notices)
    }

    func updateItem(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments)
        let kind = try itemClass(arguments)
        let values = try properties(arguments, of: kind)
        guard !values.isEmpty else {
            throw ToolError.badArgument(
                name: "position", reason: "give at least one property. A \(kind.rawValue) takes: \(kind.writable.joined(separator: ", "))")
        }
        request["class"] = .string(kind.rawValue)
        request["index"] = .int(try arguments.index("index"))
        request["properties"] = .object(values)
        request["readProperties"] = .array(kind.readable.filter { $0 != "objectText" }.map { .string($0) })
        return reply(try await call(.updateItem, request), notices: arguments.notices)
    }

    func deleteItem(_ arguments: Arguments) async throws -> Reply {
        var request = try sheetAddress(arguments)
        let kind = try itemClass(arguments)
        request["class"] = .string(kind.rawValue)
        request["index"] = .int(try arguments.index("index"))
        return reply(try await call(.deleteItem, request))
    }
}
