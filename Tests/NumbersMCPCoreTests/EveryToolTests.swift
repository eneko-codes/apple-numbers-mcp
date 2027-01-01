import Foundation
import Testing

@testable import NumbersMCPCore

private struct MainPath: Sendable {
    let tool: String
    let arguments: [String: Value]
    let operation: StoreOperation?
}

private let address: [String: Value] = ["id": "D1", "sheet": 1, "table": 2]
private let sheet: [String: Value] = ["id": "D1", "sheet": 1]

private func plus(_ base: [String: Value], _ extra: [String: Value]) -> [String: Value] {
    base.merging(extra) { _, new in new }
}

private let named: [String: Value] = ["expected_name": "Budget", "confirm": true]
private let sheetNamed: [String: Value] = ["expected_name": "Sheet 1", "confirm": true]
private let tableNamed: [String: Value] = ["expected_name": "Costs", "confirm": true]

private let mainPaths: [MainPath] = [
    MainPath(tool: "numbers_status", arguments: [:], operation: nil),
    MainPath(tool: "numbers_list_documents", arguments: [:], operation: .listDocuments),
    MainPath(tool: "numbers_get_document", arguments: ["id": "D1"], operation: .getDocument),
    MainPath(tool: "numbers_list_templates", arguments: [:], operation: .listTemplates),
    MainPath(tool: "numbers_list_windows", arguments: [:], operation: .listWindows),
    MainPath(tool: "numbers_list_sheets", arguments: ["id": "D1"], operation: .listSheets),
    MainPath(tool: "numbers_list_tables", arguments: sheet, operation: .listTables),
    MainPath(tool: "numbers_get_table", arguments: address, operation: .getTable),
    MainPath(tool: "numbers_read_range", arguments: plus(address, ["range": "A1:B2"]), operation: .readRange),
    MainPath(tool: "numbers_list_items", arguments: sheet, operation: .listItems),
    MainPath(tool: "numbers_get_item", arguments: plus(sheet, ["class": "shape", "index": 1]), operation: .getItem),
    MainPath(tool: "numbers_create_document", arguments: [:], operation: .createDocument),
    MainPath(tool: "numbers_open_document", arguments: ["file": "/Users/user/Downloads/in.numbers"], operation: .openDocument),
    MainPath(tool: "numbers_save_document", arguments: plus(["id": "D1"], named), operation: .saveDocument),
    MainPath(tool: "numbers_close_document", arguments: plus(["id": "D1", "saving": "no"], named), operation: .closeDocument),
    MainPath(
        tool: "numbers_export_document", arguments: ["id": "D1", "to": "/Users/user/Downloads/out.pdf", "as": "PDF"],
        operation: .exportDocument),
    MainPath(tool: "numbers_set_password", arguments: plus(["id": "D1", "password": "invented-secret"], named), operation: .setPassword),
    MainPath(tool: "numbers_remove_password", arguments: plus(["id": "D1", "password": "invented-secret"], named), operation: .removePassword),
    MainPath(tool: "numbers_print_document", arguments: plus(["id": "D1"], named), operation: .printDocument),
    MainPath(tool: "numbers_update_window", arguments: ["id": 3, "index": 1], operation: .updateWindow),
    MainPath(tool: "numbers_create_sheet", arguments: ["id": "D1", "name": "Plan"], operation: .createSheet),
    MainPath(tool: "numbers_update_sheet", arguments: plus(sheet, ["name": "Plan"]), operation: .updateSheet),
    MainPath(tool: "numbers_delete_sheet", arguments: plus(sheet, sheetNamed), operation: .deleteSheet),
    MainPath(tool: "numbers_create_table", arguments: plus(sheet, ["name": "Costs"]), operation: .createTable),
    MainPath(tool: "numbers_update_table", arguments: plus(address, ["name": "Costs"]), operation: .updateTable),
    MainPath(tool: "numbers_delete_table", arguments: plus(address, tableNamed), operation: .deleteTable),
    MainPath(tool: "numbers_write_range", arguments: plus(address, plus(["range": "A1", "values": [[1, "a"]]], named)), operation: .writeRange),
    MainPath(tool: "numbers_format_range", arguments: plus(address, ["range": "A1:B2", "fontName": "Helvetica"]), operation: .formatRange),
    MainPath(tool: "numbers_clear_range", arguments: plus(address, plus(["range": "A1:B2"], named)), operation: .clearRange),
    MainPath(tool: "numbers_merge_range", arguments: plus(address, plus(["range": "A1:B2"], named)), operation: .mergeRange),
    MainPath(tool: "numbers_unmerge_range", arguments: plus(address, ["range": "A1:B2"]), operation: .unmergeRange),
    MainPath(tool: "numbers_sort_table", arguments: plus(address, plus(["by": 1], named)), operation: .sortTable),
    MainPath(tool: "numbers_transpose_table", arguments: address, operation: .transposeTable),
    MainPath(tool: "numbers_create_row", arguments: plus(address, ["row": 1, "side": "below"]), operation: .addRows),
    MainPath(tool: "numbers_create_column", arguments: plus(address, ["column": 1, "side": "after"]), operation: .addColumns),
    MainPath(tool: "numbers_update_row", arguments: plus(address, ["firstRow": 1, "height": 20]), operation: .updateRows),
    MainPath(tool: "numbers_update_column", arguments: plus(address, ["firstColumn": 1, "width": 80]), operation: .updateColumns),
    MainPath(tool: "numbers_delete_rows", arguments: plus(address, plus(["firstRow": 2], named)), operation: .removeRows),
    MainPath(tool: "numbers_delete_columns", arguments: plus(address, plus(["firstColumn": 2], named)), operation: .removeColumns),
    MainPath(tool: "numbers_create_item", arguments: plus(sheet, ["class": "shape"]), operation: .createItem),
    MainPath(tool: "numbers_update_item", arguments: plus(sheet, plus(["class": "shape", "index": 1, "opacity": 50], named)), operation: .updateItem),
    MainPath(tool: "numbers_delete_item", arguments: plus(sheet, plus(["class": "shape", "index": 1], named)), operation: .deleteItem),
]

