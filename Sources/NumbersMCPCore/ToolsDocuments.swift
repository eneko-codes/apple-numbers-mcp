import Foundation

extension NumbersTools {

    private static func precedes(_ first: Value, _ second: Value) -> Bool {
        let firstName = first.objectValue?["name"]?.stringValue ?? ""
        let secondName = second.objectValue?["name"]?.stringValue ?? ""
        let order = firstName.compare(secondName, options: [.caseInsensitive, .numeric])
        if order != .orderedSame { return order == .orderedAscending }
        if firstName != secondName { return firstName < secondName }
        return (first.objectValue?["id"]?.stringValue ?? "") < (second.objectValue?["id"]?.stringValue ?? "")
    }

    func rowsPage(
        _ rows: [Value], offset: Int, total: Int, things: String, notices: [String],
        render: ([Value]) -> Value
    ) -> (text: String, shown: [Value]) {
        var shown: [Value] = []
        let text = ToolStandard.fitting(rows.count) { size in
            shown = Array(rows.prefix(size))
            let position = Notice.page(offset: offset, count: shown.count, total: total, things: things)
            return ToolStandard.withNotices(notices + [position].compactMap { $0 }, Format.json(render(shown)))
        }
        return (text, shown)
    }

    private func listing(
        _ result: StoreResult, key: String, things: String, _ arguments: Arguments, sorted: Bool,
        object: (Value) -> TouchedObject
    ) throws -> Reply {
        let page = try arguments.page(defaultLimit: Configuration.defaultListLimit, limits: Configuration.listLimitRange)
        var all = result.value.objectValue?[key]?.arrayValue ?? []
        if sorted { all.sort(by: Self.precedes) }
        let slice = Array(all.dropFirst(page.offset).prefix(page.limit))
        let output = rowsPage(slice, offset: page.offset, total: all.count, things: things, notices: arguments.notices) {
            .object([key: .array($0)])
        }
        return Reply(text: output.text, objects: output.shown.map(object), count: nil)
    }

    private func documentObject(_ row: Value) -> TouchedObject {
        let name = row.objectValue?["name"]?.stringValue ?? ""
        return TouchedObject(name: name.isEmpty ? "(unnamed document)" : name, identifier: row.objectValue?["id"]?.stringValue)
    }

    func listDocuments(_ arguments: Arguments) async throws -> Reply {
        try listing(try await call(.listDocuments), key: "documents", things: "documents", arguments, sorted: true, object: documentObject)
    }

    func listTemplates(_ arguments: Arguments) async throws -> Reply {
        try listing(
            try await call(.listTemplates), key: "templates", things: "templates", arguments, sorted: true,
            object: { row in
                TouchedObject(name: row.objectValue?["name"]?.stringValue ?? "", identifier: row.objectValue?["id"]?.stringValue)
            })
    }

    func listWindows(_ arguments: Arguments) async throws -> Reply {
        let result = try await call(.listWindows)
        let rows = (result.value.objectValue?["windows"]?.arrayValue ?? []).sorted {
            ($0.objectValue?["index"]?.intValue ?? 0) < ($1.objectValue?["index"]?.intValue ?? 0)
        }
        return try listing(
            StoreResult(.object(["windows": .array(rows)]), objects: []), key: "windows", things: "windows", arguments, sorted: false,
            object: { row in
                let name = row.objectValue?["name"]?.stringValue ?? ""
                return TouchedObject(
                    name: name.isEmpty ? "(unnamed window)" : name, identifier: row.objectValue?["id"]?.intValue.map { "window \($0)" })
            })
    }

    func getDocument(_ arguments: Arguments) async throws -> Reply {
        reply(try await call(.getDocument, try documentAddress(arguments, expecting: nil)))
    }

    func createDocument(_ arguments: Arguments) async throws -> Reply {
        let template = try arguments.optionalString("documentTemplate")
        let file = try arguments.path("withData")
        guard template == nil || file == nil else {
            throw ToolError.badArgument(name: "withData", reason: "cannot be given together with 'documentTemplate' — pick one")
        }
        var request: [String: Value] = [:]
        if let template { request["templateId"] = .string(template) }
        if let file {
            try requireReadableFolder(file, argument: "withData")
            guard try files.state(atPath: file) != nil else {
                throw ToolError.badArgument(name: "withData", reason: "no file is at \"\(ToolStandard.echo(file))\"")
            }
            request["templatePath"] = .string(file)
        }
        return reply(
            try await call(.createDocument, request),
            notices: arguments.notices + [
                "Numbers names a new document by itself and may rename it within seconds: take the name from numbers_list_documents. It also saves the document into iCloud Drive within seconds, and this server cannot delete that file."
            ])
    }

    func openDocument(_ arguments: Arguments) async throws -> Reply {
        let file = try arguments.requiredPath("file")
        try requireReadableFolder(file, argument: "file")
        guard try files.state(atPath: file) != nil else {
            throw ToolError.badArgument(name: "file", reason: "no file is at \"\(ToolStandard.echo(file))\"")
        }
        return reply(
            try await call(
                .openDocument,
                ["path": .string(file), "wait": .int(Int(Configuration.openWait.components.seconds))]))
    }

