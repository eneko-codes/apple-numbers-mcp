import Foundation
import Synchronization
import Testing

@testable import NumbersMCPCore

private final class Holdings: Sendable {
    private let sheets = Mutex(2)
    private let tables = Mutex(2)
    var sheetCount: Int { sheets.withLock { $0 } }
    var tableCount: Int { tables.withLock { $0 } }
    func removeSheet() { sheets.withLock { $0 -= 1 } }
    func removeTable() { tables.withLock { $0 -= 1 } }
}

private func eventTarget(_ event: ScriptEvent) -> String {
    if case .specifier(let specifier)? = event.directObject { return describe(specifier) }
    return ""
}

@Suite("Names, the call log and what a refusal leaves untouched")
struct NamesAndLogTests {

    private let document = Fixtures.document
    private let sheet = "\(Fixtures.document).NmSh[2]"
    private let table = "\(Fixtures.document).NmSh[2].NmTb[1]"

    private func connection(documentName: String = "Budget") -> (FakeNumbersConnection, Holdings) {
        let holdings = Holdings()
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.answer("get \(document).pnam", .text(documentName))
        connection.answer("get \(sheet).pnam", .text("Plan"))
        connection.answer("get \(table).pnam", .text("Costs"))
        connection.react { event in
            let target = eventTarget(event)
            if event.eventID == "delo" {
                if target == sheet { holdings.removeSheet() }
                if target == table { holdings.removeTable() }
                return .missing
            }
            guard event.eventID == "cnte" else { return nil }
            let kind = event.parameter("kocl")
            if target == document, kind == .type(NumbersTerms.sheet) { return .integer(holdings.sheetCount) }
            if target == sheet, kind == .type(NumbersTerms.table) { return .integer(holdings.tableCount) }
            if target == table, kind == .type(NumbersTerms.row) { return .integer(5) }
            if target == table, kind == .type(NumbersTerms.column) { return .integer(3) }
            return .integer(1)
        }
        return (connection, holdings)
    }

    private func tools(_ connection: FakeNumbersConnection, files: any FileInspector = FakeFiles()) -> NumbersTools {
        NumbersTools(store: storeOf(connection), files: files, folders: ChosenFolders(paths: ["/Users/user/Downloads"], canWrite: true), timeout: .seconds(5))
    }

    private func run(
        _ tools: NumbersTools, _ name: String, _ arguments: [String: Value]
    ) async -> ToolResult {
        let output = await tools.handle(ToolCall(name: name, arguments: arguments)).withinTheStandard()
        return ToolResult(text: output.text, isError: output.isError, objects: output.objects, failure: output.failure, count: output.count)
    }

    private func changes(_ connection: FakeNumbersConnection) -> [ScriptEvent] {
        connection.events.filter { !["getd", "cnte"].contains($0.eventID.description) }
    }