private func readyStore() -> FakeNumbersStore {
    let store = FakeNumbersStore()
    store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Budget.numbers") }
    store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Budget.numbers") }
    store.on(.getTable) { _ in .object(["rowCount": 10, "columnCount": 4]) }
    return store
}

private func readyFiles() -> FakeFiles {
    let files = FakeFiles()
    files.script("/Users/user/Budget.numbers", [file(10), file(20)])
    files.script("/Users/user/Downloads/out.pdf", [nil, file()])
    files.script("/Users/user/Downloads/in.numbers", [file()])
    return files
}

func toolSchema(_ name: String) -> (properties: [String: Value], required: [String]) {
    let tool = ToolCatalog.all().first { $0.name == name }
    let schema = tool?.inputSchema.objectValue ?? [:]
    return (schema["properties"]?.objectValue ?? [:], (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))
}

@Suite("Every tool")
struct EveryToolTests {

    @Test("Every tool of the catalogue has a main path here, and none that is not in it")
    func complete() {
        let handled = ToolCatalog.all().map(\.name).filter { !$0.hasSuffix(ChosenFolders.toolSuffix) }
        #expect(Set(mainPaths.map(\.tool)) == Set(handled) && mainPaths.count == handled.count)
    }

    @Test("Every tool's main path succeeds and reaches the store with its operation")
    func mainPath() async {
        for path in mainPaths {
            let store = readyStore()
            let result = await call(path.tool, path.arguments, store: store, files: readyFiles())
            #expect(!result.isError, "\(path.tool): \(result.text)")
            #expect(store.calls.last?.operation == path.operation, "\(path.tool)")
        }
    }

    @Test("Leaving out any required argument is refused before Numbers is asked anything")
    func requiredArguments() async {
        for path in mainPaths {
            let required = toolSchema(path.tool).required
            for name in required {
                var arguments = path.arguments
                arguments[name] = nil
                let store = readyStore()
                let result = await call(path.tool, arguments, store: store, files: readyFiles())
                #expect(result.isError, "\(path.tool) without \(name)")
                #expect(store.calls.isEmpty, "\(path.tool) without \(name) reached Numbers")
            }
        }
    }

    @Test("An argument a tool does not list is refused before anything else")
    func unlistedArgument() async {
        for path in mainPaths {
            let store = readyStore()
            let result = await call(path.tool, plus(path.arguments, ["nonsense": 1]), store: store, files: readyFiles())
            #expect(result.isError && result.text.contains("'nonsense' is not an argument of \(path.tool)"), "\(path.tool)")
            #expect(store.calls.isEmpty, "\(path.tool)")
        }
    }

    @Test("A wrong type for any argument is refused, never coerced")
    func wrongTypes() async {
        for path in mainPaths {
            for (name, schema) in toolSchema(path.tool).properties.sorted(by: { $0.key < $1.key }) {
                let type = schema.objectValue?["type"]?.stringValue
                let wrong: Value
                switch type {
                case "integer", "number", "boolean": wrong = "text"
                case "string": wrong = 7
                case "array": wrong = "text"
                case "object": wrong = "text"
                default: continue
                }
                let store = readyStore()
                let result = await call(path.tool, plus(path.arguments, [name: wrong]), store: store, files: readyFiles())
                #expect(result.isError, "\(path.tool) \(name)")
            }
        }
    }

