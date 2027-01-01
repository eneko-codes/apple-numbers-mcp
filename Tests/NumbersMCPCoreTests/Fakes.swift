import Foundation
import Synchronization

@testable import NumbersMCPCore

final class FakeNumbersStore: NumbersStore {
    struct Call: Sendable, Equatable {
        let operation: StoreOperation
        let arguments: [String: Value]
    }

    private let state = Mutex<[Call]>([])
    private let handlers = Mutex<[StoreOperation: @Sendable ([String: Value]) throws -> Value]>([:])
    nonisolated(unsafe) var availabilityValue = NumbersAvailability.ready

    var calls: [Call] { state.withLock { $0 } }

    func on(_ operation: StoreOperation, _ handler: @escaping @Sendable ([String: Value]) throws -> Value) {
        handlers.withLock { $0[operation] = handler }
    }

    func availability() -> NumbersAvailability { availabilityValue }

    func perform(_ operation: StoreOperation, _ arguments: [String: Value]) async throws -> StoreResult {
        state.withLock { $0.append(Call(operation: operation, arguments: arguments)) }
        let value = try handlers.withLock { $0[operation] }.map { try $0(arguments) } ?? .object([:])
        return StoreResult(value, objects: [TouchedObject(name: "Budget", identifier: "D1")])
    }
}

final class FakeFiles: FileInspector {
    private let states = Mutex<[String: [FileState?]]>([:])
    private let drafts = Mutex<Set<String>>([])
    private let unreadable = Mutex<Set<String>>([])
    private let stuck = Mutex<Set<String>>([])
    private let cleared = Mutex<[String]>([])

    init() {
        script("/Users/user/Downloads", [FileState(modified: nil, size: 0, inode: 1)])
    }

    func script(_ path: String, _ sequence: [FileState?]) {
        states.withLock { $0[path] = sequence }
    }

    func markDraft(_ path: String) { drafts.withLock { _ = $0.insert(path) } }
    func markUnreadable(_ path: String) { unreadable.withLock { _ = $0.insert(path) } }
    func markStuck(_ path: String) { stuck.withLock { _ = $0.insert(path) } }

    var clearedMarks: [String] { cleared.withLock { $0 } }

    func hasDraftMark(atPath path: String) -> Bool? {
        unreadable.withLock { $0.contains(path) } ? nil : drafts.withLock { $0.contains(path) }
    }

    func clearDraftMark(atPath path: String) -> Bool {
        if stuck.withLock({ $0.contains(path) }) { return false }
        drafts.withLock { _ = $0.remove(path) }
        cleared.withLock { $0.append(path) }
        return true
    }

    func state(atPath path: String) throws -> FileState? {
        states.withLock { all in
            guard var sequence = all[path], !sequence.isEmpty else { return nil }
            let next = sequence.count > 1 ? sequence.removeFirst() : sequence[0]
            all[path] = sequence
            return next
        }
    }
}

func file(_ size: Int = 10, inode: Int = 1) -> FileState {
    FileState(modified: Date(timeIntervalSince1970: 1_700_000_000 + Double(size)), size: size, inode: inode)
}

struct ToolResult {
    let text: String
    let isError: Bool
    let objects: [TouchedObject]
    let failure: String?
    let count: Int
}

func call(
    _ name: String, _ arguments: [String: Value] = [:], store: FakeNumbersStore = FakeNumbersStore(),
    files: any FileInspector = FakeFiles(), timeout: Duration = .seconds(5)
) async -> ToolResult {
    let tools = NumbersTools(store: store, files: files, folders: ChosenFolders(paths: ["/Users/user/Downloads"], canWrite: true), timeout: timeout)
    let output = await tools.handle(ToolCall(name: name, arguments: arguments)).withinTheStandard()
    return ToolResult(text: output.text, isError: output.isError, objects: output.objects, failure: output.failure, count: output.count)
}

func document(id: String = "D1", name: String = "Budget", modified: Bool = false, file: String? = nil) -> Value {
    var fields: [String: Value] = [
        "id": .string(id), "name": .string(name), "modified": .bool(modified),
        "passwordProtected": .bool(false),
    ]
    if let file { fields["file"] = .string(file) }
    return .object(fields)
}
