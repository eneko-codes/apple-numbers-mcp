import CoreServices
import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("Apple events")
struct AppleEventTests {

    @Test("A four-character code reads back as the text it was made from")
    func codes() {
        #expect(Code("NmTb").description == "NmTb")
        #expect(Code("cha ").raw == 0x6368_6120)
    }

    @Test("A specifier is encoded as an object specifier and decoded to the same specifier")
    func specifierRoundTrip() {
        let cell = Specifier.application
            .identified(NumbersTerms.document, .text("DOC-1")).element(NumbersTerms.sheet, 2)
            .element(NumbersTerms.table, 3).named(NumbersTerms.cell, "B2").property(NumbersTerms.cellValue.code)
        let descriptor = Descriptors.descriptor(for: cell)
        #expect(descriptor.descriptorType == DescType(typeObjectSpecifier))
        #expect(Descriptors.value(of: descriptor) == .specifier(cell))
    }

    @Test("A document by id carries the identifier form, the text and the null container")
    func documentByIdentifier() {
        let descriptor = Descriptors.descriptor(for: Specifier.application.identified(NumbersTerms.document, .text("DOC-1")))
        #expect(descriptor.forKeyword(AEKeyword(keyAEDesiredClass))?.typeCodeValue == NumbersTerms.document.raw)
        #expect(descriptor.forKeyword(AEKeyword(keyAEKeyForm))?.enumCodeValue == Code("ID  ").raw)
        #expect(descriptor.forKeyword(AEKeyword(keyAEKeyData))?.stringValue == "DOC-1")
        #expect(descriptor.forKeyword(AEKeyword(keyAEContainer))?.descriptorType == DescType(typeNull))
    }

    @Test("Every element of a class and a named range survive the round trip")
    func otherSelectors() {
        let all = Specifier.application.every(NumbersTerms.window).property(NumbersTerms.identifier)
        let named = Specifier.application.identified(NumbersTerms.document, .text("X")).element(NumbersTerms.table, 1).named(NumbersTerms.range, "A1:B2").every(NumbersTerms.cell)
        for specifier in [all, named] {
            #expect(Descriptors.value(of: Descriptors.descriptor(for: specifier)) == .specifier(specifier))
        }
    }

    @Test("The subject travels as the event's subject attribute, the application included")
    func subject() {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.example.absent")
        for (subject, type) in [(Specifier.application, typeNull), (.application.identified(NumbersTerms.document, .text("D")), typeObjectSpecifier)] {
            let event = Descriptors.event(for: ScriptEvent("core", "crel", subject: subject), target: target)
            #expect(event.attributeDescriptor(forKeyword: Code("subj").raw)?.descriptorType == DescType(type))
        }
        let plain = Descriptors.event(for: ScriptEvent("core", "getd"), target: target)
        #expect(plain.attributeDescriptor(forKeyword: Code("subj").raw) == nil)
    }

    @Test("A make event holds kocl and prdt, and no insh", arguments: [true, false])
    func makeEvent(withProperties: Bool) {
        let event = NumbersTerms.Commands.make.event(
            [("new", .type(NumbersTerms.sheet))]
                + (withProperties ? [("with properties", .record([RecordField(NumbersTerms.name, .text("Plan"))]))] : []),
            subject: .application)
        let descriptor = Descriptors.event(for: event, target: NSAppleEventDescriptor(bundleIdentifier: "com.apple.Numbers"))
        #expect(descriptor.paramDescriptor(forKeyword: Code("kocl").raw)?.typeCodeValue == NumbersTerms.sheet.raw)
        #expect(descriptor.paramDescriptor(forKeyword: Code("insh").raw) == nil)
        #expect((descriptor.paramDescriptor(forKeyword: Code("prdt").raw) != nil) == withProperties)
    }

    @Test("Values round-trip through descriptors, a boolean stays a boolean and an enumeration stays an enumeration", arguments: [
        EventValue.boolean(true), .boolean(false), .integer(42), .real(1.5), .text("Äh ü"), .type("pTxt"),
        .enumerated("ascn"), .list([.integer(1), .text("x")]), .record([RecordField("pnam", .text("n"))]),
        .file("/Users/user/a.numbers"),
    ])
    func values(_ value: EventValue) {
        #expect(Descriptors.value(of: Descriptors.descriptor(for: value)) == value)
    }