    @Test("Every bounded number is either refused or moved into its range with a notice, one below and one above")
    func bounds() async {
        for path in mainPaths {
            for (name, schema) in toolSchema(path.tool).properties.sorted(by: { $0.key < $1.key }) {
                guard let fields = schema.objectValue, let type = fields["type"]?.stringValue,
                    type == "integer" || type == "number",
                    let low = fields["minimum"]?.doubleValue, let high = fields["maximum"]?.doubleValue
                else { continue }
                for asked in [low - 1, high + 1] {
                    let value: Value = type == "integer" ? .int(Int(asked)) : .double(asked)
                    let arguments = plus(path.arguments, [name: value])
                    let result = await call(path.tool, arguments, store: readyStore(), files: readyFiles())
                    let refused = result.isError && result.text.contains(name)
                    let moved = !result.isError && result.text.contains("\(name)=") && result.text.contains("was used")
                    #expect(refused || moved, "\(path.tool) \(name)=\(asked): \(result.text.prefix(200))")
                }
            }
        }
    }

    @Test("A listing's limit is moved into the range its schema states")
    func listingLimits() async {
        let listings: [(String, [String: Value], String)] = [
            ("numbers_list_documents", [:], "limit=1000 is outside 1–100; 100 was used."),
            ("numbers_list_templates", [:], "limit=1000 is outside 1–100; 100 was used."),
            ("numbers_list_windows", [:], "limit=1000 is outside 1–100; 100 was used."),
            ("numbers_list_tables", sheet, "limit=1000 is outside 1–100; 100 was used."),
            ("numbers_list_items", sheet, "limit=1000 is outside 1–100; 100 was used."),
            ("numbers_list_sheets", ["id": "D1"], "limit=1000 is outside 1–50; 50 was used."),
        ]
        for (tool, base, notice) in listings {
            let result = await call(tool, plus(base, ["limit": 1000]), store: readyStore())
            #expect(result.text.hasPrefix(notice), "\(tool)")
            let low = await call(tool, plus(base, ["limit": 0]), store: readyStore())
            #expect(low.text.hasPrefix("limit=0 is outside 1–"), "\(tool)")
        }
    }
}

@Suite("Reads of documents, windows and tables")
struct ReadToolTests {

    @Test("numbers_get_document asks for the document it is given")
    func getDocumentSends() async throws {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(name: "Plan") }
        let result = await call("numbers_get_document", ["id": "D7"], store: store)
        #expect(result.text.contains("Plan"))
        #expect(try #require(store.calls.first).arguments["id"] == .string("D7"))
        let blank = await call("numbers_get_document", ["id": "  "], store: store)
        #expect(blank.isError)
    }

    @Test("Templates are listed in name order and paged")
    func templates() async {
        let store = FakeNumbersStore()
        store.on(.listTemplates) { _ in
            .object(["templates": .array([
                .object(["id": "t2", "name": "Budget"]), .object(["id": "t1", "name": "Blank"]),
                .object(["id": "t3", "name": "checklist"]),
            ])])
        }
        let result = await call("numbers_list_templates", ["limit": 2], store: store)
        #expect(result.text.hasPrefix("Showing 1–2 of 3 templates. Pass offset=2 for the next page.\n\n"))
        let blank = result.text.range(of: "Blank")
        let budget = result.text.range(of: "Budget")
        #expect(blank != nil && budget != nil && blank!.lowerBound < budget!.lowerBound)
        #expect(!result.text.contains("checklist"))
    }

    @Test("Windows are listed front to back and paged")
    func windows() async {
        let store = FakeNumbersStore()
        store.on(.listWindows) { _ in
            .object(["windows": .array([
                .object(["id": 20, "index": 2]), .object(["id": 10, "index": 1]), .object(["id": 30, "index": 3]),
            ])])
        }
        let result = await call("numbers_list_windows", ["limit": 2], store: store)
        #expect(result.text.hasPrefix("Showing 1–2 of 3 windows. Pass offset=2 for the next page.\n\n"))
        #expect(result.text.contains("\"id\":10") && result.text.contains("\"id\":20"))
        #expect(!result.text.contains("\"id\":30"))
        let past = await call("numbers_list_windows", ["offset": 5], store: store)
        #expect(past.text.hasPrefix("Showing 0 of 3 windows: offset=5 is past the end."))
    }

    @Test("A table listing is paged by the store and announced, and needs a sheet that exists")
    func tables() async throws {
        let store = FakeNumbersStore()
        store.on(.listTables) { arguments in
            let offset = arguments["offset"]?.intValue ?? 0
            let rows = (offset..<min(offset + (arguments["limit"]?.intValue ?? 0), 30)).map {
                Value.object(["index": .int($0 + 1), "name": .string("T\($0)")])
            }
            return .object(["total": 30, "tables": .array(rows)])
        }
        let result = await call("numbers_list_tables", plus(sheet, ["limit": 10, "offset": 10]), store: store)
        #expect(result.text.hasPrefix("Showing 11–20 of 30 tables. Pass offset=20 for the next page.\n\n"))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["sheet"] == .int(1) && sent.arguments["limit"] == .int(10) && sent.arguments["offset"] == .int(10))
        for bad in [0, -1] {
            let refused = await call("numbers_list_tables", ["id": "D1", "sheet": .int(bad)], store: store)
            #expect(refused.isError && refused.text.contains("sheet"))
        }
    }

    @Test("numbers_get_table sends the full address and returns what the store held")
    func getTable() async throws {
        let store = FakeNumbersStore()
        store.on(.getTable) { _ in .object(["name": "Costs", "rowCount": 4, "locked": false]) }
        let result = await call("numbers_get_table", address, store: store)
        #expect(result.text.contains("Costs"))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["id"] == .string("D1") && sent.arguments["sheet"] == .int(1) && sent.arguments["table"] == .int(2))
        let refused = await call("numbers_get_table", ["id": "D1", "sheet": 1, "table": 0], store: store)
        #expect(refused.isError && refused.text.contains("table"))
    }

    @Test("Items are listed by class with the frame properties, and counts travel with the page")
    func items() async throws {
        let store = FakeNumbersStore()
        store.on(.listItems) { _ in
            .object(["total": 3, "items": .array([.object(["class": "shape", "index": 1]), .object(["class": "shape", "index": 2])]),
                     "counts": .object(["shape": 3])])
        }
        let result = await call("numbers_list_items", plus(sheet, ["class": "shape", "limit": 2]), store: store)
        #expect(result.text.hasPrefix("Showing 1–2 of 3 items. Pass offset=2 for the next page.\n\n"))
        #expect(result.text.contains("\"counts\""))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["classes"] == .array(["shape"]))
        #expect(sent.arguments["properties"] == .array(["position", "width", "height"]))
        let everything = await call("numbers_list_items", sheet, store: store)
        #expect(!everything.isError)
        #expect(store.calls.last?.arguments["classes"]?.arrayValue?.count == ItemClass.allCases.count)
        let unknown = await call("numbers_list_items", plus(sheet, ["class": "table"]), store: store)
        #expect(unknown.isError)
    }
}

