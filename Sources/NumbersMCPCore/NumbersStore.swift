import Foundation

public enum NumbersAvailability: Sendable, Equatable {
    case ready
    case notInstalled
    case notRunning
    case automationDenied
    case consentNotGranted

    public var blocksCalls: Bool {
        switch self {
        case .ready, .consentNotGranted: return false
        case .notInstalled, .notRunning, .automationDenied: return true
        }
    }
}

public enum StoreOperation: String, Sendable, CaseIterable {
    case listDocuments, getDocument, listTemplates, createDocument, openDocument, saveDocument
    case closeDocument, exportDocument, setPassword, removePassword, printDocument
    case listWindows, updateWindow
    case listSheets, createSheet, updateSheet, deleteSheet
    case listTables, getTable, createTable, updateTable, deleteTable
    case readRange, writeRange, formatRange, clearRange, mergeRange, unmergeRange
    case sortTable, transposeTable
    case addRows, addColumns, removeRows, removeColumns, updateRows, updateColumns
    case listItems, getItem, createItem, updateItem, deleteItem
}

public struct StoreResult: Sendable {
    public var value: Value
    public var objects: [TouchedObject]
    public var count: Int?

    public init(_ value: Value, objects: [TouchedObject], count: Int? = nil) {
        self.value = value
        self.objects = objects
        self.count = count
    }
}

public struct StoreFailure: Error, Sendable {
    public let error: any Error
    public let objects: [TouchedObject]

    public init(_ error: any Error, objects: [TouchedObject]) {
        self.error = error
        self.objects = objects
    }
}

public protocol NumbersStore: Sendable {
    func availability() -> NumbersAvailability
    func perform(_ operation: StoreOperation, _ arguments: [String: Value]) async throws -> StoreResult
}
