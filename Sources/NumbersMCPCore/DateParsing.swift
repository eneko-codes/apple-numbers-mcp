import Foundation

enum DateParsing {

    static let acceptedForms =
        "2026-08-12 (midnight starting that day, in this Mac's time zone), 2026-08-12T09:00 or 2026-08-12T09:00:00 (this Mac's time zone), 2026-08-12T09:00:00+02:00 (with an offset, or Z)"

    enum Failure: Error, Equatable {
        case malformed
        case nonexistent
    }

    static func canonical(_ text: String, calendar: Calendar = .current) throws -> String {
        let moment = try parse(text, calendar: calendar)
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: moment)
    }

    static func parse(_ raw: String, calendar: Calendar = .current) throws -> Date {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let day = dayComponents(text) {
            return calendar.startOfDay(for: try local(day, fields: [.year, .month, .day], calendar: calendar))
        }
        if let moment = localComponents(text) {
            return try local(moment, fields: [.year, .month, .day, .hour, .minute, .second], calendar: calendar)
        }
        guard let day = dayComponents(String(text.prefix(10))) else { throw Failure.malformed }
        guard dayExists(day) else { throw Failure.nonexistent }
        guard text.wholeMatch(of: /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})/) != nil else {
            throw Failure.malformed
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let moment = formatter.date(from: text) else { throw Failure.malformed }
        return moment
    }

    private static func local(
        _ components: DateComponents, fields: Set<Calendar.Component>, calendar: Calendar
    ) throws -> Date {
        guard dayExists(components) else { throw Failure.nonexistent }
        guard let moment = calendar.date(from: components) else { throw Failure.nonexistent }
        let actual = calendar.dateComponents(fields, from: moment)
        guard fields.allSatisfy({ actual.value(for: $0) == (components.value(for: $0) ?? 0) }) else {
            throw Failure.nonexistent
        }
        return moment
    }

    private static func dayExists(_ components: DateComponents) -> Bool {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0) ?? gregorian.timeZone
        guard let day = gregorian.date(from: components) else { return false }
        let actual = gregorian.dateComponents([.year, .month, .day], from: day)
        return actual.year == components.year && actual.month == components.month && actual.day == components.day
    }

    private static func dayComponents(_ text: String) -> DateComponents? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    private static func localComponents(_ text: String) -> DateComponents? {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        guard halves.count == 2, var components = dayComponents(String(halves[0])) else { return nil }
        let pieces = halves[1].split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(pieces.count), pieces.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let hour = Int(pieces[0]), let minute = Int(pieces[1]),
            (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        let second = pieces.count == 3 ? Int(pieces[2]) : 0
        guard let second, (0...59).contains(second) else { return nil }
        components.hour = hour
        components.minute = minute
        components.second = second
        return components
    }
}
