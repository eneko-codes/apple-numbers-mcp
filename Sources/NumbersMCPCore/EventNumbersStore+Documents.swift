import Foundation

extension EventNumbersStore {

    static var documents: Specifier { Specifier.application.every(NumbersTerms.document) }

    func documentIdentifiers() async throws -> [String] {
        try await session.readEach(NumbersTerms.identifier, of: Self.documents).compactMap(\.textValue)
    }

    func document(identifier: String) async throws -> DocumentHandle {
        let specifier = Specifier.application.identified(NumbersTerms.document, .text(identifier))
        let name: String
        do {
            let reply = try await session.get(specifier.property(NumbersTerms.identifier))
            guard reply.textValue == identifier else { throw ToolError.notFound(identifier: identifier) }
            name = try await session.get(specifier.property(NumbersTerms.name)).textValue ?? ""
        } catch let failure as EventFailure where failure.number == EventFailure.nothingMatches {
            throw ToolError.notFound(identifier: identifier)
        }
        return DocumentHandle(specifier: specifier, identifier: identifier, name: name)
    }

    func document(_ request: Request) async throws -> DocumentHandle {
        let handle = try await document(identifier: request.string("id") ?? "")
        request.trace.note(Place(handle).touched)
        if let expected = request.string("expectedDocumentName"), !DocumentHandle.sameName(expected, handle.name) {
            throw ToolError.nameMismatch(
                subject: "The document with the id '\(ToolStandard.echo(handle.identifier))'", expected: expected,
                present: handle.name)
        }
        return handle
    }

    func documentRow(_ document: Specifier) async throws -> [String: Value] {
        let values = try await session.readProperties(NumbersTerms.documentProperties, of: document)
        var row: [String: Value] = [
            "id": Self.plain(values["id"] ?? .missing),
            "name": Self.plain(values["name"] ?? .missing),
            "modified": .bool(values["modified"]?.booleanValue ?? false),
            "passwordProtected": .bool(values["passwordProtected"]?.booleanValue ?? false),
        ]
        if row["id"] == .null { row["id"] = .string("") }
        if row["name"] == .null { row["name"] = .string("") }
        if case .file(let path)? = values["file"] { row["file"] = .string(path) }
        return row
    }

    func documentRecord(_ document: Specifier) async throws -> [String: Value] {
        var record = try await documentRow(document)
        if case .specifier(let template)? = try? await session.get(document.property(NumbersTerms.documentTemplate.code)) {
            let values = try await session.readProperties(NumbersTerms.templateProperties, of: template)
            if let name = values["name"]?.textValue {
                record["documentTemplate"] = .object(["id": .string(values["id"]?.textValue ?? ""), "name": .string(name)])
            }
        }
        let names = try await session.readEach(NumbersTerms.name, of: document.every(NumbersTerms.sheet)).compactMap(\.textValue)
        record["sheetCount"] = .int(try await session.count(NumbersTerms.sheet, of: document))
        if case .specifier(let active)? = try? await session.get(document.property(NumbersTerms.activeSheet.code)),
            let activeName = try? await session.get(active.property(NumbersTerms.name)).textValue
        {
            record["activeSheet"] = .string(activeName)
            let matches = names.enumerated().filter { $0.element == activeName }
            if matches.count == 1 { record["activeSheetIndex"] = .int(matches[0].offset + 1) }
        }
        return record
    }

    func documentResult(
        _ handle: DocumentHandle, request: Request, extra: [String: Value] = [:], full: Bool = true
    ) async throws -> StoreResult {
        var record = full ? try await documentRecord(handle.specifier) : try await documentRow(handle.specifier)
        record.merge(extra) { _, new in new }
        return done(.object(record), Place(handle), request: request, includeDocument: false)
    }