    private func rpc(_ name: String, _ arguments: [String: Value]) -> String {
        let message: Value = [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [:]], "name": .string(name), "arguments": .object(arguments)],
        ]
        return String(decoding: (try? JSONEncoder().encode(message)) ?? Data(), as: UTF8.self)
    }

    @Test("A missing confirm is refused with what it acknowledges, before Numbers is even asked whether it is running")
    func confirmBeforeAvailability() async {
        for tool in ToolCatalog.all() where (tool.inputSchema.objectValue?["required"]?.arrayValue ?? []).contains("confirm") {
            #expect(!ToolCatalog.acknowledgement(of: tool).hasPrefix("its effect"), "\(tool.name)")
        }
        let store = FakeNumbersStore()
        store.availabilityValue = .notRunning
        let result = await call("numbers_delete_sheet", ["id": "D1", "sheet": 1, "expected_name": "Plan"], store: store)
        #expect(
            result.text == "numbers_delete_sheet requires confirm=true, which acknowledges that the sheet is deleted with everything on it and this server keeps no copy of it. Nothing was changed.",
            "\(result.text)")
        #expect(result.failure == "ToolError.confirmationRequired" && store.calls.isEmpty)
    }

    @Test("A document's name that differs changes nothing: not a write, not a delete, not a save")
    func documentNameMismatch() async {
        let (fake, _) = connection()
        let tools = tools(fake)
        let write = await run(tools, "numbers_write_range", ["id": "DOC-1", "sheet": 2, "table": 1, "range": "A1", "values": [[1]], "expected_name": "Other", "confirm": true])
        let close = await run(tools, "numbers_close_document", ["id": "DOC-1", "saving": "no", "expected_name": "Other", "confirm": true])
        let remove = await run(tools, "numbers_delete_rows", ["id": "DOC-1", "sheet": 2, "table": 1, "firstRow": 2, "expected_name": "Other", "confirm": true])
        let password = await run(tools, "numbers_set_password", ["id": "DOC-1", "password": "invented-secret", "expected_name": "Other", "confirm": true])
        for result in [write, close, remove, password] {
            #expect(result.isError && result.failure == "ToolError.nameMismatch", "\(result.text)")
            #expect(result.text == "The document with the id 'DOC-1' is named 'Budget', not 'Other'. Nothing was changed.", "\(result.text)")
            #expect(result.objects == [TouchedObject(name: "Budget", identifier: "DOC-1")])
        }
        #expect(changes(fake).isEmpty, "\(changes(fake))")
    }

    @Test("A sheet's or a table's name that differs changes nothing, and the error gives both names")
    func sheetAndTableNameMismatch() async {
        let (fake, holdings) = connection()
        let tools = tools(fake)
        let sheet = await run(tools, "numbers_delete_sheet", ["id": "DOC-1", "sheet": 2, "expected_name": "Sheet 1", "confirm": true])
        #expect(sheet.failure == "ToolError.nameMismatch")
        #expect(sheet.text == "Sheet 2 of the document 'Budget' is named 'Plan', not 'Sheet 1'. Nothing was changed.", "\(sheet.text)")
        #expect(sheet.objects == [TouchedObject(name: "Budget", identifier: "DOC-1")])
        let table = await run(tools, "numbers_delete_table", ["id": "DOC-1", "sheet": 2, "table": 1, "expected_name": "Table 1", "confirm": true])
        #expect(table.failure == "ToolError.nameMismatch")
        #expect(table.text == "Table 1 of sheet 2 ('Plan') of the document 'Budget' is named 'Costs', not 'Table 1'. Nothing was changed.", "\(table.text)")
        #expect(table.objects == [TouchedObject(name: "Budget / Plan", identifier: "DOC-1 sheet 2")])
        #expect(changes(fake).isEmpty && holdings.sheetCount == 2 && holdings.tableCount == 2)
    }

    @Test("A sheet and a table are deleted by their own names, ignoring case and spaces, and the result names the document, the sheet and the table")
    func deletingByOwnName() async {
        let (fake, holdings) = connection()
        let tools = tools(fake)
        let sheet = await run(tools, "numbers_delete_sheet", ["id": "DOC-1", "sheet": 2, "expected_name": " plan ", "confirm": true])
        #expect(!sheet.isError, "\(sheet.text)")
        #expect(sheet.text.contains("\"document\":{\"id\":\"DOC-1\",\"name\":\"Budget\"}"), "\(sheet.text)")
        #expect(sheet.text.contains("\"sheet\":{\"name\":\"Plan\",\"number\":2}"), "\(sheet.text)")
        #expect(sheet.objects == [TouchedObject(name: "Budget / Plan", identifier: "DOC-1 sheet 2")])
        let (second, _) = connection()
        let table = await run(self.tools(second), "numbers_delete_table", ["id": "DOC-1", "sheet": 2, "table": 1, "expected_name": "COSTS", "confirm": true])
        #expect(!table.isError, "\(table.text)")
        #expect(table.text.contains("\"table\":{\"name\":\"Costs\",\"number\":1}") && table.text.contains("\"sheet\":{\"name\":\"Plan\",\"number\":2}"), "\(table.text)")
        #expect(table.objects == [TouchedObject(name: "Budget / Plan / Costs", identifier: "DOC-1 sheet 2 table 1")])
        #expect(holdings.sheetCount == 1)
    }

    @Test("A table read, a range read and a row removal name their document, sheet and table, and the cells they touched")
    func resultsAreNamed() async {
        let (fake, _) = connection()
        let tools = tools(fake)
        let read = await run(tools, "numbers_read_range", ["id": "DOC-1", "sheet": 2, "table": 1, "range": "A1"])
        #expect(!read.isError, "\(read.text)")
        for part in ["\"document\":{\"id\":\"DOC-1\",\"name\":\"Budget\"}", "\"sheet\":{\"name\":\"Plan\",\"number\":2}", "\"table\":{\"name\":\"Costs\",\"number\":1}"] {
            #expect(read.text.contains(part), "\(part)")
        }
        #expect(read.objects == [TouchedObject(name: "Budget / Plan / Costs: A1", identifier: "DOC-1 sheet 2 table 1 A1")])
        let removed = await run(tools, "numbers_delete_rows", ["id": "DOC-1", "sheet": 2, "table": 1, "firstRow": 2, "expected_name": "budget", "confirm": true])
        #expect(removed.failure == "ToolError.numbersFailure" || !removed.isError)
        let listing = await run(tools, "numbers_list_tables", ["id": "DOC-1", "sheet": 2])
        #expect(listing.objects == [TouchedObject(name: "Budget / Plan", identifier: "DOC-1 sheet 2")])
        #expect(listing.text.contains("\"document\":{\"id\":\"DOC-1\",\"name\":\"Budget\"}") && listing.text.contains("\"sheet\":{\"name\":\"Plan\",\"number\":2}"))
    }

    @Test("A listing names every object it returned")
    func listingsNameTheirObjects() async {
        let documents = FakeNumbersConnection()
        documents.answer("get app.docu[*].ID  ", .list([.text("DOC-1")]))
        documents.answer("get app.docu[id \"DOC-1\"].ID  ", .text("DOC-1"))
        documents.answer("get app.docu[id \"DOC-1\"].pnam", .text("Budget"))
        let rows = await run(tools(documents), "numbers_list_documents", [:])
        #expect(rows.objects == [TouchedObject(name: "Budget", identifier: "DOC-1")], "\(rows.text)")
        let templates = FakeNumbersConnection()
        templates.answer("get app.tmpl[*].ID  ", .list([.text("T-1")]))
        templates.answer("get app.tmpl[*].pnam", .list([.text("Blank")]))
        let listed = await run(tools(templates), "numbers_list_templates", [:])
        #expect(listed.objects == [TouchedObject(name: "Blank", identifier: "T-1")])
    }

    @Test("A document's name ignores a trailing .numbers and letter case, and nothing else")
    func sameName() {
        #expect(DocumentHandle.sameName("Budget.numbers", " budget ") && DocumentHandle.sameName("Budget", "BUDGET.numbers"))
        #expect(!DocumentHandle.sameName("Budget", "Budgets") && !DocumentHandle.sameName("Budget", "Budget 2"))
    }

    @Test("A path macOS will not let the server look at is an error that says it was not verified, before anything is sent to Numbers")
    func unreadablePath() async {
        struct Unreadable: FileInspector {
            func state(atPath path: String) throws -> FileState? { throw ToolError.unreadablePath(path: path, code: EPERM) }
            func hasDraftMark(atPath path: String) -> Bool? { nil }
            func clearDraftMark(atPath path: String) -> Bool { false }
        }
        let (fake, _) = connection()
        let tools = tools(fake, files: Unreadable())
        let opened = await run(tools, "numbers_open_document", ["file": "/Users/user/Downloads/Budget.numbers"])
        #expect(opened.failure == "ToolError.unreadablePath" && opened.text.contains("not verified"))
        let saved = await run(
            tools, "numbers_save_document",
            ["id": "DOC-1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Downloads/New.numbers"])
        #expect(saved.failure == "ToolError.unreadablePath")
        #expect(changes(fake).isEmpty && !fake.events.contains { $0.eventID == "save" || $0.eventID == "odoc" })
    }

    @Test("A link inside a chosen folder that leads out of it is refused, and the status shows the chosen folders")
    func linkOut() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "numbers-folders-\(UUID().uuidString)")
        let work = root.appending(path: "Work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("invented".utf8).write(to: root.appending(path: "Out.numbers"))
        try FileManager.default.createSymbolicLink(at: work.appending(path: "In.numbers"), withDestinationURL: root.appending(path: "Out.numbers"))
        let folders = ChosenFolders(paths: [work.resolvingSymlinksInPath().path], canWrite: true)
        let tools = NumbersTools(store: storeOf(connection().0), files: LocalFileInspector(), folders: folders, timeout: .seconds(5))
        let opened = await tools.handle(ToolCall(name: "numbers_open_document", arguments: ["file": .string(work.appending(path: "In.numbers").path)]))
        #expect(opened.failure == "ToolError.outsideChosenFolders" && opened.text.contains("numbers_choose_folder"), "\(opened.text)")
        let status = await tools.handle(ToolCall(name: "numbers_status"))
        #expect(status.text.contains("numbers_choose_folder") && status.text.contains("Work"))
    }

    @Test("A destination or a source outside the chosen folders is refused before any event, and the refusal names the tool that chooses one")
    func foldersPassedOn() async {
        let (fake, _) = connection()
        let files = FakeFiles()
        files.script("/Users/user/Elsewhere", [FileState(modified: nil, size: 0, inode: 2)])
        files.script("/Users/user/Elsewhere/A.numbers", [file()])
        let tools = tools(fake, files: files)
        let save = await run(tools, "numbers_save_document", ["id": "DOC-1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Elsewhere/A.numbers"])
        let export = await run(tools, "numbers_export_document", ["id": "DOC-1", "to": "/Users/user/Documents/A.pdf", "as": "PDF"])
        let open = await run(tools, "numbers_open_document", ["file": "/Users/user/Elsewhere/A.numbers"])
        let template = await run(tools, "numbers_create_document", ["withData": "/Users/user/Elsewhere/A.numbers"])
        let image = await run(tools, "numbers_create_item", ["id": "DOC-1", "sheet": 2, "class": "image", "file": "/Users/user/Elsewhere/A.numbers"])
        let media = await run(tools, "numbers_update_item", ["id": "DOC-1", "sheet": 2, "class": "movie", "index": 1, "fileName": "/Users/user/Elsewhere/A.numbers", "expected_name": "Budget", "confirm": true])
        for result in [save, export, open, template, image, media] {
            #expect(result.failure == "ToolError.outsideChosenFolders", "\(result.text)")
        }
        #expect(save.text.contains("numbers_choose_folder") && open.text.contains("numbers_choose_folder") && save.text.contains("nothing was sent to Numbers"))
        #expect(changes(fake).isEmpty)
    }

    @Test("A write Numbers itself fails says what to do and that an alert may need dismissing")
    func numbersFailsToWrite() async {
        let (fake, _) = connection()
        fake.fail("expo \(document)", EventFailure(number: 6, message: nil))
        let files = FakeFiles()
        let export = await run(tools(fake, files: files), "numbers_export_document", ["id": "DOC-1", "to": "/Users/user/Downloads/A.pdf", "as": "PDF"])
        #expect(export.failure == "ToolError.numbersCouldNotWrite" && export.text.contains("alert") && export.text.contains("chosen folder"), "\(export.text)")
    }

    @Test("A password is in no line of the log, and the log of a refused delete holds the name that was expected")
    func logHoldsNoPassword() async {
        let secret = "correct-horse-battery"
        let lines = Mutex<[String]>([])
        let (fake, _) = connection()
        fake.fail("Pdel \(document)", EventFailure(number: -10000, message: "rejected \(secret)"))
        let handler = NumbersMCPServer.handler(tools: tools(fake)) { line in lines.withLock { $0.append(line) } }
        var answers: [String] = []
        for (name, arguments): (String, [String: Value]) in [
            ("numbers_remove_password", ["id": "DOC-1", "expected_name": "Budget", "confirm": true, "password": .string(secret)]),
            ("numbers_remove_password", ["id": "DOC-1", "expected_name": "Other", "confirm": true, "password": .string(secret)]),
            ("numbers_delete_sheet", ["id": "DOC-1", "sheet": 2, "expected_name": "Other", "confirm": true]),
        ] {
            answers.append(await handler.respond(to: rpc(name, arguments)) ?? "")
        }
        #expect(!answers.joined().contains(secret))
        let logged = lines.withLock { $0 }
        #expect(!logged.joined().contains(secret))
        #expect(logged.contains { $0.contains("\"tool\":\"numbers_delete_sheet\"") && $0.contains("\"phase\":\"begin\"") && $0.contains("\"name\":\"Other\"") })
        #expect(logged.contains { $0.contains("\"tool\":\"numbers_delete_sheet\"") && $0.contains("\"phase\":\"end\"") && $0.contains("\"error\":\"ToolError.nameMismatch\"") && $0.contains("\"name\":\"Budget\"") })
        #expect(answers.last?.contains("Sheet 2 of the document 'Budget' is named 'Plan', not 'Other'. Nothing was changed.") == true)
    }

    @Test("A success is logged once for a read and twice for a delete, with the names and the identifier")
    func logOfSuccess() async {
        let lines = Mutex<[String]>([])
        let (fake, _) = connection()
        let handler = NumbersMCPServer.handler(tools: tools(fake)) { line in lines.withLock { $0.append(line) } }
        _ = await handler.respond(to: rpc("numbers_get_table", ["id": "DOC-1", "sheet": 2, "table": 1]))
        _ = await handler.respond(to: rpc("numbers_delete_table", ["id": "DOC-1", "sheet": 2, "table": 1, "expected_name": "costs", "confirm": true]))
        let logged = lines.withLock { $0 }
        #expect(logged.count == 3, "\(logged)")
        #expect(logged.filter { $0.contains("numbers_get_table") }.count == 1)
        let deletes = logged.filter { $0.contains("numbers_delete_table") }
        #expect(deletes.count == 2 && deletes[0].contains("\"phase\":\"begin\"") && deletes[1].contains("\"phase\":\"end\""))
        #expect(deletes[1].contains("\"outcome\":\"done\"") && deletes[1].contains("\"identifier\":\"DOC-1 sheet 2 table 1\""), "\(deletes[1])")
        #expect(deletes[1].contains("\"effect\":\"delete\"") && deletes[1].contains("\"object\":\"table\""))
    }

}
