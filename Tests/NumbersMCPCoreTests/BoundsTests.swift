import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("Catalogue and bounds")
struct BoundsTests {

    @Test("Every tool has a unique numbers_ name and a description inside the standard")
    func names() {
        let tools = ToolCatalog.all()
        #expect(Set(tools.map(\.name)).count == tools.count)
        #expect(tools.allSatisfy { $0.name.hasPrefix("numbers_") })
        #expect(ToolStandard.overlongTexts(instructions: NumbersMCPServer.instructions, catalog: tools).isEmpty)
    }

    @Test("Every schema is an object that refuses extras, and a type is one word, or a list of words where a column may be a letter")
    func schemas() throws {
        func types(_ value: Value, _ path: String) {
            guard let fields = value.objectValue else { return }
            if let type = fields["type"] {
                #expect(type.stringValue != nil || type.arrayValue?.allSatisfy { $0.stringValue != nil } == true, "\(path) has an odd type")
                if type.stringValue == nil { #expect(path.hasSuffix(".by"), "\(path) has a union type") }
            }
            for (key, child) in fields { types(child, "\(path).\(key)") }
        }
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
            let properties = schema["properties"]?.objectValue ?? [:]
            let required = (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue)
            #expect(required.allSatisfy { properties[$0] != nil }, "\(tool.name)")
            types(tool.inputSchema, tool.name)
        }
    }

    @Test("Reads are read only and idempotent, and a tool that needs confirm or an expected name is never a read")
    func annotations() {
        for tool in ToolCatalog.all() {
            let schema = toolSchema(tool.name)
            if tool.effect == .read {
                #expect(tool.annotations.readOnlyHint == true && tool.annotations.idempotentHint == true, "\(tool.name)")
                #expect(schema.properties["confirm"] == nil && schema.properties["expected_name"] == nil, "\(tool.name)")
            } else {
                #expect(tool.annotations.readOnlyHint == false, "\(tool.name)")
            }
            #expect(tool.annotations.destructiveHint == true || tool.effect != .delete, "\(tool.name)")
            if schema.required.contains("confirm") { #expect(tool.annotations.destructiveHint == true || tool.annotations.openWorldHint == true, "\(tool.name)") }
            if tool.annotations.destructiveHint == true, !schema.required.contains("confirm") {
                #expect(tool.unconfirmedBecause?.isEmpty == false, "\(tool.name)")
            }
        }
    }

    @Test("The largest page of every listing fits one result")
    func largestPages() async {
        let store = FakeNumbersStore()
        let name = String(repeating: "n", count: 255)
        store.on(.listDocuments) { _ in
            .object([
                "documents": .array(
                    (0..<300).map {
                        document(
                            id: String(repeating: "i", count: 40) + "\($0)", name: name + "\($0)",
                            modified: true, file: "/Users/user/" + name)
                    })
            ])
        }
        let result = await call("numbers_list_documents", ["limit": 100], store: store)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(result.text.contains("for the next page"))
    }

    @Test("A read page whose text is too long shows fewer rows and says where to resume")
    func longCells() async {
        let store = FakeNumbersStore()
        let long = String(repeating: "x", count: 5_000)
        store.on(.readRange) { _ in
            .object([
                "rowCount": 100, "columnCount": 1, "rowsRead": 50,
                "values": .array(Array(repeating: .array([.string(long)]), count: 50)),
            ])
        }
        let result = await call(
            "numbers_read_range", ["id": "D1", "sheet": 1, "table": 1, "range": "A1:A100"], store: store)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(result.text.contains("Pass offset="))
    }

    @Test("The sizes the descriptions state are the ones the code enforces")
    func descriptionsQuoteTheCode() throws {
        let read = try #require(ToolCatalog.all().first { $0.name == "numbers_read_range" }?.description)
        let write = try #require(ToolCatalog.all().first { $0.name == "numbers_write_range" }?.description)
        #expect(read.contains("\(Configuration.maximumCellsPerRead) cells") && read.contains("\(Configuration.cellBudgetSeconds) seconds"))
        #expect(write.contains("\(Configuration.maximumCellsPerWrite) cells") && write.contains("\(Configuration.cellBudgetSeconds) seconds"))
        #expect(Configuration.callTimeout < ToolStandard.timeLimit)
    }
}
