import Foundation
import Synchronization

public struct EventNumbersStore: NumbersStore {
    let session: NumbersSession
    let zone: TimeZone
    let clock: @Sendable () -> Date

    public init(
        connection: any NumbersConnection = SystemNumbersConnection(),
        eventTimeout: Duration = NumbersSession.defaultEventTimeout,
        zone: TimeZone = .current,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        session = NumbersSession(connection: connection, eventTimeout: eventTimeout)
        self.zone = zone
        self.clock = clock
    }

    public func availability() -> NumbersAvailability {
        session.connection.availability()
    }

    public func perform(_ operation: StoreOperation, _ arguments: [String: Value]) async throws -> StoreResult {
        let request = Request(arguments)
        do {
            return try await run(operation, request)
        } catch {
            throw StoreFailure(error, objects: request.trace.objects)
        }
    }

    final class Trace: Sendable {
        private let known = Mutex<[TouchedObject]>([])

        var objects: [TouchedObject] { known.withLock { $0 } }

        func note(_ object: TouchedObject) { known.withLock { $0 = [object] } }
    }

    struct Request {
        let arguments: [String: Value]
        let trace = Trace()

        init(_ arguments: [String: Value]) { self.arguments = arguments }

        func int(_ key: String) -> Int { arguments[key]?.intValue ?? 0 }
        func string(_ key: String) -> String? { arguments[key]?.stringValue }
        func bool(_ key: String) -> Bool { arguments[key]?.boolValue ?? false }
        func has(_ key: String) -> Bool { arguments[key] != nil && arguments[key] != .null }
        func object(_ key: String) -> [String: Value] { arguments[key]?.objectValue ?? [:] }
        func strings(_ key: String) -> [String] { (arguments[key]?.arrayValue ?? []).compactMap(\.stringValue) }
    }

    private func run(_ operation: StoreOperation, _ request: Request) async throws -> StoreResult {
        switch operation {
        case .listDocuments: return try await listDocuments()
        case .getDocument: return try await getDocument(request)
        case .listTemplates: return try await listTemplates()
        case .createDocument: return try await createDocument(request)
        case .openDocument: return try await openDocument(request)
        case .saveDocument: return try await saveDocument(request)
        case .closeDocument: return try await closeDocument(request)
        case .exportDocument: return try await exportDocument(request)
        case .setPassword: return try await setPassword(request)
        case .removePassword: return try await removePassword(request)
        case .printDocument: return try await printDocument(request)
        case .listWindows: return try await listWindows()
        case .updateWindow: return try await updateWindow(request)
        case .listSheets: return try await listSheets(request)
        case .createSheet: return try await createSheet(request)
        case .updateSheet: return try await updateSheet(request)
        case .deleteSheet: return try await deleteSheet(request)
        case .listTables: return try await listTables(request)
        case .getTable: return try await getTable(request)
        case .createTable: return try await createTable(request)
        case .updateTable: return try await updateTable(request)
        case .deleteTable: return try await deleteTable(request)
        case .readRange: return try await readRange(request)
        case .writeRange: return try await writeRange(request)
        case .formatRange: return try await formatRange(request)
        case .clearRange: return try await clearRange(request)
        case .mergeRange: return try await mergeOrUnmerge(request, merge: true)
        case .unmergeRange: return try await mergeOrUnmerge(request, merge: false)
        case .sortTable: return try await sortTable(request)
        case .transposeTable: return try await transposeTable(request)
        case .addRows: return try await addLines(request, rows: true)
        case .addColumns: return try await addLines(request, rows: false)
        case .removeRows: return try await removeLines(request, rows: true)
        case .removeColumns: return try await removeLines(request, rows: false)
        case .updateRows: return try await resizeLines(request, rows: true)
        case .updateColumns: return try await resizeLines(request, rows: false)
        case .listItems: return try await listItems(request)
        case .getItem: return try await getItem(request)
        case .createItem: return try await createItem(request)
        case .updateItem: return try await updateItem(request)
        case .deleteItem: return try await deleteItem(request)
        }
    }

    static func outOfRange(_ what: String, _ asked: Int, _ count: Int) -> ToolError {
        .noSuch(thing: what, number: asked, existing: count)
    }

    static func plain(_ value: EventValue) -> Value {
        switch value {
        case .missing: return .null
        case .boolean(let flag): return .bool(flag)
        case .integer(let number): return .int(number)
        case .real(let number): return number == number.rounded() && abs(number) < 1e15 ? .int(Int(number)) : .double(number)
        case .text(let text): return .string(text)
        case .file(let path): return .string(path)
        default: return .null
        }
    }

