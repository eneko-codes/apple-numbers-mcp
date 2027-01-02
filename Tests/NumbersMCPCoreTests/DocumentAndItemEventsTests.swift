import Foundation
import Synchronization
import Testing

@testable import NumbersMCPCore

@Suite("The events that open, save, export and close a document, and that make, change and delete an item")
struct DocumentAndItemEventsTests {

    private static let file = "/Users/user/Downloads/Budget.numbers"
    private let shape = "\(Fixtures.sheet).sshp"

    private func documentConnection(file: String? = Self.file) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.answer("get \(Fixtures.document).pnam", .text("Budget"))
        if let file { connection.answer("get \(Fixtures.document).file", .file(file)) }
        return connection
    }

    private func itemConnection(
        shapes: Int, keeping: Bool = true, makesAndDeletes: Bool = true
    ) -> FakeNumbersConnection {
        let connection = documentConnection()
        connection.answer("get \(Fixtures.sheet).pnam", .text("Plan"))
        let count = Mutex(shapes)
        let values = Mutex<[String: EventValue]>([:])
        let document = Fixtures.document
        let sheet = Fixtures.sheet
        connection.react { event in
            var target = ""
            if case .specifier(let specifier)? = event.directObject { target = describe(specifier) }
            switch event.eventID.description {
            case "cnte":
                if target == document { return .integer(1) }
                return target == sheet ? .integer(count.withLock { $0 }) : nil
            case "crel":
                guard makesAndDeletes else { return .missing }
                let made = count.withLock { $0 += 1; return $0 }
                if case .record(let fields)? = event.parameter("prdt") {
                    values.withLock { held in
                        for field in fields { held["\(sheet).sshp[\(made)].\(field.key)"] = field.value }
                    }
                }
                return .missing
            case "delo":
                if makesAndDeletes { count.withLock { $0 -= 1 } }
                return .missing
            case "setd":
                if keeping { values.withLock { $0[target] = event.parameter("data") } }
                return .missing
            case "getd": return values.withLock { $0[target] }
            default: return nil
            }
        }
        return connection
    }

    private func sent(_ identifier: Code, to connection: FakeNumbersConnection) -> [ScriptEvent] {
        connection.events.filter { $0.eventID == identifier }
    }

    private func item(_ index: Int, _ properties: [String: Value] = [:]) -> [String: Value] {
        ["id": "DOC-1", "sheet": 1, "class": "shape", "index": .int(index), "properties": .object(properties), "readProperties": ["width"]]
    }

    @Test("A file is opened by its path, and the document in Numbers' answer is the one returned")
    func open() async throws {
        let connection = documentConnection()
        connection.react { event in
            event.eventID == "odoc" ? .specifier(Specifier.application.element(NumbersTerms.document, 1)) : nil
        }
        connection.answer("get app.docu[1].ID  ", .text("DOC-1"))
        let opened = try await storeOf(connection).perform(.openDocument, ["path": .string(Self.file), "wait": 45])
        #expect(sent("odoc", to: connection).map(\.directObject) == [.file(Self.file)])
        #expect(opened.value.objectValue?["id"] == "DOC-1" && opened.value.objectValue?["name"] == "Budget")
        #expect(opened.objects == [TouchedObject(name: "Budget", identifier: "DOC-1")])
    }

    @Test("An open that names no document is an error, and one that is not answered says how long it waited")
    func openWithoutAnswer() async {
        let silent = documentConnection()
        let nothing = await thrown { _ = try await storeOf(silent).perform(.openDocument, ["path": .string(Self.file), "wait": 45]) }
        #expect((nothing as? ToolError)?.message.contains("did not open the file") == true)
        let blocked = documentConnection()
        blocked.fail("aevtodoc", EventFailure(number: EventFailure.timedOut, message: nil))
        let unanswered = await thrown { _ = try await storeOf(blocked).perform(.openDocument, ["path": .string(Self.file), "wait": 45]) }
        #expect(unanswered as? ToolError == .openUnanswered(seconds: 45))
    }

    @Test("A save in place carries the document alone, and a save to a path adds that path and no format")
    func save() async throws {
        let connection = documentConnection()
        _ = try await storeOf(connection).perform(.saveDocument, ["id": "DOC-1"])
        _ = try await storeOf(connection).perform(.saveDocument, ["id": "DOC-1", "path": "/Users/user/Downloads/New.numbers"])
        let events = connection.sent("save \(Fixtures.document)")
        #expect(events.map(\.parameters) == [[], [RecordField("kfil", .file("/Users/user/Downloads/New.numbers"))]])
    }

    @Test("A document nobody has saved is neither saved in place nor closed with saving, and nothing is sent")
    func neverSaved() async {
        let connection = documentConnection(file: nil)
        let store = storeOf(connection)
        let saved = await thrown { _ = try await store.perform(.saveDocument, ["id": "DOC-1"]) }
        let closed = await thrown { _ = try await store.perform(.closeDocument, ["id": "DOC-1", "saving": true]) }
        #expect((saved as? ToolError)?.message.contains("nowhere to save it") == true)
        #expect((closed as? ToolError)?.message.contains("numbers_save_document") == true)
        #expect(sent("save", to: connection).isEmpty && sent("clos", to: connection).isEmpty)
    }

    @Test("A close says whether to save, and its receipt says the document was closed", arguments: [(true, "yes "), (false, "no  ")])
    func close(saving: Bool, code: String) async throws {
        let connection = documentConnection()
        let closed = try await storeOf(connection).perform(.closeDocument, ["id": "DOC-1", "saving": .bool(saving)])
        #expect(connection.sent("clos \(Fixtures.document)").map(\.parameters) == [[RecordField("savo", .enumerated(Code(code)))]])
        #expect(closed.value.objectValue?["closed"] == true && closed.value.objectValue?["savedBeforeClosing"] == .bool(saving))
    }

    @Test("An export carries its path, its format and only the options given")
    func export() async throws {
        let connection = documentConnection()
        let path = "/Users/user/Downloads/Budget.pdf"
        let request: [String: Value] = ["id": "DOC-1", "path": .string(path), "format": "PDF"]
        let plain = [RecordField("pfil", .file(path)), RecordField("exft", .enumerated("Npdf"))]
        _ = try await storeOf(connection).perform(.exportDocument, request)
        _ = try await storeOf(connection).perform(
            .exportDocument,
            request.merging(["options": ["password": "invented-secret", "passwordHint": "invented", "imageQuality": "Best", "includeComments": true]]) { $1 })
        let options = [
            RecordField("NxPW", .text("invented-secret")), RecordField("NxPH", .text("invented")),
            RecordField("NxPI", .enumerated("KnP2")), RecordField("NxRC", .boolean(true)),
        ]
        #expect(connection.sent("expo \(Fixtures.document)").map(\.parameters) == [plain, plain + [RecordField("expr", .record(options))]])
    }

    @Test("A save, a close or an export that is not answered is sent once, and the error says it may still take effect", arguments: [
        ("save", "numbers_save_document", ["id": "DOC-1", "expected_name": "Budget", "confirm": true, "in": "/Users/user/Downloads/New.numbers"]),
        ("clos", "numbers_close_document", ["id": "DOC-1", "expected_name": "Budget", "confirm": true, "saving": "no"]),
        ("expo", "numbers_export_document", ["id": "DOC-1", "to": "/Users/user/Downloads/New.pdf", "as": "PDF"]),
    ] as [(String, String, [String: Value])])
    func unansweredWrite(event: String, tool: String, arguments: [String: Value]) async {
        let connection = documentConnection()
        connection.fail("\(event) \(Fixtures.document)", EventFailure(number: EventFailure.timedOut, message: nil))
        let tools = NumbersTools(
            store: storeOf(connection), files: FakeFiles(), folders: ChosenFolders(paths: ["/Users/user/Downloads"], canWrite: true))
        let output = await tools.handle(ToolCall(name: tool, arguments: arguments))
        #expect(output.isError && output.text.contains("the change may still take effect"), "\(output.text)")
        #expect(output.objects == [TouchedObject(name: "Budget", identifier: "DOC-1")])
        #expect(sent(Code(event), to: connection).count == 1)
    }

    @Test("An item is made with its frame, its other properties are set after, and one Numbers keeps differently is not to be made again")
    func createItem() async throws {
        let properties: [String: Value] = ["width": 120, "position": ["x": 10, "y": 20], "objectText": "invented"]
        let connection = itemConnection(shapes: 2)
        let made = try await storeOf(connection).perform(.createItem, item(0, properties))
        #expect(
            sent("crel", to: connection).first?.parameter("prdt")
                == .record([RecordField("sipo", .list([.integer(10), .integer(20)])), RecordField("sitw", .integer(120))]))
        #expect(connection.sent("setd \(shape)[3].pDTx").map { $0.parameter("data") } == [.text("invented")])
        #expect(made.value.objectValue?["index"] == 3 && made.value.objectValue?["width"] == 120)
        #expect(made.objects == [TouchedObject(name: "Budget / Plan: shape 3", identifier: "DOC-1 sheet 1 shape 3")])
        let forgetful = itemConnection(shapes: 2, keeping: false)
        let error = await thrown { _ = try await storeOf(forgetful).perform(.createItem, item(0, properties)) }
        let message = (error as? ToolError)?.message ?? ""
        #expect(message.contains("made shape 3 on this sheet, so do not make it again") && message.hasSuffix("for: objectText."), "\(message)")
    }

    @Test("An item is changed in place and read back, and a change Numbers does not keep is an error that names it")
    func updateItem() async throws {
        let connection = itemConnection(shapes: 2)
        let changed = try await storeOf(connection).perform(.updateItem, item(2, ["width": 90]))
        #expect(connection.sent("setd \(shape)[2].sitw").map { $0.parameter("data") } == [.integer(90)])
        #expect(sent("setd", to: connection).count == 1 && changed.value.objectValue?["width"] == 90)
        let forgetful = itemConnection(shapes: 2, keeping: false)
        let error = await thrown { _ = try await storeOf(forgetful).perform(.updateItem, item(2, ["width": 90])) }
        #expect((error as? ToolError)?.message.hasSuffix("for: width.") == true, "\(String(describing: error))")
    }

    @Test("Only the item asked for is deleted, and one that is still there afterwards is an error")
    func deleteItem() async throws {
        let connection = itemConnection(shapes: 2)
        let deleted = try await storeOf(connection).perform(.deleteItem, item(2))
        #expect(connection.sent("delo \(shape)[2]").count == 1 && sent("delo", to: connection).count == 1)
        #expect(deleted.objects == [TouchedObject(name: "Budget / Plan: shape 2", identifier: "DOC-1 sheet 1 shape 2")])
        let stubborn = itemConnection(shapes: 2, makesAndDeletes: false)
        let error = await thrown { _ = try await storeOf(stubborn).perform(.deleteItem, item(2)) }
        #expect((error as? ToolError)?.message.contains("still there") == true)
    }

    @Test("An item that is not there, or one in a document with another name, is neither changed nor deleted")
    func refusedItem() async {
        let connection = itemConnection(shapes: 2)
        let store = storeOf(connection)
        for operation in [StoreOperation.updateItem, .deleteItem] {
            let absent = await thrown { _ = try await store.perform(operation, item(3, ["width": 90])) }
            #expect(absent as? ToolError == .noSuch(thing: "shape", number: 3, existing: 2))
            let renamed = await thrown {
                _ = try await store.perform(operation, item(2, ["width": 90]).merging(["expectedDocumentName": "Other"]) { $1 })
            }
            #expect((renamed as? ToolError)?.message.contains("is named 'Budget', not 'Other'") == true)
        }
        #expect(sent("setd", to: connection).isEmpty && sent("delo", to: connection).isEmpty)
    }
}
