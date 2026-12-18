import Foundation
import Testing

@Suite("No Scripting Bridge")
struct ScriptingBridgeTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static let forbidden = ["Scripting" + "Bridge", "SB" + "Application", "SB" + "Object", "SB" + "ElementArray", "Numbers" + "Bridge"]

    @Test("Nothing in the package links, imports or names Scripting Bridge, and there is no Objective-C target")
    func absent() throws {
        for folder in ["Sources", "Tests", "Resources", "scripts", ".github"] {
            let directory = Self.root.appending(path: folder)
            guard let names = FileManager.default.subpaths(atPath: directory.path) else { continue }
            for name in names where !name.hasSuffix(".png") && !name.contains(".build") {
                var isFolder: ObjCBool = false
                let path = directory.appending(path: name).path
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
                #expect(!(name.hasSuffix(".m") || name.hasSuffix(".h")), "\(folder)/\(name) is Objective-C: this server drives Numbers with raw Apple events in Swift")
                if (name as NSString).lastPathComponent == "ScriptingBridgeTests.swift" { continue }
                guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
                for word in Self.forbidden {
                    #expect(!text.contains(word), "\(folder)/\(name) mentions \(word): Scripting Bridge sends no subject with make and fails on enumerations and missing values")
                }
            }
        }
        let package = try String(contentsOf: Self.root.appending(path: "Package.swift"), encoding: .utf8)
        for word in Self.forbidden { #expect(!package.contains(word), "Package.swift mentions \(word)") }
    }
}
