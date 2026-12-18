import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("Version agreement and packaging")
struct VersionTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The manifest, the server constant and Info.plist carry the same version")
    func versions() throws {
        #expect(try manifest()["version"] as? String == NumbersMCPServer.version)
        #expect(try plist("Resources/Info.plist")["CFBundleShortVersionString"] as? String == NumbersMCPServer.version)
    }

    @Test("The manifest lists exactly the tools the server offers")
    func tools() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        #expect(listed.allSatisfy { ($0["description"] as? String)?.isEmpty == false })
    }

    @Test("The manifest and the README describe each tool in the words the server advertises")
    func descriptions() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        let readme = try String(contentsOf: Self.root.appending(path: "README.md"), encoding: .utf8)
        for tool in ToolCatalog.all() {
            let does = (tool.description ?? "").components(separatedBy: "\n\n")[0]
            let entry = listed.first { $0["name"] as? String == tool.name }
            #expect(entry?["description"] as? String == does, "manifest: \(tool.name)")
            #expect(readme.contains("| `\(tool.name)` | \(does) |"), "README: \(tool.name)")
        }
    }

    @Test("The manifest states the sizes the server enforces")
    func sizes() throws {
        let text = try #require(try manifest()["long_description"] as? String)
        #expect(text.contains("\(Configuration.maximumCellsPerWrite) cells"))
        #expect(text.contains("\(Configuration.callTimeout.components.seconds) seconds"))
    }

    @Test("The bundle identifier matches the one pack.sh signs with, and the sandbox may control only Numbers")
    func identity() throws {
        let info = try plist("Resources/Info.plist")
        #expect(info["CFBundleIdentifier"] as? String == "codes.eneko.\(NumbersMCPServer.name)")
        #expect(info["CFBundleName"] as? String == NumbersMCPServer.name)
        #expect((info["NSAppleEventsUsageDescription"] as? String)?.isEmpty == false)
        let script = try String(contentsOf: Self.root.appending(path: "scripts/pack.sh"), encoding: .utf8)
        #expect(script.contains("--identifier \"codes.eneko.$NAME\""))
        #expect(script.contains("NAME=\"\(NumbersMCPServer.name)\""))
        let entitlements = try plist("Resources/entitlements.plist")
        #expect(entitlements["com.apple.security.app-sandbox"] as? Bool == true)
        #expect(
            entitlements["com.apple.security.temporary-exception.apple-events"] as? [String]
                == ["com.apple.Numbers"])
        #expect(Set(entitlements.keys) == [
            "com.apple.security.app-sandbox", "com.apple.security.automation.apple-events",
            "com.apple.security.temporary-exception.apple-events",
            "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            "com.apple.security.temporary-exception.files.home-relative-path.read-only",
            "com.apple.security.files.downloads.read-write",
        ])
        #expect(entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String] == ["/Desktop/", "/Documents/", "/Code/"])
        #expect(entitlements["com.apple.security.files.downloads.read-write"] as? Bool == true)
        #expect(entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String] == ["/Library/Logs/codes.eneko.mcp/"])
        #expect(Set(info.keys.filter { $0.hasSuffix("UsageDescription") }) == ["NSAppleEventsUsageDescription", "NSDesktopFolderUsageDescription", "NSDocumentsFolderUsageDescription", "NSDownloadsFolderUsageDescription"])
    }

    @Test("The package declares no third-party dependency")
    func dependencies() throws {
        let package = try String(contentsOf: Self.root.appending(path: "Package.swift"), encoding: .utf8)
        #expect(!package.contains(".package("))
        #expect(!package.contains(".product("))
    }

    @Test("No source or test file carries a comment")
    func noComments() throws {
        let folders = ["Sources/NumbersMCPCore", "Sources/apple-numbers-mcp", "Tests/NumbersMCPCoreTests"]
        let copied: Set<String> = [
            "MCPServer.swift", "Value.swift", "ToolStandard.swift", "UserHome.swift",
            "MCPProtocolTests.swift", "ToolStandardTests.swift", "UserHomeTests.swift",
        ]
        for folder in folders {
            let directory = Self.root.appending(path: folder)
            for name in try FileManager.default.subpathsOfDirectory(atPath: directory.path)
            where (name.hasSuffix(".swift") || name.hasSuffix(".m") || name.hasSuffix(".h"))
                && !copied.contains((name as NSString).lastPathComponent)
            {
                let text = try String(contentsOf: directory.appending(path: name), encoding: .utf8)
                for line in text.split(separator: "\n") where line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    Issue.record("\(folder)/\(name) holds a comment: \(line)")
                }
            }
        }
    }
}
