import Foundation
import Synchronization

@testable import NumbersMCPCore

func describe(_ specifier: Specifier) -> String {
    switch specifier {
    case .application:
        return "app"
    case .property(let code, let container):
        return "\(describe(container)).\(code)"
    case .element(let kind, let selector, let container):
        let chosen: String
        switch selector {
        case .index(let position): chosen = "[\(position)]"
        case .all: chosen = "[*]"
        case .name(let name): chosen = "[\"\(name)\"]"
        case .identifier(let value):
            switch value {
            case .text(let text): chosen = "[id \"\(text)\"]"
            case .integer(let number): chosen = "[id \(number)]"
            default: chosen = "[id ?]"
            }
        case .other(let form): chosen = "[\(form)]"
        }
        return "\(describe(container)).\(kind)\(chosen)"
    }
}

final class FakeNumbersConnection: NumbersConnection, @unchecked Sendable {
    private let state = Mutex<State>(State())

    struct State {
        var events: [ScriptEvent] = []
        var answers: [String: EventValue] = [:]
        var failures: [String: EventFailure] = [:]
        var availability = NumbersAvailability.ready
        var onEvent: (@Sendable (ScriptEvent) -> EventValue?)?
    }

    var events: [ScriptEvent] { state.withLock { $0.events } }

    func answer(_ path: String, _ value: EventValue) { state.withLock { $0.answers[path] = value } }
    func fail(_ path: String, _ failure: EventFailure) { state.withLock { $0.failures[path] = failure } }
    func react(_ handler: @escaping @Sendable (ScriptEvent) -> EventValue?) { state.withLock { $0.onEvent = handler } }

    func availability() -> NumbersAvailability { state.withLock { $0.availability } }

    func key(_ event: ScriptEvent) -> String {
        guard case .specifier(let target)? = event.directObject else { return "\(event.eventClass)\(event.eventID)" }
        let verb = event.eventID == "getd" ? "get" : event.eventID == "cnte" ? "count" : "\(event.eventID)"
        return "\(verb) \(describe(target))"
    }

    func send(_ event: ScriptEvent, timeout: Duration) async throws -> EventValue {
        let outcome: (EventValue?, EventFailure?) = state.withLock { state in
            state.events.append(event)
            if event.eventID == "crel", event.subject == nil { return (nil, EventFailure(number: -1700, message: nil)) }
            if let reaction = state.onEvent, let value = reaction(event) { return (value, nil) }
            let name = key(event)
            if let failure = state.failures[name] { return (nil, failure) }
            if event.eventID == "cnte", state.answers[name] == nil { return (.integer(0), nil) }
            return (state.answers[name], nil)
        }
        if let failure = outcome.1 { throw failure }
        return outcome.0 ?? .missing
    }

    func sent(_ name: String) -> [ScriptEvent] { events.filter { key($0) == name } }
}

func storeOf(
    _ connection: FakeNumbersConnection, zone: String = "Europe/Paris", now: String = "2026-12-17T12:00:00Z"
) -> EventNumbersStore {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    let moment = formatter.date(from: now)!
    return EventNumbersStore(connection: connection, zone: TimeZone(identifier: zone)!, clock: { moment })
}

enum Fixtures {
    static let document = "app.docu[id \"DOC-1\"]"
    static let sheet = "\(document).NmSh[1]"
    static let table = "\(sheet).NmTb[1]"

    static func openDocument(_ connection: FakeNumbersConnection) {
        connection.answer("get \(document).ID  ", .text("DOC-1"))
    }
}
