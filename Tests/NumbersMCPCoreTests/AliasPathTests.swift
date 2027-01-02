import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("A Finder alias given as a path")
struct AliasPathTests {
    private let home: String

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)").path
        for folder in ["Second", "Chosen", "Elsewhere"] {
            try FileManager.default.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true)
        }
    }

    private var folders: ChosenFolders {
        ChosenFolders(paths: ["Chosen", "Second"].map { ChosenFolders.resolved("\(home)/\($0)") }, canWrite: true)
    }

    private func alias(_ name: String, of original: String) throws {
        let data = try URL(fileURLWithPath: "\(home)/\(original)").bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: "\(home)/\(name)"))
    }

    private func open(_ path: String, on store: FakeNumbersStore) async -> ToolOutput {
        let tools = NumbersTools(store: store, folders: folders)
        return await tools.handle(ToolCall(name: "numbers_open_document", arguments: ["file": .string(path)]))
    }

    @Test("Numbers is handed the original, and the result says so")
    func followsToTheOriginal() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try Data("invented".utf8).write(to: URL(fileURLWithPath: "\(home)/Second/Budget.numbers"))
        try alias("Chosen/Budget alias", of: "Second/Budget.numbers")
        let store = FakeNumbersStore()
        let output = await open("\(home)/Chosen/Budget alias", on: store)
        #expect(output.text.contains("is a Finder alias of"), "\(output.text)")
        let handed = store.calls.compactMap { $0.arguments["path"]?.stringValue }
        #expect(handed.count == 1 && handed.allSatisfy { $0.hasSuffix("/Second/Budget.numbers") }, "\(handed)")
    }

    @Test("An original outside the folders Numbers may open from is refused without its path")
    func refusesAnOriginalOutside() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try Data("invented".utf8).write(to: URL(fileURLWithPath: "\(home)/Elsewhere/Hidden.numbers"))
        try alias("Chosen/Budget alias", of: "Elsewhere/Hidden.numbers")
        let store = FakeNumbersStore()
        let output = await open("\(home)/Chosen/Budget alias", on: store)
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Elsewhere") && !output.text.contains("Hidden"))
        #expect(store.calls.isEmpty)
    }

    @Test("A new file in a folder alias that leads out of the chosen folders is refused without the original's path")
    func refusesANewFileOutside() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: "\(home)/Elsewhere/Reports", withIntermediateDirectories: true)
        try alias("Chosen/Reports alias", of: "Elsewhere/Reports")
        let store = FakeNumbersStore()
        let tools = NumbersTools(store: store, folders: folders)
        let output = await tools.handle(
            ToolCall(
                name: "numbers_export_document",
                arguments: ["id": "D1", "to": .string("\(home)/Chosen/Reports alias/out.pdf"), "as": "PDF"]))
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Elsewhere"))
        #expect(store.calls.isEmpty)
    }
}