@Suite("Creating and opening documents")
struct DocumentCreationTests {

    @Test("A document is created from a template id or from a template file, not both")
    func creating() async throws {
        let store = FakeNumbersStore()
        store.on(.createDocument) { _ in document(id: "N1") }
        let byTemplate = await call("numbers_create_document", ["documentTemplate": "tpl-blank"], store: store)
        #expect(!byTemplate.isError)
        #expect(try #require(store.calls.first).arguments["templateId"] == .string("tpl-blank"))
        let files = FakeFiles()
        files.script("/Users/user/Downloads/t.nmbtemplate", [file()])
        let byFile = await call("numbers_create_document", ["withData": "/Users/user/Downloads/t.nmbtemplate"], store: store, files: files)
        #expect(!byFile.isError)
        #expect(store.calls.last?.arguments["templatePath"] == .string("/Users/user/Downloads/t.nmbtemplate"))
        let before = store.calls.count
        let both = await call(
            "numbers_create_document", ["documentTemplate": "x", "withData": "/Users/user/Downloads/t.nmbtemplate"], store: store, files: files)
        let missing = await call("numbers_create_document", ["withData": "/Users/user/Downloads/none.nmbtemplate"], store: store, files: files)
        let relative = await call("numbers_create_document", ["withData": "t.nmbtemplate"], store: store, files: files)
        #expect(both.isError && missing.isError && relative.isError)
        #expect(store.calls.count == before)
    }

    @Test("An unknown template is answered with the ids that exist")
    func unknownTemplate() async {
        let store = FakeNumbersStore()
        store.on(.createDocument) { _ in throw ToolError.templateNotFound(identifiers: ["a", "b"]) }
        let result = await call("numbers_create_document", ["documentTemplate": "zzz"], store: store)
        #expect(result.isError && result.text.contains("numbers_list_templates") && result.text.contains("a, b"))
    }

    @Test("Opening needs an absolute path to a file that exists, and an unanswered password prompt is explained")
    func opening() async throws {
        let store = FakeNumbersStore()
        let files = FakeFiles()
        files.script("/Users/user/Downloads/in.numbers", [file()])
        let relative = await call("numbers_open_document", ["file": "in.numbers"], store: store, files: files)
        let missing = await call("numbers_open_document", ["file": "/Users/user/Downloads/none.numbers"], store: store, files: files)
        #expect(relative.isError && missing.isError)
        #expect(store.calls.isEmpty)
        let opened = await call("numbers_open_document", ["file": "/Users/user/Downloads/in.numbers"], store: store, files: files)
        #expect(!opened.isError)
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["path"] == .string("/Users/user/Downloads/in.numbers"))
        #expect(sent.arguments["wait"] == .int(Int(Configuration.openWait.components.seconds)))
        store.on(.openDocument) { _ in throw ToolError.openUnanswered(seconds: 45) }
        let waiting = await call("numbers_open_document", ["file": "/Users/user/Downloads/in.numbers"], store: store, files: files)
        #expect(waiting.isError && waiting.text.contains("password") && waiting.text.contains("45 seconds"))
    }
}

@Suite("Passwords")
struct PasswordTests {

    private let secret = "invented-secret"
    private let hint = "invented-hint"