    func listDocuments() async throws -> StoreResult {
        let identifiers = try await documentIdentifiers()
        var rows: [Value] = []
        for identifier in identifiers {
            rows.append(.object(try await documentRow(Specifier.application.identified(NumbersTerms.document, .text(identifier)))))
        }
        return done(.object(["documents": .array(rows)]), objects: [])
    }

    func getDocument(_ request: Request) async throws -> StoreResult {
        try await documentResult(try await document(request), request: request)
    }

    func templateIdentifiers() async throws -> [String] {
        try await session.readEach(NumbersTerms.identifier, of: Specifier.application.every(NumbersTerms.template))
            .compactMap(\.textValue)
    }

    func listTemplates() async throws -> StoreResult {
        let templates = Specifier.application.every(NumbersTerms.template)
        let identifiers = try await session.readEach(NumbersTerms.identifier, of: templates)
        let names = try await session.readEach(NumbersTerms.name, of: templates)
        var rows: [Value] = []
        for (position, identifier) in identifiers.enumerated() where names.indices.contains(position) {
            guard let name = names[position].textValue, !name.isEmpty else { continue }
            rows.append(.object(["id": .string(identifier.textValue ?? ""), "name": .string(name)]))
        }
        return done(.object(["templates": .array(rows)]), objects: [])
    }

    func createDocument(_ request: Request) async throws -> StoreResult {
        var properties: [RecordField] = []
        var used: [String: Value] = [:]
        if let identifier = request.string("templateId"), !identifier.isEmpty {
            let templates = Specifier.application.every(NumbersTerms.template)
            let identifiers = try await session.readEach(NumbersTerms.identifier, of: templates).compactMap(\.textValue)
            let names = try await session.readEach(NumbersTerms.name, of: templates)
            guard let position = identifiers.firstIndex(of: identifier) else {
                throw ToolError.templateNotFound(
                    identifiers: identifiers.enumerated().map { place, known in
                        let name = names.indices.contains(place) ? names[place].textValue ?? "" : ""
                        return name.isEmpty ? known : "\(known) (\(name))"
                    })
            }
            used["template"] = .object([
                "id": .string(identifier), "name": .string(names.indices.contains(position) ? names[position].textValue ?? "" : ""),
            ])
            properties.append(
                RecordField(
                    NumbersTerms.documentTemplate.code,
                    .specifier(Specifier.application.element(NumbersTerms.template, position + 1))))
        }
        var data: EventValue?
        if let path = request.string("templatePath"), !path.isEmpty {
            data = .file(path)
            used["templateFile"] = .string(path)
        }
        let before = try await documentIdentifiers()
        let reply = try await session.make(NumbersTerms.document, in: .application, properties: properties, data: data)
        if case .specifier(let made) = reply,
            let identifier = try? await session.get(made.property(NumbersTerms.identifier)).textValue,
            !identifier.isEmpty
        {
            return try await documentResult(try await document(identifier: identifier), request: request, extra: used)
        }
        let created = try await documentIdentifiers().filter { !before.contains($0) }
        guard !created.isEmpty else {
            throw ToolError.numbersFailure(
                "Numbers answered the make command without an error and created no document: the open documents are the same as before.")
        }
        guard created.count == 1, let identifier = created.first else {
            throw ToolError.numbersFailure(
                "Numbers created documents but no single new identifier appeared. Check numbers_list_documents before trying again, so a second copy is not made."
            )
        }
        return try await documentResult(try await document(identifier: identifier), request: request, extra: used)
    }

    func openDocument(_ request: Request) async throws -> StoreResult {
        let path = request.string("path") ?? ""
        let wait = Duration.seconds(max(1, request.int("wait")))
        let reply: EventValue
        do {
            reply = try await session.send(NumbersTerms.Commands.open.event(direct: .file(path)), timeout: wait)
        } catch let failure as EventFailure where failure.number == EventFailure.timedOut {
            throw ToolError.openUnanswered(seconds: Int(wait.components.seconds))
        }
        guard case .specifier(let opened) = reply,
            let identifier = try? await session.get(opened.property(NumbersTerms.identifier)).textValue
        else {
            throw ToolError.numbersFailure(
                "Numbers did not open the file at that path. Check the path exists and is a Numbers document.")
        }
        return try await documentResult(try await document(identifier: identifier), request: request)
    }