    @Test("A boolean is a boolean descriptor, not the number one, and its value survives")
    func booleanDescriptor() {
        #expect(Descriptors.descriptor(for: .boolean(true)).descriptorType == DescType(typeBoolean))
        #expect(Descriptors.descriptor(for: .boolean(false)).descriptorType == DescType(typeBoolean))
        #expect(Descriptors.descriptor(for: .boolean(true)).booleanValue)
        #expect(!Descriptors.descriptor(for: .boolean(false)).booleanValue)
    }

    @Test("An enumeration is an enumerated descriptor with the code of the case")
    func enumerationDescriptor() {
        let descriptor = Descriptors.descriptor(for: .enumerated(NumbersTerms.cellFormats.code(named: "date and time")))
        #expect(descriptor.descriptorType == DescType(typeEnumerated))
        #expect(descriptor.enumCodeValue == Code("fdtm").raw)
    }

    @Test("A missing value is encoded as the missing-value type and decoded back")
    func missing() {
        #expect(Descriptors.value(of: Descriptors.descriptor(for: .missing)) == .missing)
    }

    @Test("A list that holds missing values keeps them in place")
    func missingInsideList() {
        let list = EventValue.list([.integer(1), .missing, .text("a"), .missing, .real(4.5)])
        #expect(Descriptors.value(of: Descriptors.descriptor(for: list)) == list)
    }

    @Test("A date carries the wall clock it was made from")
    func dateDescriptor() throws {
        let moment = Date(timeIntervalSince1970: 1_800_000_000)
        let descriptor = Descriptors.descriptor(for: .date(moment))
        #expect(descriptor.descriptorType == DescType(typeLongDateTime))
        #expect(Descriptors.value(of: descriptor) == .date(moment))
    }

    @Test("A complete event holds its class, id, target, direct object and parameters")
    func event() {
        let event = ScriptEvent(
            Code("core"), Code("setd"), direct: .specifier(Specifier.application.identified(NumbersTerms.document, .text("D"))),
            [RecordField("data", .text("x"))])
        let descriptor = Descriptors.event(for: event, target: NSAppleEventDescriptor(bundleIdentifier: "com.apple.Numbers"))
        #expect(descriptor.eventClass == Code("core").raw)
        #expect(descriptor.eventID == Code("setd").raw)
        #expect(descriptor.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.descriptorType == DescType(typeObjectSpecifier))
        #expect(descriptor.paramDescriptor(forKeyword: Code("data").raw)?.stringValue == "x")
    }

    private func moment(_ text: String, in zone: TimeZone) throws -> Date {
        let parts = text.split(separator: "T").map(String.init)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = parts[0].split(separator: "-").compactMap { Int($0) }
        var components = DateComponents(year: day[0], month: day[1], day: day[2])
        if parts.count == 2 {
            let time = parts[1].split(separator: ":").compactMap { Int($0) }
            components.hour = time[0]
            components.minute = time[1]
        }
        return try #require(calendar.date(from: components))
    }

    @Test("A cell date shows its own clock although the app applies the offset of now to every date", arguments: [
        ("Europe/Paris", "2026-12-17T12:00", "2027-07-01"), ("Europe/Paris", "2026-12-17T12:00", "2027-03-28T12:00"),
        ("Europe/Paris", "2026-12-17T12:00", "2027-01-15T12:00"), ("Europe/Paris", "2027-07-01T12:00", "2027-01-15"),
        ("Europe/Paris", "2027-07-01T12:00", "2027-08-12T09:00"), ("Europe/Paris", "2027-03-28T01:00", "2027-03-28T12:00"),
        ("Europe/Paris", "2027-10-31T01:00", "2027-10-31T12:00"), ("Pacific/Auckland", "2026-12-17T12:00", "2027-07-01T12:00"),
        ("Asia/Tokyo", "2026-12-17T12:00", "2027-07-01"),
    ])
    func cellDates(_ identifier: String, _ today: String, _ text: String) throws {
        let zone = try #require(TimeZone(identifier: identifier))
        let clock = CellClock(zone: zone, now: try moment(today, in: zone))
        let wanted = try moment(text, in: zone)
        let sent = clock.sent(for: wanted)
        var universal = Calendar(identifier: .gregorian)
        universal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let shown = universal.dateComponents([.year, .month, .day, .hour, .minute], from: sent.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: clock.now))))
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let asked = local.dateComponents([.year, .month, .day, .hour, .minute], from: wanted)
        #expect(shown.year == asked.year && shown.month == asked.month && shown.day == asked.day)
        #expect(shown.hour == asked.hour && shown.minute == asked.minute)
        #expect(clock.shown(by: sent) == wanted)
    }
}