    @Test("A password is required, and is forwarded to Numbers untouched")
    func forwarded() async throws {
        let store = FakeNumbersStore()
        store.on(.setPassword) { _ in document() }
        store.on(.removePassword) { _ in document() }
        for tool in ["numbers_set_password", "numbers_remove_password"] {
            let empty = await call(tool, plus(["id": "D1", "password": ""], named), store: store)
            let blank = await call(tool, plus(["id": "D1"], named), store: store)
            #expect(empty.isError && blank.isError, "\(tool)")
        }
        #expect(store.calls.isEmpty)
        let padded = " \(secret) "
        _ = await call("numbers_set_password", plus(["id": "D1", "password": .string(padded), "hint": .string(hint), "savingInKeychain": true], named), store: store)
        let sent = try #require(store.calls.last)
        #expect(sent.arguments["password"] == .string(padded))
        #expect(sent.arguments["hint"] == .string(hint))
        #expect(sent.arguments["savingInKeychain"] == .bool(true))
        _ = await call("numbers_remove_password", plus(["id": "D1", "password": .string(secret)], named), store: store)
        #expect(store.calls.last?.arguments["password"] == .string(secret))
    }

    @Test("No result and no error of a tool that takes a password repeats it, whatever Numbers answers")
    func neverRepeated() async {
        let failures: [@Sendable ([String: Value]) throws -> Value] = [
            { _ in document() },
            { arguments in throw EventFailure(number: -10000, message: "cannot use \(arguments["password"]?.stringValue ?? "")") },
            { arguments in throw NSError(domain: "Other", code: 3, userInfo: [NSLocalizedDescriptionKey: arguments["password"]?.stringValue ?? ""]) },
        ]
        let landing = FakeFiles()
        for (index, handler) in failures.enumerated() {
            let store = FakeNumbersStore()
            for operation in [StoreOperation.setPassword, .removePassword, .exportDocument] { store.on(operation, handler) }
            let results = [
                await call("numbers_set_password", plus(["id": "D1", "password": .string(secret), "hint": .string(hint)], named), store: store),
                await call("numbers_remove_password", plus(["id": "D1", "password": .string(secret)], named), store: store),
                await call(
                    "numbers_export_document",
                    ["id": "D1", "to": "/Users/user/Downloads/p.pdf", "as": "PDF", "password": .string(secret), "passwordHint": .string(hint)],
                    store: store, files: landing),
            ]
            for result in results {
                if index > 0 { #expect(result.isError) }
                if index == 1 { #expect(result.text == "Numbers did not carry out an Apple event (error -10000)") }
                if index == 2 { #expect(result.text == "Numbers answered with something this server did not expect.") }
                #expect(!result.text.contains(secret), "answer \(index)")
                #expect(!result.text.contains(hint))
            }
        }
    }

    @Test("A refused call does not echo a password either")
    func refusals() async {
        let store = FakeNumbersStore()
        let results = [
            await call("numbers_set_password", plus(["id": "D1", "password": .string(secret), "colour": 1], named), store: store),
            await call("numbers_set_password", plus(["id": 5, "password": .string(secret)], named), store: store),
            await call("numbers_remove_password", plus(["id": "D1", "password": .string(secret), "hint": "x"], named), store: store),
            await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/p.csv", "as": "PDF", "password": .string(secret)], store: store),
        ]
        for result in results {
            #expect(result.isError)
            #expect(!result.text.contains(secret))
        }
        #expect(store.calls.isEmpty)
    }

    @Test("The log names an error by its kind, never by what it says")
    func logKind() {
        let kind = Diagnostics.kind(of: ToolError.numbersFailure("wrong password \(secret)"))
        #expect(kind.hasSuffix("ToolError.numbersFailure"))
        #expect(!kind.contains(secret))
        #expect(!Diagnostics.kind(of: ToolError.badArgument(name: "password", reason: secret)).contains(secret))
    }
}

@Suite("Cell writes")
struct CellWriteTests {

    private func write(_ values: Value, range: String = "B2", store: FakeNumbersStore) async -> ToolResult {
        await call("numbers_write_range", plus(["id": "D1", "sheet": 1, "table": 1, "range": .string(range), "values": values], named), store: store)
    }

    @Test("A write that ran out of time says how many cells went in and which cell it stopped before")
    func stopsAtTheBudget() async throws {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in
            .object([
                "cellsWritten": 3, "cellsSkipped": 0, "complete": false, "stoppedAt": "C3",
                "differenceCount": 0, "differences": .array([]),
            ])
        }
        let result = await write([[1, 2], [3, 4]], store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix("Partial: the time limit was reached after 3 cells written."))
        #expect(result.text.contains("Writing stopped before C3."))
        #expect(result.text.contains("\"stoppedAt\":\"C3\""))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["budget"] == .int(Configuration.cellBudgetSeconds))
    }

    @Test("A write that finished carries no stop notice")
    func finished() async {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in
            .object(["cellsWritten": 2, "cellsSkipped": 0, "complete": true, "stoppedAt": .null, "differenceCount": 0, "differences": .array([])])
        }
        let result = await write([[1, 2]], store: store)
        #expect(!result.text.contains("Partial") && !result.text.contains("stopped before"))
    }

    @Test("Cells that Numbers kept differently are listed with what was asked and what was found")
    func differences() async {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in
            .object([
                "cellsWritten": 1, "complete": true, "differenceCount": 1,
                "differences": .array([.object(["cell": "B2", "asked": "1/2", "found": "2026-02-01"])]),
            ])
        }
        let result = await write([["1/2"]], store: store)
        #expect(result.text.contains("\"differenceCount\":1") && result.text.contains("2026-02-01"))
    }