    func writing(to path: String?, _ send: () async throws -> Void) async throws {
        do { try await send() } catch let failure as EventFailure where path != nil && (failure.number == -10000 || failure.number == 6) {
            throw ToolError.numbersCouldNotWrite(number: failure.number, path: path ?? "")
        }
    }

    func saveDocument(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        let path = request.string("path")
        let destination = (path?.isEmpty == false) ? path : nil
        if destination == nil, case .missing = try await session.get(target.specifier.property(NumbersTerms.file)) {
            throw ToolError.numbersFailure(
                "This document has never been saved and no path was given, so there is nowhere to save it to.")
        }
        var parameters: [(String, EventValue)] = []
        if let destination { parameters.append(("in", .file(destination))) }
        try await writing(to: destination) {
            try await session.send(NumbersTerms.Commands.save.event(direct: .specifier(target.specifier), parameters))
        }
        return try await documentResult(target, request: request)
    }

    func closeDocument(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        let saving = request.bool("saving")
        if saving, case .missing = try await session.get(target.specifier.property(NumbersTerms.file)) {
            throw ToolError.numbersFailure(
                "This document has never been saved. Closing with saving would make Numbers show its own save panel and block. Call numbers_save_document with a path first, then close."
            )
        }
        var record = try await documentRecord(target.specifier)
        record["closed"] = .bool(true)
        record["savedBeforeClosing"] = .bool(saving)
        let option = NumbersTerms.saveOptions.code(named: saving ? "yes" : "no")
        try await session.send(
            NumbersTerms.Commands.close.event(direct: .specifier(target.specifier), [("saving", .enumerated(option))]))
        return done(.object(record), Place(target), request: request, includeDocument: false)
    }

    func exportDocument(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        guard let format = NumbersTerms.exportFormats.code(for: request.string("format") ?? "") else {
            throw ToolError.badArgument(name: "as", reason: "Numbers has no export format by that name.")
        }
        let options = request.object("options")
        var fields: [RecordField] = []
        let record = NumbersTerms.exportOptions
        if options["excludeSummaryWorksheet"]?.boolValue == true {
            fields.append(RecordField(record.field("exclude summary worksheet"), .boolean(true)))
        }
        if let password = options["password"]?.stringValue {
            fields.append(RecordField(record.field("password"), .text(password)))
        }
        if let hint = options["passwordHint"]?.stringValue {
            fields.append(RecordField(record.field("password hint"), .text(hint)))
        }
        if let quality = options["imageQuality"]?.stringValue, let code = NumbersTerms.imageQualities.code(for: quality) {
            fields.append(RecordField(record.field("image quality"), .enumerated(code)))
        }
        if options["includeComments"]?.boolValue == true {
            fields.append(RecordField(record.field("include comments"), .boolean(true)))
        }
        let path = request.string("path") ?? ""
        var parameters: [(String, EventValue)] = [("to", .file(path)), ("as", .enumerated(format))]
        if !fields.isEmpty { parameters.append(("with properties", .record(fields))) }
        try await writing(to: path) {
            try await session.send(NumbersTerms.Commands.export.event(direct: .specifier(target.specifier), parameters))
        }
        return done(.object([:]), Place(target), request: request)
    }

    func setPassword(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        var parameters: [(String, EventValue)] = [
            ("to", .specifier(target.specifier)), ("saving in keychain", .boolean(request.bool("savingInKeychain"))),
        ]
        if let hint = request.string("hint") { parameters.append(("hint", .text(hint))) }
        try await session.send(
            NumbersTerms.Commands.setPassword.event(direct: .text(request.string("password") ?? ""), parameters))
        let row = try await documentRow(target.specifier)
        guard row["passwordProtected"] == .bool(true) else {
            throw ToolError.numbersFailure(
                "Numbers accepted the command but still reports the document as not password protected.")
        }
        return done(.object(row), Place(target), request: request, includeDocument: false)
    }