    static func draftMarkRemains(_ path: String) -> String {
        """
        '\(ToolStandard.echo(path))' carries macOS's unsaved-draft mark, which Numbers copies from a draft, and this \
        server could not remove it. A later save of this document without 'in' is refused, because Numbers would show \
        its own save panel and wait.
        """
    }

    static func draftMarkUnread(_ path: String) -> String {
        """
        Not verified: whether macOS marks '\(ToolStandard.echo(path))' as an unsaved draft, because this server could \
        not read its attributes. A draft makes Numbers show its own save panel and wait.
        """
    }

    func saveDocument(_ arguments: Arguments) async throws -> Reply {
        let requested = try arguments.path("in", forNewFile: true)
        var address = try documentAddress(arguments)
        let current = try await call(.getDocument, address)
        let record = current.value.objectValue ?? [:]
        let currentFile = record["file"]?.stringValue
        let modified = record["modified"]?.boolValue ?? true
        var notices = arguments.notices
        guard let requested else {
            guard let currentFile else {
                throw ToolError.badArgument(
                    name: "in",
                    reason: "nobody has saved this document yet, so Numbers would show its own save panel and wait; give a path")
            }
            switch files.hasDraftMark(atPath: currentFile) {
            case true?:
                throw ToolError.badArgument(
                    name: "in",
                    reason: "this document's file is marked by macOS as an unsaved draft, so Numbers would show its own save panel and wait; give a path")
            case nil: notices.append(Self.draftMarkUnread(currentFile))
            case false?: break
            }
            let before = try files.state(atPath: currentFile)
            let saved = try await call(.saveDocument, address)
            let held = saved.value.objectValue?["file"]?.stringValue ?? currentFile
            let settled = saved.value.objectValue?["modified"]?.boolValue == false
            try requireWritten(
                held, before: try samePath(held, currentFile) ? before : nil, changeRequired: modified && !settled)
            return reply(saved, notices: notices)
        }
        try requireNewFileInDownloads(requested, argument: "in")
        guard (requested as NSString).pathExtension.lowercased() == "numbers" else {
            throw ToolError.badArgument(name: "in", reason: "a path ending in .numbers was expected, got \"\(ToolStandard.echo(requested))\"")
        }
        if try files.state(atPath: requested) != nil { throw ToolError.alreadyExists(path: requested) }
        let folder = (requested as NSString).deletingLastPathComponent
        guard try files.state(atPath: folder) != nil else {
            throw ToolError.badArgument(name: "in", reason: "the folder \"\(ToolStandard.echo(folder))\" does not exist; this server makes none")
        }
        address["path"] = .string(requested)
        let saved = try await call(.saveDocument, address)
        try requireWritten(requested, before: nil, changeRequired: true)
        switch files.hasDraftMark(atPath: requested) {
        case true? where files.clearDraftMark(atPath: requested): break
        case true?: notices.append(Self.draftMarkRemains(requested))
        case nil: notices.append(Self.draftMarkUnread(requested))
        case false?: break
        }
        var receipt = saved.value.objectValue ?? [:]
        receipt["savedTo"] = .string(requested)
        return reply(StoreResult(.object(receipt), objects: saved.objects, count: saved.count), notices: notices)
    }

    func closeDocument(_ arguments: Arguments) async throws -> Reply {
        var address = try documentAddress(arguments)
        let saving = try arguments.requiredChoice("saving", among: ["yes", "no"]) == "yes"
        let current = try await call(.getDocument, address)
        let record = current.value.objectValue ?? [:]
        var notices = arguments.notices
        var landing: (path: String, before: FileState?)?
        if saving {
            guard let held = record["file"]?.stringValue else {
                throw ToolError.badArgument(
                    name: "saving",
                    reason: "the document has never been saved, so closing with saving=yes would make Numbers show its own save panel; save it with numbers_save_document and a path in 'in' first")
            }
            switch files.hasDraftMark(atPath: held) {
            case true?:
                throw ToolError.badArgument(
                    name: "saving",
                    reason: "the document's file is marked by macOS as an unsaved draft, so closing with saving=yes would make Numbers show its own save panel; save it with numbers_save_document and a path in 'in' first")
            case nil: notices.append(Self.draftMarkUnread(held))
            case false?: break
            }
            landing = (held, try files.state(atPath: held))
        }
        address["saving"] = .bool(saving)
        let closed = try await call(.closeDocument, address)
        if let landing {
            try requireWritten(
                landing.path, before: landing.before,
                changeRequired: landing.before != nil && (record["modified"]?.boolValue ?? true))
        }
        return reply(closed, notices: notices)
    }

