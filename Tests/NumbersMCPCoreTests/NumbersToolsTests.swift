import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("Tools")
struct NumbersToolsTests {

    private let address: [String: Value] = ["id": "D1", "sheet": 1, "table": 2]
    private let named: [String: Value] = ["expected_name": "Budget", "confirm": true]

    private func withAddress(_ extra: [String: Value]) -> [String: Value] {
        address.merging(extra) { _, new in new }
    }

    private func withNamedAddress(_ extra: [String: Value]) -> [String: Value] {
        withAddress(extra).merging(named) { _, new in new }
    }

    @Test("An unknown tool and an unlisted argument are refused before anything else")
    func refusals() async {
        let unknown = await call("numbers_nothing")
        #expect(unknown.isError)
        let stray = await call("numbers_list_documents", ["colour": "red"])
        #expect(stray.isError)
        #expect(stray.text.contains("It takes: limit, offset."))
    }

    @Test("A Numbers that is not running blocks every tool but the status")
    func availability() async {
        let store = FakeNumbersStore()
        store.availabilityValue = .notRunning
        let blocked = await call("numbers_list_documents", store: store)
        #expect(blocked.isError)
        #expect(blocked.text.contains("not running"))
        let status = await call("numbers_status", store: store)
        #expect(!status.isError)
        #expect(status.text.contains("\"availability\":\"notRunning\"") && status.text.contains("workspace_open_application"))
        #expect(status.objects.isEmpty)
        #expect(store.calls.isEmpty)
    }

    @Test("Documents are listed in name order, then id, one page at a time with a notice")
    func listing() async {
        let store = FakeNumbersStore()
        store.on(.listDocuments) { _ in
            .object(["documents": .array([document(id: "B", name: "beta"), document(id: "A", name: "Alpha"), document(id: "C", name: "beta")])])
        }
        let result = await call("numbers_list_documents", ["limit": 2], store: store)
        #expect(result.text.hasPrefix("Showing 1–2 of 3 documents. Pass offset=2 for the next page.\n\n"))
        #expect(result.text.contains("Alpha"))
        #expect(!result.text.contains("\"id\":\"C\""))
    }

    @Test("A limit outside its range is moved and the first lines say so")
    func clamped() async {
        let store = FakeNumbersStore()
        store.on(.listDocuments) { _ in .object(["documents": .array([])]) }
        let result = await call("numbers_list_documents", ["limit": 1000], store: store)
        #expect(result.text.hasPrefix("limit=1000 is outside 1–100; 100 was used."))
    }

