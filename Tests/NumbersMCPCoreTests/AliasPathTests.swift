import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("A Finder alias given as a path")
struct AliasPathTests {
    private let home: String

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)").path
        for folder in ["Documents", "Downloads", "Elsewhere"] {
            try FileManager.default.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true)
        }
    }

    private func alias(_ name: String, of original: String) throws {
        let data = try URL(fileURLWithPath: "\(home)/\(original)").bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: "\(home)/\(name)"))
    }

    private func open(_ path: String, on store: FakeNumbersStore) async -> ToolOutput {
        let tools = NumbersTools(store: store, access: AccessFolders(home: home))
        return await tools.handle(ToolCall(name: "numbers_open_document", arguments: ["file": .string(path)]))
    }

    @Test("Numbers is handed the original, and the result says so")
    func followsToTheOriginal() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try Data("invented".utf8).write(to: URL(fileURLWithPath: "\(home)/Documents/Budget.numbers"))
        try alias("Downloads/Budget alias", of: "Documents/Budget.numbers")
        let store = FakeNumbersStore()
        let output = await open("\(home)/Downloads/Budget alias", on: store)
        #expect(output.text.contains("is a Finder alias of"), "\(output.text)")
        let handed = store.calls.compactMap { $0.arguments["path"]?.stringValue }
        #expect(handed.count == 1 && handed.allSatisfy { $0.hasSuffix("/Documents/Budget.numbers") }, "\(handed)")
    }

    @Test("An original outside the folders Numbers may open from is refused without its path")
    func refusesAnOriginalOutside() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try Data("invented".utf8).write(to: URL(fileURLWithPath: "\(home)/Elsewhere/Hidden.numbers"))
        try alias("Downloads/Budget alias", of: "Elsewhere/Hidden.numbers")
        let store = FakeNumbersStore()
        let output = await open("\(home)/Downloads/Budget alias", on: store)
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Elsewhere") && !output.text.contains("Hidden"))
        #expect(store.calls.isEmpty)
    }

    @Test("A new file in a folder alias that leads out of Downloads is refused as any other one there")
    func refusesANewFileOutsideDownloads() async throws {
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: "\(home)/Documents/Reports", withIntermediateDirectories: true)
        try alias("Downloads/Reports alias", of: "Documents/Reports")
        let store = FakeNumbersStore()
        let tools = NumbersTools(store: store, access: AccessFolders(home: home))
        let output = await tools.handle(
            ToolCall(
                name: "numbers_export_document",
                arguments: ["id": "D1", "to": .string("\(home)/Downloads/Reports alias/out.pdf"), "as": "PDF"]))
        #expect(output.failure == "ToolError.folderNotPassedOn", "\(output.text)")
        let refusal = output.text.components(separatedBy: "\n\n").last ?? ""
        #expect(refusal.contains("must be a new file in ~/Downloads") && !refusal.contains("Documents"), "\(refusal)")
        #expect(store.calls.isEmpty)
    }
}
