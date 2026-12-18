import Foundation

public struct NumbersSession: Sendable {
    public let connection: any NumbersConnection
    public let eventTimeout: Duration

    public init(connection: any NumbersConnection, eventTimeout: Duration = NumbersSession.defaultEventTimeout) {
        self.connection = connection
        self.eventTimeout = eventTimeout
    }

    public static let defaultEventTimeout = Duration.seconds(30)

    @discardableResult
    func send(_ event: ScriptEvent, timeout: Duration? = nil) async throws -> EventValue {
        try await connection.send(event, timeout: timeout ?? eventTimeout)
    }

    func get(_ target: Specifier, asText: Bool = false) async throws -> EventValue {
        try await send(
            NumbersTerms.Commands.get.event(
                direct: .specifier(target), asText ? [("as", .type(NumbersTerms.unicodeText))] : []))
    }

    func set(_ target: Specifier, to value: EventValue) async throws {
        try await send(NumbersTerms.Commands.set.event(direct: .specifier(target), [("to", value)]))
    }

    func count(_ kind: Code, of container: Specifier) async throws -> Int {
        let reply = try await send(
            NumbersTerms.Commands.count.event(direct: .specifier(container), [("each", .type(kind))]))
        guard let total = reply.integerValue else {
            throw ToolError.numbersFailure("Numbers did not answer a count with a number.")
        }
        return total
    }

    func delete(_ target: Specifier) async throws {
        try await send(NumbersTerms.Commands.delete.event(direct: .specifier(target)))
    }

    @discardableResult
    func make(
        _ kind: Code, in container: Specifier, properties: [RecordField] = [], data: EventValue? = nil
    ) async throws -> EventValue {
        var parameters: [(String, EventValue)] = [("new", .type(kind))]
        if let data { parameters.append(("with data", data)) }
        if !properties.isEmpty { parameters.append(("with properties", .record(properties))) }
        return try await send(NumbersTerms.Commands.make.event(parameters, subject: container))
    }

    func readEach(_ code: Code, of elements: Specifier, asText: Bool = false) async throws -> [EventValue] {
        let reply = try await get(elements.property(code), asText: asText)
        return reply.listValue ?? [reply]
    }

    func readProperties(_ definitions: [PropertyDefinition], of target: Specifier) async throws -> [String: EventValue] {
        var values: [String: EventValue] = [:]
        for definition in definitions {
            do {
                values[definition.name] = try await get(target.property(definition.code), asText: definition.isRichText)
            } catch let failure as EventFailure where !failure.numbersIsLost {
                values[definition.name] = .missing
            }
        }
        return values
    }
}