    @Test("A write Numbers did not keep is an error, not a success")
    func notKept() async {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in throw ToolError.numbersFailure("Numbers accepted every cell write but reads every written cell back empty.") }
        let result = await write([[1]], store: store)
        #expect(result.isError && result.text.contains("empty"))
    }

    @Test("A range that does not fit the table is refused with the argument named")
    func outside() async {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in throw ToolError.badArgument(name: "range", reason: "outside the table") }
        let result = await write([[1]], store: store)
        #expect(result.isError && result.text.contains("range"))
    }

    @Test("A single value fills a one-cell range and a grid must match a larger one")
    func shapes() async {
        let store = FakeNumbersStore()
        let same = await write([[1, 2], [3, 4]], range: "A1:B2", store: store)
        #expect(!same.isError)
        let wrong = await write([[1, 2]], range: "A1:B2", store: store)
        #expect(wrong.isError)
        let text = await write([[.string(String(repeating: "x", count: Configuration.maximumTextPerWrite + 1))]], store: store)
        #expect(text.isError)
    }
}

@Suite("Files exported")
struct FileSafetyTests {

    @Test("Each export format demands its own extension, and a destination that exists is never written")
    func exportFormats() async {
        for format in ToolCatalog.exportFormats {
            let expected = ToolCatalog.exportExtensions[format] ?? ""
            let other = expected == "pdf" ? "csv" : "pdf"
            let store = FakeNumbersStore()
            let wrong = await call("numbers_export_document", ["id": "D1", "to": .string("/Users/user/Downloads/a.\(other)"), "as": .string(format)], store: store)
            #expect(wrong.isError, "\(format)")
            let taken = FakeFiles()
            taken.script("/Users/user/Downloads/a.\(expected)", [file()])
            let refused = await call("numbers_export_document", ["id": "D1", "to": .string("/Users/user/Downloads/a.\(expected)"), "as": .string(format)], store: store, files: taken)
            #expect(refused.isError && refused.text.contains("never overwrites"), "\(format)")
            let landing = FakeFiles()
            landing.script("/Users/user/Downloads/a.\(expected)", [nil, file()])
            let done = await call("numbers_export_document", ["id": "D1", "to": .string("/Users/user/Downloads/a.\(expected)"), "as": .string(format)], store: store, files: landing)
            #expect(!done.isError, "\(format)")
            #expect(store.calls.count == 1, "\(format)")
        }
    }

    @Test("Export options are forwarded to Numbers as given")
    func exportOptions() async throws {
        let store = FakeNumbersStore()
        let landing = FakeFiles()
        landing.script("/Users/user/Downloads/a.xlsx", [nil, file()])
        let result = await call(
            "numbers_export_document",
            ["id": "D1", "to": "/Users/user/Downloads/a.xlsx", "as": "Microsoft Excel", "excludeSummaryWorksheet": true, "imageQuality": "Best", "includeComments": true],
            store: store, files: landing)
        #expect(!result.isError, "\(result.text)")
        let options = try #require(store.calls.first?.arguments["options"]?.objectValue)
        #expect(options["excludeSummaryWorksheet"] == .bool(true))
        #expect(options["imageQuality"] == .string("Best"))
        #expect(options["includeComments"] == .bool(true))
        let bad = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/b.xlsx", "as": "Microsoft Excel", "imageQuality": "Ultra"], store: store, files: FakeFiles())
        #expect(bad.isError)
    }
}

@Suite("Sheets, rows, columns, formats and windows")
struct StructureToolTests {

    @Test("A sheet is renamed, made active or both, and an empty change is refused")
    func updateSheet() async throws {
        let store = FakeNumbersStore()
        let nothing = await call("numbers_update_sheet", sheet, store: store)
        #expect(nothing.isError)
        let renamed = await call("numbers_update_sheet", plus(sheet, ["name": "  Plan  "]), store: store)
        #expect(!renamed.isError)
        #expect(try #require(store.calls.first).arguments["name"] == .string("Plan"))
        #expect(store.calls.first?.arguments["active"] == .bool(false))
        let active = await call("numbers_update_sheet", plus(sheet, ["active": true]), store: store)
        #expect(!active.isError)
        #expect(store.calls.last?.arguments["name"] == nil && store.calls.last?.arguments["active"] == .bool(true))
        let zero = await call("numbers_update_sheet", ["id": "D1", "sheet": 0, "name": "x"], store: store)
        #expect(zero.isError)
        #expect(store.calls.count == 2)
    }