    func removePassword(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        try await session.send(
            NumbersTerms.Commands.removePassword.event(
                direct: .text(request.string("password") ?? ""), [("from", .specifier(target.specifier))]))
        let row = try await documentRow(target.specifier)
        guard row["passwordProtected"] == .bool(false) else {
            throw ToolError.numbersFailure(
                "Numbers accepted the command but still reports the document as password protected. The password may be wrong.")
        }
        return done(.object(row), Place(target), request: request, includeDocument: false)
    }

    func printDocument(_ request: Request) async throws -> StoreResult {
        let target = try await document(request)
        let settings = request.object("properties")
        let record = NumbersTerms.printSettings
        var fields: [RecordField] = []
        for (key, field) in [("copies", "copies"), ("startingPage", "starting page"), ("endingPage", "ending page")] {
            if let number = settings[key]?.intValue { fields.append(RecordField(record.field(field), .integer(number))) }
        }
        var parameters: [(String, EventValue)] = [("print dialog", .boolean(request.bool("printDialog")))]
        if !fields.isEmpty { parameters.append(("with properties", .record(fields))) }
        try await session.send(NumbersTerms.Commands.print.event(direct: .specifier(target.specifier), parameters))
        return done(.object(try await documentRow(target.specifier)), Place(target), request: request, includeDocument: false)
    }

    func windowRow(_ window: Specifier) async throws -> [String: Value] {
        let values = try await session.readProperties(NumbersTerms.windowProperties, of: window)
        var row: [String: Value] = [:]
        for definition in NumbersTerms.windowProperties {
            row[definition.name] = json(values[definition.name] ?? .missing, kind: definition.kind)
        }
        let shown = window.property(NumbersTerms.windowDocument.code)
        if let identifier = try? await session.get(shown.property(NumbersTerms.identifier)).textValue {
            let name = (try? await session.get(shown.property(NumbersTerms.name)).textValue) ?? ""
            row["document"] = .object(["id": .string(identifier), "name": .string(name)])
        } else {
            row["document"] = .null
        }
        return row
    }

    func windowObject(_ row: [String: Value]) -> TouchedObject {
        let name = row["name"]?.stringValue ?? ""
        return TouchedObject(
            name: name.isEmpty ? "(unnamed window)" : name, identifier: row["id"]?.intValue.map { "window \($0)" })
    }

    func listWindows() async throws -> StoreResult {
        let identifiers = try await session.readEach(NumbersTerms.identifier, of: Specifier.application.every(NumbersTerms.window))
        var rows: [Value] = []
        for position in identifiers.indices {
            rows.append(.object(try await windowRow(Specifier.application.element(NumbersTerms.window, position + 1))))
        }
        return done(.object(["windows": .array(rows)]), objects: [])
    }

    func updateWindow(_ request: Request) async throws -> StoreResult {
        let window = Specifier.application.identified(NumbersTerms.window, .integer(request.int("windowId")))
        let properties = request.object("properties")
        for definition in NumbersTerms.windowProperties where definition.writable {
            guard let value = properties[definition.name] else { continue }
            guard let encoded = encode(value, as: definition.kind) else {
                throw ToolError.badArgument(name: definition.name, reason: "the value for '\(definition.name)' is not one Numbers accepts.")
            }
            try await session.set(window.property(definition.code), to: encoded)
        }
        let row = try await windowRow(window)
        let differing = properties.filter { key, value in !Self.same(value, row[key] ?? .null) }.keys.sorted()
        guard differing.isEmpty else { throw Self.difference(differing) }
        let touched = windowObject(row)
        request.trace.note(touched)
        return done(.object(row), objects: [touched])
    }
}
