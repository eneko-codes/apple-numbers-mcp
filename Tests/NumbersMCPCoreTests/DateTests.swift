import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("Dates in numbers_write_range")
struct DateTests {

    private static var madrid: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    @Test("The three forms give the moment they name", arguments: [
        ("2027-03-09", "2027-03-08T23:00:00Z"),
        ("2027-03-09T09:00", "2027-03-09T08:00:00Z"),
        ("2027-03-09T09:00:30", "2027-03-09T08:00:30Z"),
        ("2027-03-09T09:00:00+01:00", "2027-03-09T08:00:00Z"),
        ("2027-03-09T09:00:00Z", "2027-03-09T09:00:00Z"),
    ])
    func forms(text: String, canonical: String) throws {
        #expect(try DateParsing.canonical(text, calendar: Self.madrid) == canonical)
    }

    @Test("A day or a time that does not exist is refused, not moved", arguments: [
        "2027-02-30", "2027-02-29", "2027-04-31", "2027-03-28T02:30", "2027-02-30T09:00", "2027-02-30T09:00:00+01:00",
    ])
    func nonexistent(text: String) {
        #expect(throws: DateParsing.Failure.nonexistent) { try DateParsing.canonical(text, calendar: Self.madrid) }
    }

    @Test("Text that is no date is refused", arguments: [
        "yesterday", "", "2027-3-9", "09/03/2027", "2027-03-09T25:00", "2027-03-09T09", "2027-03-09 09:00", "2027-13-01",
        "2027-03-09T09:00:00+0100x",
    ])
    func malformed(text: String) {
        #expect(throws: DateParsing.Failure.malformed) { try DateParsing.canonical(text, calendar: Self.madrid) }
    }

    @Test("The tool accepts the three forms, passes a UTC moment on, and refuses an impossible date")
    func tool() async throws {
        let store = FakeNumbersStore()
        let address: [String: Value] = ["id": "D1", "sheet": 1, "table": 1, "range": "A1", "expected_name": "Budget", "confirm": true]
        for text in ["2027-03-09", "2027-03-09T09:00", "2027-03-09T09:00:00+01:00"] {
            let result = await call("numbers_write_range", address.merging(["values": [[["date": .string(text)]]]]) { $1 }, store: store)
            #expect(!result.isError, "\(text): \(result.text)")
        }
        let sent = store.calls.compactMap { $0.arguments["values"]?.arrayValue?.first?.arrayValue?.first?.objectValue?["date"]?.stringValue }
        #expect(sent.count == 3)
        #expect(sent.allSatisfy { $0.hasSuffix("Z") })
        let impossible = await call("numbers_write_range", address.merging(["values": [[["date": "2027-02-30"]]]]) { $1 }, store: store)
        #expect(impossible.isError)
        #expect(impossible.text.contains("does not exist"))
        #expect(store.calls.count == 3)
        #expect(impossible.text.contains(DateParsing.acceptedForms))
        let tool = try #require(ToolCatalog.all().first { $0.name == "numbers_write_range" })
        let text = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue?["values"]?.objectValue?["description"]?.stringValue)
        #expect(text.contains(DateParsing.acceptedForms) && text.contains("does not exist"))
    }
}