    @Test("A failed read-back from the store is the tool's error")
    func readBackFailure() async {
        let store = FakeNumbersStore()
        store.on(.updateSheet) { _ in throw ToolError.numbersFailure("Numbers accepted the change but the sheet is still named Sheet 1.") }
        let result = await call("numbers_update_sheet", plus(sheet, ["name": "Plan"]), store: store)
        #expect(result.isError && result.text.contains("still named"))
    }

    @Test("Columns are added before or after a column, counted into 1–50")
    func addColumn() async throws {
        let store = FakeNumbersStore()
        let result = await call("numbers_create_column", plus(address, ["column": 3, "side": "before", "count": 80]), store: store)
        #expect(result.text.hasPrefix("count=80 is outside 1–50; 50 was used."))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["column"] == .int(3) && sent.arguments["side"] == .string("before") && sent.arguments["count"] == .int(50))
        let wrongSide = await call("numbers_create_column", plus(address, ["column": 3, "side": "above"]), store: store)
        let beyond = await call("numbers_create_column", plus(address, ["column": 1001, "side": "after"]), store: store)
        let zero = await call("numbers_create_column", plus(address, ["column": 0, "side": "after"]), store: store)
        #expect(wrongSide.isError && beyond.isError && zero.isError)
        #expect(store.calls.count == 1)
    }