    @Test("A range read asks the store for one page of rows and keeps the page position")
    func readRangePaging() async throws {
        let store = FakeNumbersStore()
        store.on(.readRange) { arguments in
            let first = arguments["firstRow"]?.intValue ?? 0
            let last = arguments["lastRow"]?.intValue ?? 0
            let rows = (first...last).map { Value.array([.int($0), .string("x")]) }
            return .object(["rowCount": 400, "columnCount": 5, "rowsRead": .int(rows.count), "values": .array(rows)])
        }
        let result = await call("numbers_read_range", withAddress(["range": "b3:c300", "limit": 10, "offset": 20]), store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix("Showing 21–30 of 298 rows. Pass offset=30 for the next page.\n\n"))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["firstRow"] == .int(23))
        #expect(sent.arguments["lastRow"] == .int(32))
        #expect(sent.arguments["firstColumn"] == .int(2))
        #expect(sent.arguments["lastColumn"] == .int(3))
        #expect(sent.arguments["budget"] == .int(Configuration.cellBudgetSeconds))
    }

    @Test("A page never asks for more cells than one call reads")
    func readRangeCellCap() async throws {
        let store = FakeNumbersStore()
        store.on(.readRange) { _ in .object(["rowsRead": 0]) }
        _ = await call("numbers_read_range", withAddress(["range": "A1:CV500", "limit": 200]), store: store)
        let sent = try #require(store.calls.first)
        let rows = (sent.arguments["lastRow"]?.intValue ?? 0) - (sent.arguments["firstRow"]?.intValue ?? 0) + 1
        #expect(rows * 100 <= Configuration.maximumCellsPerRead)
    }

    @Test("A range of too many columns is refused before Numbers is asked")
    func tooWide() async {
        let store = FakeNumbersStore()
        let result = await call("numbers_read_range", withAddress(["range": "A1:DA2"]), store: store)
        #expect(result.isError)
        #expect(store.calls.isEmpty)
    }

    @Test("A range that is not an address is refused")
    func badRange() async {
        for text in ["", "A", "1A", "A0", "A1:", "A1:B2:C3", "ZZZZ1", "A1000001", "AAAA1"] {
            let result = await call("numbers_read_range", withAddress(["range": .string(text)]))
            #expect(result.isError, "\(text)")
        }
    }

    @Test("A write must match its range, stay within the cell cap and use valid dates")
    func writeValidation() async {
        let store = FakeNumbersStore()
        let mismatch = await call("numbers_write_range", withNamedAddress(["range": "A1:B2", "values": [[1, 2, 3]]]), store: store)
        #expect(mismatch.isError)
        let ragged = await call("numbers_write_range", withNamedAddress(["range": "A1", "values": [[1, 2], [3]]]), store: store)
        #expect(ragged.isError)
        let bigRow = Value.array((0..<Configuration.maximumColumnsPerCall).map { .int($0) })
        let tooMany = Value.array(Array(repeating: bigRow, count: Configuration.maximumCellsPerWrite / Configuration.maximumColumnsPerCall + 1))
        let big = await call("numbers_write_range", withNamedAddress(["range": "A1", "values": tooMany]), store: store)
        #expect(big.isError)
        let badDate = await call("numbers_write_range", withNamedAddress(["range": "A1", "values": [[["date": "yesterday"]]]]), store: store)
        #expect(badDate.isError)
        let nested = await call("numbers_write_range", withNamedAddress(["range": "A1", "values": [[[1]]]]), store: store)
        #expect(nested.isError)
        #expect(store.calls.isEmpty)
    }

    @Test("A write sends the origin and the grid, and reports a partial write")
    func writeSends() async throws {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in
            .object(["cellsWritten": 1, "cellsSkipped": 1, "complete": false, "differenceCount": 0, "differences": .array([])])
        }
        let result = await call(
            "numbers_write_range",
            withNamedAddress(["range": "C4", "values": [[1, nil], ["=SUM(A1:A3)", ["date": "2026-08-12T09:00:00+02:00"]]]]), store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix("Partial: the time limit was reached after 1 cells written."))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["firstRow"] == .int(4))
        #expect(sent.arguments["firstColumn"] == .int(3))
    }

    @Test("Everything that deletes, discards or overwrites is refused without confirm=true, and says what it acknowledges")
    func confirmations() async {
        let store = FakeNumbersStore()
        let cases: [(String, [String: Value])] = [
            ("numbers_delete_sheet", ["id": "D1", "sheet": 1, "expected_name": "Sheet 1"]),
            ("numbers_delete_table", withAddress(["expected_name": "Costs"])),
            ("numbers_delete_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "expected_name": "Budget"]),
            ("numbers_clear_range", withAddress(["range": "A1", "expected_name": "Budget"])),
            ("numbers_merge_range", withAddress(["range": "A1:B2", "expected_name": "Budget"])),
            ("numbers_delete_rows", withAddress(["firstRow": 2, "expected_name": "Budget"])),
            ("numbers_delete_columns", withAddress(["firstColumn": 2, "expected_name": "Budget"])),
            ("numbers_print_document", ["id": "D1", "expected_name": "Budget"]),
            ("numbers_write_range", withAddress(["range": "A1", "values": [[1]], "expected_name": "Budget"])),
            ("numbers_sort_table", withAddress(["by": 1, "expected_name": "Budget"])),
            ("numbers_set_password", ["id": "D1", "password": "invented-secret", "expected_name": "Budget"]),
            ("numbers_remove_password", ["id": "D1", "password": "invented-secret", "expected_name": "Budget"]),
            ("numbers_save_document", ["id": "D1", "expected_name": "Budget"]),
            ("numbers_close_document", ["id": "D1", "saving": "no", "expected_name": "Budget"]),
            ("numbers_update_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "opacity": 5, "expected_name": "Budget"]),
        ]
        for (name, arguments) in cases {
            let result = await call(name, arguments, store: store)
            #expect(result.isError && result.failure == "ToolError.confirmationRequired", "\(name): \(result.text)")
            #expect(result.text.hasPrefix("\(name) requires confirm=true, which acknowledges that ") && result.text.hasSuffix("Nothing was changed."), "\(name): \(result.text)")
            #expect(!result.text.contains("its effect, as described"), "\(name)")
        }
        #expect(store.calls.isEmpty)
    }

    @Test("Updating a table never lowers its size, so it needs no confirmation and takes none")
    func updateTableTakesNoConfirmation() async {
        let store = FakeNumbersStore()
        store.on(.updateTable) { _ in .object(["rowCount": 12]) }
        let grown = await call("numbers_update_table", withAddress(["rowCount": 12]), store: store)
        #expect(!grown.isError)
        let named = await call("numbers_update_table", withAddress(["rowCount": 12, "expected_name": "Budget", "confirm": true]), store: store)
        #expect(named.isError && named.text.contains("is not an argument of numbers_update_table"))
    }

    @Test("A new document's result says that Numbers renames it and saves it to iCloud Drive by itself")
    func newDocumentNotice() async {
        let store = FakeNumbersStore()
        store.on(.createDocument) { _ in .object(["id": "D1", "name": "Untitled"]) }
        let result = await call("numbers_create_document", [:], store: store)
        #expect(!result.isError)
        #expect(result.text.contains("rename it within seconds") && result.text.contains("iCloud Drive"), "\(result.text)")
    }

    @Test("A table property outside Numbers' own limits is moved and the first lines say so")
    func tableLimits() async throws {
        let store = FakeNumbersStore()
        store.on(.createTable) { _ in .object(["index": 1]) }
        let result = await call("numbers_create_table", ["id": "D1", "sheet": 1, "headerRowCount": 6], store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix("headerRowCount=6 is outside 0–5; 5 was used."))
        let sent = try #require(store.calls.first)
        #expect(sent.arguments["properties"]?.objectValue?["headerRowCount"] == .int(5))
    }

    @Test("Sheet and table listings are paged by the store and announced")
    func bridgePaging() async throws {
        let store = FakeNumbersStore()
        store.on(.listSheets) { arguments in
            let offset = arguments["offset"]?.intValue ?? 0
            let rows = (offset..<max(offset, min(offset + (arguments["limit"]?.intValue ?? 0), 45))).map {
                Value.object(["index": .int($0 + 1), "name": .string("S\($0)")])
            }
            return .object(["total": 45, "sheets": .array(rows)])
        }
        let first = await call("numbers_list_sheets", ["id": "D1"], store: store)
        #expect(first.text.hasPrefix("Showing 1–20 of 45 sheets. Pass offset=20 for the next page.\n\n"))
        let last = await call("numbers_list_sheets", ["id": "D1", "offset": 40], store: store)
        #expect(last.text.hasPrefix("Showing 41–45 of 45 sheets. That is all.\n\n"))
        let past = await call("numbers_list_sheets", ["id": "D1", "offset": 90], store: store)
        #expect(past.text.hasPrefix("Showing 0 of 45 sheets: offset=90 is past the end."))
    }

    @Test("A range read reports its last page, an offset past the end and an expired time budget truthfully")
    func readRangeEdges() async {
        let store = FakeNumbersStore()
        store.on(.readRange) { arguments in
            let first = arguments["firstRow"]?.intValue ?? 0
            let last = arguments["lastRow"]?.intValue ?? 0
            let rows = (first..<max(first, last + 1)).map { _ in Value.array([.int(1)]) }
            return .object(["rowCount": 10, "columnCount": 1, "rowsRead": .int(rows.count), "values": .array(rows)])
        }
        let end = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:A10", "offset": 8], store: store)
        #expect(end.text.hasPrefix("Showing 9–10 of 10 rows. That is all.\n\n"))
        let past = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:A10", "offset": 10], store: store)
        #expect(past.text.contains("past the end"))
        let upper = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:A10", "limit": 201], store: store)
        #expect(upper.text.hasPrefix("limit=201 is outside 1–200; 200 was used."))
        store.on(.readRange) { _ in .object(["rowCount": 10, "columnCount": 1, "rowsRead": 0] ) }
        let expired = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:A10"], store: store)
        #expect(expired.text.hasPrefix("Partial: the time limit was reached after 0 rows."))
        #expect(!expired.text.contains("past the end"))
    }

    @Test("Exactly the cell and column caps are accepted and one more is refused")
    func caps() async {
        let store = FakeNumbersStore()
        store.on(.writeRange) { _ in .object(["cellsWritten": 500, "complete": true, "differenceCount": 0, "differences": .array([])]) }
        let columns = Configuration.maximumColumnsPerCall
        func grid(rows: Int, columns: Int) -> Value { .array(Array(repeating: .array(Array(repeating: .int(1), count: columns)), count: rows)) }
        let exact = await call("numbers_write_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1", "values": grid(rows: 5, columns: columns)].merging(named) { $1 }, store: store)
        #expect(!exact.isError)
        let over = await call("numbers_write_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1", "values": grid(rows: 1, columns: 501)].merging(named) { $1 }, store: store)
        #expect(over.isError)
        let wide = await call("numbers_write_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1", "values": grid(rows: 1, columns: columns + 1)].merging(named) { $1 }, store: store)
        #expect(wide.isError)
        store.on(.readRange) { _ in .object(["rowsRead": 0]) }
        let readExact = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:CV3"], store: store)
        #expect(!readExact.isError)
        let readWide = await call("numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:CW3"], store: store)
        #expect(readWide.isError)
    }

    @Test("A span of lines is capped and a count of rows to add is moved into its range")
    func lineCaps() async {
        let store = FakeNumbersStore()
        let over = await call("numbers_update_row", ["id": "D1", "sheet": 1, "table": 1, "firstRow": 1, "lastRow": 102, "height": 20], store: store)
        #expect(over.isError)
        let exact = await call("numbers_update_row", ["id": "D1", "sheet": 1, "table": 1, "firstRow": 1, "lastRow": 100, "height": 20], store: store)
        #expect(!exact.isError)
        let added = await call("numbers_create_row", ["id": "D1", "sheet": 1, "table": 1, "row": 1, "side": "below", "count": 80], store: store)
        #expect(added.text.hasPrefix("count=80 is outside 1–50; 50 was used."))
    }

    @Test("An item's text is returned a window at a time")
    func itemText() async {
        let store = FakeNumbersStore()
        store.on(.getItem) { _ in .object(["class": "shape", "objectText": .string(String(repeating: "a", count: 50))]) }
        let result = await call("numbers_get_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "max_characters": 20], store: store)
        #expect(result.text.hasPrefix("objectText: characters 1–20 of 50. Pass character_offset=20 for the rest."))
    }

    @Test("A save to an existing file, to a wrong extension or to a folder that does not exist is refused before Numbers is asked to save")
    func saving() async {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Budget.numbers") }
        let files = FakeFiles()
        files.script("/Users/user/Downloads/Other.numbers", [file()])
        func save(_ path: String) async -> ToolResult {
            await call("numbers_save_document", ["id": "D1", "expected_name": "Budget", "confirm": true, "in": .string(path)], store: store, files: files)
        }
        let exists = await save("/Users/user/Downloads/Other.numbers")
        #expect(exists.isError && exists.text.contains("never overwrites"))
        let extensionMismatch = await save("/Users/user/Downloads/new.pdf")
        #expect(extensionMismatch.isError && extensionMismatch.text.contains(".numbers"))
        let noFolder = await save("/Users/user/Downloads/Missing/new.numbers")
        #expect(noFolder.isError && noFolder.text.contains("does not exist"))
        let elsewhere = await save("/Users/user/Documents/new.numbers")
        #expect(elsewhere.failure == "ToolError.outsideChosenFolders" && elsewhere.text.contains("nothing was sent to Numbers"))
        #expect(store.calls.allSatisfy { $0.operation == .getDocument })
    }

    @Test("A text window that had to be shortened to fit says where the rest starts, not where the asked window ended")
    func itemWindowShortened() async throws {
        let store = FakeNumbersStore()
        store.on(.getItem) { _ in
            .object(["class": "shape", "index": 1, "objectText": .string(String(repeating: "\n", count: 20_000))])
        }
        let result = await call(
            "numbers_get_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "max_characters": 20_000], store: store)
        #expect(!result.isError)
        let brace = try #require(result.text.firstIndex(of: "{"))
        let body = try #require(try JSONSerialization.jsonObject(with: Data(result.text[brace...].utf8)) as? [String: Any])
        let shown = try #require(body["objectText"] as? String).count
        #expect(shown < 20_000)
        let match = try #require(result.text.firstMatch(of: /character_offset=(\d+)/))
        #expect(Int(match.1) == shown)
    }

    @Test("A save that wrote nothing is reported, one that wrote is not")
    func savingChecksTheFile() async {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Budget.numbers") }
        store.on(.saveDocument) { _ in document(modified: true, file: "/Users/user/Budget.numbers") }
        let arguments: [String: Value] = ["id": "D1", "expected_name": "Budget", "confirm": true]
        let unchanged = FakeFiles()
        unchanged.script("/Users/user/Budget.numbers", [file(10)])
        let lost = await call("numbers_save_document", arguments, store: store, files: unchanged)
        #expect(lost.isError && lost.text.contains("was not written"))
        let changed = FakeFiles()
        changed.script("/Users/user/Budget.numbers", [file(10), file(10), file(20)])
        let saved = await call("numbers_save_document", arguments, store: store, files: changed)
        #expect(!saved.isError, "\(saved.text)")
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Budget.numbers") }
        let clean = await call("numbers_save_document", arguments, store: store, files: unchanged)
        #expect(!clean.isError)
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Sales.numbers") }
        let renamed = FakeFiles()
        renamed.script("/Users/user/Budget.numbers", [file(10)])
        renamed.script("/Users/user/Sales.numbers", [file(30)])
        let moved = await call("numbers_save_document", arguments, store: store, files: renamed)
        #expect(!moved.isError)
        let vanished = await call("numbers_save_document", arguments, store: store, files: FakeFiles())
        #expect(vanished.isError && vanished.text.contains("was not written"))
    }

    @Test("A save to a new path writes a copy there and says where, while the document stays in its own file")
    func saveElsewhere() async throws {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Old.numbers") }
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Old.numbers") }
        let files = FakeFiles()
        files.script("/Users/user/Downloads/New.numbers", [nil, file()])
        let result = await call(
            "numbers_save_document", ["id": "D1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Downloads/New.numbers"],
            store: store, files: files)
        #expect(!result.isError && result.text.contains("\"savedTo\":\"/Users/user/Downloads/New.numbers\"") && result.text.contains("\"file\":\"/Users/user/Old.numbers\""), "\(result.text)")
        let sent = try #require(store.calls.last)
        #expect(sent.operation == .saveDocument && sent.arguments["path"] == .string("/Users/user/Downloads/New.numbers"))
        #expect(sent.arguments["expectedDocumentName"] == .string("Budget"))
    }

    @Test("A draft or a document with no file is never saved in place or closed with saving, because Numbers would show its panel")
    func drafts() async {
        let files = FakeFiles()
        files.script("/Users/user/Draft.numbers", [file()])
        files.markDraft("/Users/user/Draft.numbers")
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Draft.numbers") }
        for (tool, arguments) in [
            ("numbers_save_document", ["id": "D1", "expected_name": "Budget", "confirm": true] as [String: Value]),
            ("numbers_close_document", ["id": "D1", "expected_name": "Budget", "saving": "yes", "confirm": true]),
        ] {
            let result = await call(tool, arguments, store: store, files: files)
            #expect(result.isError && result.text.contains("save panel"), "\(tool): \(result.text)")
        }
        store.on(.getDocument) { _ in document(modified: true) }
        let closed = await call("numbers_close_document", ["id": "D1", "expected_name": "Budget", "saving": "yes", "confirm": true], store: store, files: files)
        #expect(closed.isError && closed.text.contains("save panel"))
        #expect(store.calls.allSatisfy { $0.operation == .getDocument })
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Draft.numbers") }
        files.script("/Users/user/Downloads/New.numbers", [nil, file()])
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Downloads/New.numbers") }
        let moved = await call(
            "numbers_save_document", ["id": "D1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Downloads/New.numbers"],
            store: store, files: files)
        #expect(!moved.isError)
    }

    @Test("A file whose attributes cannot be read is saved in place, and the result says the draft mark was not verified")
    func unverifiedDraftMark() async {
        let files = FakeFiles()
        files.script("/Users/user/Budget.numbers", [file(10), file(10), file(20)])
        files.markUnreadable("/Users/user/Budget.numbers")
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Budget.numbers") }
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Budget.numbers") }
        let result = await call("numbers_save_document", ["id": "D1", "expected_name": "Budget", "confirm": true], store: store, files: files)
        #expect(!result.isError, "\(result.text)")
        #expect(result.text.hasPrefix("Not verified: whether macOS marks '/Users/user/Budget.numbers' as an unsaved draft"), "\(result.text)")
    }

    @Test("A copy written at a new path is cleared of the draft mark, and a mark that stays is said")
    func copyLosesDraftMark() async {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true, file: "/Users/user/Old.numbers") }
        store.on(.saveDocument) { _ in document(modified: false, file: "/Users/user/Old.numbers") }
        let files = FakeFiles()
        files.script("/Users/user/Downloads/New.numbers", [nil, file()])
        files.markDraft("/Users/user/Downloads/New.numbers")
        let arguments: [String: Value] = ["id": "D1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Downloads/New.numbers"]
        let result = await call("numbers_save_document", arguments, store: store, files: files)
        #expect(!result.isError)
        #expect(files.clearedMarks == ["/Users/user/Downloads/New.numbers"])
        let stuck = FakeFiles()
        stuck.script("/Users/user/Downloads/New.numbers", [nil, file()])
        stuck.markDraft("/Users/user/Downloads/New.numbers")
        stuck.markStuck("/Users/user/Downloads/New.numbers")
        let remains = await call("numbers_save_document", arguments, store: store, files: stuck)
        #expect(!remains.isError && remains.text.hasPrefix("'/Users/user/Downloads/New.numbers' carries macOS's unsaved-draft mark"), "\(remains.text)")
    }

    @Test("The draft mark is removed from the file and nothing else on it")
    func clearingTheMark() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("invented-\(UUID().uuidString).numbers").path
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        defer {
            chmod(path, 0o644)
            try? FileManager.default.removeItem(atPath: path)
        }
        #expect(setxattr(path, "com.apple.document.draft#PS", "1", 1, 0, 0) == 0)
        #expect(setxattr(path, "com.example.keep", "1", 1, 0, 0) == 0)
        #expect(LocalFileInspector().clearDraftMark(atPath: path))
        #expect(LocalFileInspector().hasDraftMark(atPath: path) == false)
        #expect(getxattr(path, "com.example.keep", nil, 0, 0, 0) == 1)
        #expect(setxattr(path, "com.apple.document.draft#PS", "1", 1, 0, 0) == 0)
        #expect(chmod(path, 0o444) == 0)
        #expect(!LocalFileInspector().clearDraftMark(atPath: path))
    }

    @Test("A draft is told by the mark macOS puts on its file, and a file that cannot be read is not guessed about")
    func draftMark() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("invented-\(UUID().uuidString).numbers").path
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(LocalFileInspector().hasDraftMark(atPath: path) == false)
        #expect(setxattr(path, "com.apple.document.draft#PS", "1", 1, 0, 0) == 0)
        #expect(LocalFileInspector().hasDraftMark(atPath: path) == true)
        #expect(LocalFileInspector().hasDraftMark(atPath: path + "-absent") == nil)
    }

    @Test("An export needs the format's extension and a path in a chosen folder that does not exist, and the file must land")
    func exporting() async {
        let store = FakeNumbersStore()
        let wrongExtension = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/a.pdf", "as": "CSV"], store: store)
        #expect(wrongExtension.isError)
        let files = FakeFiles()
        files.script("/Users/user/Downloads/taken.pdf", [file()])
        let taken = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/taken.pdf", "as": "PDF"], store: store, files: files)
        #expect(taken.isError && taken.text.contains("never overwrites"))
        let nothing = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/new.pdf", "as": "PDF"], store: store, files: FakeFiles())
        #expect(nothing.isError && nothing.text.contains("was not written"))
        let landing = FakeFiles()
        landing.script("/Users/user/Downloads/new.pdf", [nil, file()])
        let done = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Downloads/new.pdf", "as": "PDF"], store: store, files: landing)
        #expect(!done.isError && done.text.contains("\"exported\":\"/Users/user/Downloads/new.pdf\"") && done.text.contains("\"protectedByPassword\":false"))
        let elsewhere = await call("numbers_export_document", ["id": "D1", "to": "/Users/user/Documents/new.pdf", "as": "PDF"], store: store, files: landing)
        #expect(elsewhere.failure == "ToolError.outsideChosenFolders" && elsewhere.text.contains("numbers_choose_folder"))
    }

    @Test("Closing a document needs its name, confirm and saving, and saving=no is passed on")
    func closing() async {
        let store = FakeNumbersStore()
        store.on(.getDocument) { _ in document(modified: true) }
        let missing = await call("numbers_close_document", ["id": "D1", "expected_name": "Budget", "confirm": true], store: store)
        #expect(missing.isError && missing.text.contains("saving"))
        let unconfirmed = await call("numbers_close_document", ["id": "D1", "expected_name": "Budget", "saving": "no"], store: store)
        #expect(unconfirmed.isError && unconfirmed.text.contains("confirm=true"))
        let nameless = await call("numbers_close_document", ["id": "D1", "saving": "no", "confirm": true], store: store)
        #expect(nameless.isError && nameless.text.contains("expected_name"))
        let confirmed = await call("numbers_close_document", ["id": "D1", "expected_name": "Budget", "saving": "no", "confirm": true], store: store)
        #expect(!confirmed.isError)
        #expect(store.calls.last?.arguments["saving"] == .bool(false))
    }

    @Test("An item takes only the properties of its class")
    func itemProperties() async {
        let store = FakeNumbersStore()
        let refused = await call("numbers_update_item", ["id": "D1", "sheet": 1, "class": "line", "index": 1, "objectText": "hello"].merging(named) { $1 }, store: store)
        #expect(refused.isError && refused.text.contains("startPoint"))
        let fill = await call("numbers_update_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "backgroundFillType": "no fill"].merging(named) { $1 }, store: store)
        #expect(fill.isError)
        let nothing = await call("numbers_update_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1].merging(named) { $1 }, store: store)
        #expect(nothing.isError)
        let movie = await call("numbers_create_item", ["id": "D1", "sheet": 1, "class": "movie"], store: store)
        #expect(movie.isError)
        #expect(store.calls.isEmpty)
    }

    @Test("An item quantity outside its range is moved and the first lines say so")
    func itemQuantity() async {
        let store = FakeNumbersStore()
        let result = await call("numbers_update_item", ["id": "D1", "sheet": 1, "class": "shape", "index": 1, "opacity": 101].merging(named) { $1 }, store: store)
        #expect(result.text.hasPrefix("opacity=101 is outside 0–100; 100 was used."))
        #expect(store.calls.first?.arguments["properties"]?.objectValue?["opacity"] == .int(100))
    }

    @Test("A call that does not finish is abandoned with an error that says whether a write may still happen")
    func deadline() async {
        let gate = Gate()
        let store = HeldStore(gate: gate)
        let tools = NumbersTools(store: store, files: FakeFiles(), folders: ChosenFolders(paths: ["/Users/user/Downloads"], canWrite: true), timeout: .milliseconds(20))
        let write = await tools.handle(ToolCall(name: "numbers_create_sheet", arguments: ["id": "D1"]))
        let read = await tools.handle(ToolCall(name: "numbers_list_documents"))
        await gate.release()
        #expect(write.isError && write.failure == "ToolError.timedOut" && write.text.contains("the change may still take effect"))
        #expect(read.isError && read.failure == "ToolError.timedOut" && read.text.contains("A read changes nothing"))
        #expect(write.objects.isEmpty && write.count == 0)
    }
}

actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

struct HeldStore: NumbersStore {
    let gate: Gate

    func availability() -> NumbersAvailability { .ready }

    func perform(_ operation: StoreOperation, _ arguments: [String: Value]) async throws -> StoreResult {
        await gate.wait()
        return StoreResult(.object([:]), objects: [])
    }
}

@Suite("Range addresses")
struct RangeAddressTests {

    @Test("Cells and ranges parse, whatever their case and order")
    func parsing() {
        #expect(RangeAddress.parse("B2") == RangeAddress(firstRow: 2, firstColumn: 2, lastRow: 2, lastColumn: 2))
        #expect(RangeAddress.parse("c9:a1") == RangeAddress(firstRow: 1, firstColumn: 1, lastRow: 9, lastColumn: 3))
        #expect(RangeAddress.parse("AA10")?.firstColumn == 27)
        #expect(RangeAddress.parse("ALL1")?.firstColumn == 1000)
        #expect(RangeAddress.parse("ALM1") == nil)
    }

    @Test("Names round trip")
    func names() {
        #expect(RangeAddress.columnLetters(1) == "A")
        #expect(RangeAddress.columnLetters(26) == "Z")
        #expect(RangeAddress.columnLetters(27) == "AA")
        #expect(RangeAddress.columnLetters(702) == "ZZ")
        #expect(RangeAddress.columnLetters(703) == "AAA")
        for column in 1...1000 {
            #expect(RangeAddress.parse("\(RangeAddress.columnLetters(column))1")?.firstColumn == column)
        }
        #expect(RangeAddress.parse("A1:C9")?.name == "A1:C9")
        #expect(RangeAddress.parse("B2:B2")?.name == "B2")
    }
}