    static func point(_ value: EventValue) -> Value {
        guard let pair = value.listValue, pair.count == 2, let x = pair[0].realValue, let y = pair[1].realValue else {
            return .null
        }
        return .object(["x": .int(Int(x.rounded())), "y": .int(Int(y.rounded()))])
    }

    static func color(_ value: EventValue) -> Value {
        guard let parts = value.listValue, parts.count == 3 else { return .null }
        let numbers = parts.compactMap(\.integerValue)
        guard numbers.count == 3 else { return .null }
        return .object(["red": .int(numbers[0]), "green": .int(numbers[1]), "blue": .int(numbers[2])])
    }

    func isoDate(_ stored: Date) -> String {
        let moment = CellClock(zone: zone, now: clock()).shown(by: stored)
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = zone
        formatter.formatOptions = [.withInternetDateTime, .withColonSeparatorInTimeZone]
        return formatter.string(from: moment)
    }

    func cellJSON(_ value: EventValue) -> Value {
        if case .date(let stored) = value { return .object(["date": .string(isoDate(stored))]) }
        return Self.plain(value)
    }

    func appDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text).map { CellClock(zone: zone, now: clock()).sent(for: $0) }
    }

    func json(_ value: EventValue, kind: Kind) -> Value {
        switch kind {
        case .point: return Self.point(value)
        case .color: return Self.color(value)
        case .choice(let enumeration):
            if case .enumerated(let code) = value, let name = enumeration.name(for: code) { return .string(name) }
            return .null
        case .rectangle:
            guard let sides = value.listValue, sides.count == 4, let numbers = Optional(sides.compactMap(\.realValue)),
                numbers.count == 4
            else { return .null }
            return .object([
                "x": .int(Int(numbers[0].rounded())), "y": .int(Int(numbers[1].rounded())),
                "width": .int(Int((numbers[2] - numbers[0]).rounded())),
                "height": .int(Int((numbers[3] - numbers[1]).rounded())),
            ])
        case .value: return cellJSON(value)
        default: return Self.plain(value)
        }
    }

    func encode(_ value: Value, as kind: Kind) -> EventValue? {
        switch kind {
        case .integer:
            return value.doubleValue.map { .integer(Int($0.rounded())) }
        case .real:
            return value.doubleValue.map(EventValue.real)
        case .boolean:
            return value.boolValue.map(EventValue.boolean)
        case .text, .richText:
            return value.stringValue.map(EventValue.text)
        case .file, .fileOrText:
            return value.stringValue.map(EventValue.file)
        case .point:
            guard let fields = value.objectValue, let x = fields["x"]?.doubleValue, let y = fields["y"]?.doubleValue
            else { return nil }
            return .list([.integer(Int(x.rounded())), .integer(Int(y.rounded()))])
        case .rectangle:
            guard let fields = value.objectValue, let x = fields["x"]?.doubleValue, let y = fields["y"]?.doubleValue,
                let width = fields["width"]?.doubleValue, let height = fields["height"]?.doubleValue
            else { return nil }
            return .list([x, y, x + width, y + height].map { .integer(Int($0.rounded())) })
        case .color:
            guard let fields = value.objectValue, let red = fields["red"]?.intValue, let green = fields["green"]?.intValue,
                let blue = fields["blue"]?.intValue
            else { return nil }
            return .list([.integer(red), .integer(green), .integer(blue)])
        case .choice(let enumeration):
            return value.stringValue.flatMap { enumeration.code(for: $0) }.map(EventValue.enumerated)
        case .value:
            return nil
        }
    }

    static func same(_ asked: Value, _ found: Value) -> Bool {
        switch (asked, found) {
        case (.bool, _), (_, .bool): return asked == found
        case (.int, .int), (.int, .double), (.double, .int), (.double, .double):
            return abs((asked.doubleValue ?? 0) - (found.doubleValue ?? 0)) < 0.5
        case (.object(let wanted), .object(let read)):
            return wanted.allSatisfy { key, value in read[key].map { same(value, $0) } ?? false }
        default: return asked == found
        }
    }

    static func difference(_ differing: [String], from detail: String = "Numbers accepted the change but reads back something else for") -> ToolError {
        .numbersFailure("\(detail): \(differing.sorted().joined(separator: ", ")).")
    }
}