    @Test("Column widths cover a span of at most 100 columns and a width inside its range")
    func updateColumn() async throws {
        let store = FakeNumbersStore()
        let span = await call("numbers_update_column", plus(address, ["firstColumn": 2, "lastColumn": 4, "width": 90]), store: store)
        #expect(!span.isError)
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["firstColumn"] == .int(2) && sent.arguments["lastColumn"] == .int(4))
        let single = await call("numbers_update_column", plus(address, ["firstColumn": 7, "width": 90]), store: store)
        #expect(!single.isError && store.calls.last?.arguments["lastColumn"] == .int(7))
        let exact = await call("numbers_update_column", plus(address, ["firstColumn": 1, "lastColumn": 100, "width": 90]), store: store)
        #expect(!exact.isError)
        let over = await call("numbers_update_column", plus(address, ["firstColumn": 1, "lastColumn": 101, "width": 90]), store: store)
        let backwards = await call("numbers_update_column", plus(address, ["firstColumn": 5, "lastColumn": 4, "width": 90]), store: store)
        let noWidth = await call("numbers_update_column", plus(address, ["firstColumn": 1]), store: store)
        #expect(over.isError && backwards.isError && noWidth.isError)
        let wide = await call("numbers_update_column", plus(address, ["firstColumn": 1, "width": 20_000]), store: store)
        #expect(wide.text.hasPrefix("width=20000.0 is outside 1.0–10000.0; 10000.0 was used."))
        #expect(store.calls.last?.arguments["width"] == .double(10_000))
    }

    @Test("Sorting needs a column given as a letter or a number, defaults to ascending and takes an optional row range")
    func sorting() async throws {
        let store = FakeNumbersStore()
        let plain = await call("numbers_sort_table", plus(address, plus(["by": 2], named)), store: store)
        #expect(!plain.isError, "\(plain.text)")
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["column"] == .int(2) && sent.arguments["direction"] == .string("ascending"))
        #expect(sent.arguments["firstRow"] == nil && sent.arguments["expectedDocumentName"] == .string("Budget"))
        let ranged = await call("numbers_sort_table", plus(address, plus(["by": 1, "direction": "descending", "inRows": "A2:C10"], named)), store: store)
        #expect(!ranged.isError)
        let both = try #require(store.calls.last)
        #expect(both.arguments["direction"] == .string("descending"))
        #expect(both.arguments["firstRow"] == .int(2) && both.arguments["lastRow"] == .int(10))
        #expect(both.arguments["firstColumn"] == .int(1) && both.arguments["lastColumn"] == .int(3))
        for letter: Value in ["C", "c", " c "] {
            let lettered = await call("numbers_sort_table", plus(address, plus(["by": letter], named)), store: store)
            #expect(!lettered.isError, "\(letter)")
            #expect(store.calls.last?.arguments["column"] == .int(3))
        }
        let bad: [[String: Value]] = [
            ["by": 0], ["by": 1001], ["by": 1, "direction": "up"], ["by": 1, "inRows": "nonsense"], ["by": "B2"], ["by": "ZZZZ"],
            ["by": ""], ["by": true],
        ]
        let before = store.calls.count
        for arguments in bad {
            let result = await call("numbers_sort_table", plus(address, plus(arguments, named)), store: store)
            #expect(result.isError, "\(arguments)")
        }
        #expect(store.calls.count == before)
    }

    @Test("Transposing sends the table address and reports the store's refusal")
    func transposing() async throws {
        let store = FakeNumbersStore()
        let result = await call("numbers_transpose_table", address, store: store)
        #expect(!result.isError)
        #expect(try #require(store.calls.first).arguments["table"] == .int(2))
        store.on(.transposeTable) { _ in throw ToolError.numbersFailure("Numbers accepted the change but the sizes did not swap.") }
        let failed = await call("numbers_transpose_table", address, store: store)
        #expect(failed.isError && failed.text.contains("did not swap"))
    }

    @Test("Unmerging needs no confirmation, takes a range, and says only that the event was accepted")
    func unmerging() async throws {
        let store = FakeNumbersStore()
        let result = await call("numbers_unmerge_range", plus(address, ["range": "b2:c3"]), store: store)
        #expect(!result.isError && result.text.contains("\"accepted\":true") && result.text.contains("B2:C3"))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["firstRow"] == .int(2) && sent.arguments["lastColumn"] == .int(3))
        let bad = await call("numbers_unmerge_range", plus(address, ["range": "B2:"]), store: store)
        #expect(bad.isError && store.calls.count == 1)
    }

    @Test("Formatting needs at least one property, checks every choice and forwards colors as given")
    func formatting() async throws {
        let store = FakeNumbersStore()
        let none = await call("numbers_format_range", plus(address, ["range": "A1"]), store: store)
        #expect(none.isError)
        let blue: Value = ["red": 0, "green": 0, "blue": 65535]
        let ok = await call(
            "numbers_format_range",
            plus(address, ["range": "A1:B2", "fontName": "Helvetica", "fontSize": 12, "format": "currency", "alignment": "right",
                           "verticalAlignment": "top", "textColor": blue, "backgroundColor": blue, "textWrap": true]),
            store: store)
        #expect(!ok.isError)
        let properties = try #require(store.calls.first?.arguments["properties"]?.objectValue)
        #expect(Set(properties.keys) == ["fontName", "fontSize", "format", "alignment", "verticalAlignment", "textColor", "backgroundColor", "textWrap"])
        #expect(properties["textColor"] == blue && properties["format"] == .string("currency"))
        let refusals: [[String: Value]] = [
            ["format": "money"], ["alignment": "middle"], ["verticalAlignment": "middle"],
            ["textColor": ["red": 70000, "green": 0, "blue": 0]], ["textColor": ["red": 1, "green": 2]],
            ["textColor": ["red": 1, "green": 2, "blue": 3, "alpha": 4]], ["backgroundColor": "blue"],
            ["textWrap": "yes"], ["fontName": 12],
        ]
        for extra in refusals {
            let result = await call("numbers_format_range", plus(address, plus(["range": "A1"], extra)), store: store)
            #expect(result.isError, "\(extra)")
        }
        #expect(store.calls.count == 1)
        let large = await call("numbers_format_range", plus(address, ["range": "A1", "fontSize": 5000]), store: store)
        #expect(large.text.hasPrefix("fontSize=5000.0 is outside 1.0–1000.0; 1000.0 was used."))
        let failed = FakeNumbersStore()
        failed.on(.formatRange) { _ in throw ToolError.numbersFailure("Numbers accepted the change but still reports fontSize 11.") }
        let kept = await call("numbers_format_range", plus(address, ["range": "A1", "fontSize": 12]), store: failed)
        #expect(kept.isError && kept.text.contains("still reports"))
    }

    @Test("A window is changed by its id: something to change, a whole-number frame, and the notice for an index moved")
    func windows() async throws {
        let store = FakeNumbersStore()
        let nothing = await call("numbers_update_window", ["id": 3], store: store)
        #expect(nothing.isError)
        let bounds: Value = ["x": 10, "y": 20, "width": 800, "height": 600]
        let ok = await call("numbers_update_window", ["id": 3, "bounds": bounds, "zoomed": false, "miniaturized": false, "visible": true], store: store)
        #expect(!ok.isError)
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["windowId"] == .int(3))
        let properties = try #require(sent.arguments["properties"]?.objectValue)
        #expect(properties["bounds"] == bounds && properties["zoomed"] == .bool(false) && properties["visible"] == .bool(true))
        let moved = await call("numbers_update_window", ["id": 3, "index": 5000], store: store)
        #expect(moved.text.hasPrefix("index=5000 is outside 1–1000; 1000 was used."))
        let malformed: [Value] = [
            ["x": 1, "y": 2, "width": 0, "height": 5], ["x": 1, "y": 2, "width": 5], ["x": 1, "y": 2, "width": 5, "height": 5, "z": 1],
            ["x": 1.5, "y": 2, "width": 5, "height": 5], "big",
        ]
        for value in malformed {
            let result = await call("numbers_update_window", ["id": 3, "bounds": value], store: store)
            #expect(result.isError, "\(value)")
        }
        let negative = await call("numbers_update_window", ["id": -1, "index": 1], store: store)
        #expect(negative.isError)
        #expect(store.calls.count == 2)
    }
}