    func exportDocument(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments, expecting: nil)
        let destination = try arguments.requiredPath("to", forNewFile: true)
        try requireNewFileInDownloads(destination, argument: "to")
        let format = try arguments.requiredChoice("as", among: ToolCatalog.exportFormats)
        let expected = ToolCatalog.exportExtensions[format] ?? ""
        guard (destination as NSString).pathExtension.lowercased() == expected else {
            throw ToolError.badArgument(
                name: "to",
                reason: "a '\(format)' export needs a destination ending in '.\(expected)'. Numbers writes no file and reports no error for another one.")
        }
        var options: [String: Value] = [:]
        if try arguments.bool("excludeSummaryWorksheet") { options["excludeSummaryWorksheet"] = .bool(true) }
        let password = try arguments.verbatimString("password").flatMap { $0.isEmpty ? nil : $0 }
        if let password { options["password"] = .string(password) }
        if let hint = try arguments.verbatimString("passwordHint"), !hint.isEmpty { options["passwordHint"] = .string(hint) }
        if let quality = try arguments.choice("imageQuality", among: ToolCatalog.imageQualities) { options["imageQuality"] = .string(quality) }
        if try arguments.bool("includeComments") { options["includeComments"] = .bool(true) }
        guard try files.state(atPath: destination) == nil else { throw ToolError.alreadyExists(path: destination) }
        request["path"] = .string(destination)
        request["format"] = .string(format)
        request["options"] = .object(options)
        let exported = try await call(.exportDocument, request)
        try requireWritten(destination, before: nil, changeRequired: false)
        var receipt = exported.value.objectValue ?? [:]
        receipt["exported"] = .string(destination)
        receipt["as"] = .string(format)
        receipt["protectedByPassword"] = .bool(password != nil)
        return reply(StoreResult(.object(receipt), objects: exported.objects, count: exported.count), notices: arguments.notices)
    }

    func setPassword(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments)
        guard let password = try arguments.verbatimString("password"), !password.isEmpty else {
            throw ToolError.missingArgument("password")
        }
        request["password"] = .string(password)
        if let hint = try arguments.optionalString("hint") { request["hint"] = .string(hint) }
        request["savingInKeychain"] = .bool(try arguments.bool("savingInKeychain"))
        return reply(try await call(.setPassword, request))
    }

    func removePassword(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments)
        guard let password = try arguments.verbatimString("password"), !password.isEmpty else {
            throw ToolError.missingArgument("password")
        }
        request["password"] = .string(password)
        return reply(try await call(.removePassword, request))
    }

    func printDocument(_ arguments: Arguments) async throws -> Reply {
        var request = try documentAddress(arguments)
        var settings: [String: Value] = [:]
        if let copies = try arguments.quantity("copies", in: 1...999) { settings["copies"] = .int(copies) }
        let first = try arguments.quantity("startingPage", in: 1...100_000)
        let last = try arguments.quantity("endingPage", in: 1...100_000)
        if let first, let last, last < first {
            throw ToolError.badArgument(name: "endingPage", reason: "\(last) is before startingPage=\(first)")
        }
        if let first { settings["startingPage"] = .int(first) }
        if let last { settings["endingPage"] = .int(last) }
        request["properties"] = .object(settings)
        request["printDialog"] = .bool(try arguments.bool("printDialog"))
        let printed = try await call(.printDocument, request)
        var receipt = printed.value.objectValue ?? [:]
        receipt["printed"] = .bool(true)
        receipt["printDialog"] = .bool(try arguments.bool("printDialog"))
        for (key, value) in settings { receipt[key] = value }
        return reply(StoreResult(.object(receipt), objects: printed.objects, count: printed.count), notices: arguments.notices)
    }

    func updateWindow(_ arguments: Arguments) async throws -> Reply {
        var properties: [String: Value] = [:]
        if let index = try arguments.quantity("index", in: 1...1000) { properties["index"] = .int(index) }
        if arguments.has("bounds") {
            let raw = try arguments.rawObject("bounds")
            guard Set(raw.keys) == ["x", "y", "width", "height"],
                let x = raw["x"]?.intValue, let y = raw["y"]?.intValue,
                let width = raw["width"]?.intValue, let height = raw["height"]?.intValue,
                width > 0, height > 0
            else {
                throw ToolError.badArgument(name: "bounds", reason: "an object with whole numbers x, y, width and height (positive) was expected")
            }
            properties["bounds"] = .object(["x": .int(x), "y": .int(y), "width": .int(width), "height": .int(height)])
        }
        for key in ["miniaturized", "visible", "zoomed"] {
            if let flag = try arguments.optionalBool(key) { properties[key] = .bool(flag) }
        }
        guard !properties.isEmpty else {
            throw ToolError.badArgument(name: "index", reason: "give at least one of index, bounds, miniaturized, visible, zoomed")
        }
        let identifier = try arguments.requiredInt("id", in: 0...Int(Int32.max))
        return reply(
            try await call(.updateWindow, ["windowId": .int(identifier), "properties": .object(properties)]),
            notices: arguments.notices)
    }
}
