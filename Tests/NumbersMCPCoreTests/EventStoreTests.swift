import Foundation
import Synchronization
import Testing

@testable import NumbersMCPCore

private final class Counter: @unchecked Sendable {
    private let value: Mutex<Int>
    init(_ start: Int) { value = Mutex(start) }
    func next() -> Int { value.withLock { $0 += 1; return $0 } }
    var current: Int { value.withLock { $0 } }
}

private func target(_ event: ScriptEvent) -> String {
    if case .specifier(let specifier)? = event.directObject { return describe(specifier) }
    return ""
}

@Suite("The store over raw Apple events")
struct EventStoreTests {

    private func connectionWithGrowingCounts(
        kind: String, container: String, start: Int, makes: Bool = true
    ) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        let total = Counter(start)
        connection.react { event in
            if event.eventID == "crel", makes, event.parameter("kocl") == .type(Code(kind)) { _ = total.next() }
            if event.eventID == "cnte", target(event) == container, event.parameter("kocl") == .type(Code(kind)) {
                return .integer(total.current)
            }
            return nil
        }
        return connection
    }

    @Test("A sheet is made with the document as subject, its class and name, and no location")
    func createSheet() async throws {
        let connection = connectionWithGrowingCounts(kind: "NmSh", container: Fixtures.document, start: 1)
        connection.answer("get \(Fixtures.sheet).pnam", .text("Plan"))
        let store = storeOf(connection)
        let result = try await store.perform(.createSheet, ["id": "DOC-1", "name": "Plan"])
        let made = try #require(connection.events.first { $0.eventID == "crel" })
        #expect(made.subject == Specifier.application.identified(NumbersTerms.document, .text("DOC-1")))
        #expect(made.parameter("kocl") == .type(NumbersTerms.sheet))
        #expect(made.parameter("insh") == nil)
        #expect(made.parameter("prdt") == .record([RecordField("pnam", .text("Plan"))]))
        #expect(result.value.objectValue?["index"] == .int(2))
    }

    @Test("A make that answers without an error and creates nothing ends in an error that says so")
    func createsNothing() async {
        let connection = connectionWithGrowingCounts(kind: "NmSh", container: Fixtures.document, start: 1, makes: false)
        let store = storeOf(connection)
        let error = await thrown { _ = try await store.perform(.createSheet, ["id": "DOC-1"]) }
        #expect(error as? ToolError == .numbersFailure("Numbers answered the make command without an error and created nothing: it still holds 1 sheets."))
    }

    @Test("Numbers' own refusal of a make without a subject is the double's too, so a missing subject cannot pass")
    func refusesWithoutSubject() async {
        let connection = FakeNumbersConnection()
        await #expect(throws: EventFailure(number: -1700, message: nil)) {
            try await connection.send(NumbersTerms.Commands.make.event([("new", .type(NumbersTerms.sheet))]), timeout: .seconds(1))
        }
    }

    @Test("A document is made with the application as subject and found by the id that appeared")
    func createDocument() async throws {
        let connection = FakeNumbersConnection()
        let made = Counter(0)
        connection.react { event in
            if event.eventID == "crel" { _ = made.next(); return .missing }
            if event.eventID == "getd", target(event) == "app.docu[*].ID  " {
                return .list(made.current == 0 ? [.text("OLD")] : [.text("OLD"), .text("NEW")])
            }
            if event.eventID == "getd", target(event) == "app.docu[id \"NEW\"].ID  " { return .text("NEW") }
            return nil
        }
        let store = storeOf(connection)
        let result = try await store.perform(.createDocument, [:])
        let event = try #require(connection.events.first { $0.eventID == "crel" })
        #expect(event.subject == .application)
        #expect(event.parameter("kocl") == .type(NumbersTerms.document))
        #expect(result.value.objectValue?["id"] == .string("NEW"))
    }

    @Test("A table is made in its sheet with the sizes as properties under the dictionary's codes")
    func createTable() async throws {
        let connection = connectionWithGrowingCounts(kind: "NmTb", container: Fixtures.sheet, start: 0)
        let counts = Counter(0)
        connection.react { event in
            if event.eventID == "crel" { _ = counts.next() }
            if event.eventID == "cnte", target(event) == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", target(event) == Fixtures.sheet { return .integer(counts.current) }
            if event.eventID == "getd", target(event).hasSuffix(".NmTr") { return .integer(5) }
            if event.eventID == "getd", target(event).hasSuffix(".NmTc") { return .integer(4) }
            if event.eventID == "getd", target(event).hasSuffix(".ID  ") { return .text("DOC-1") }
            if event.eventID == "getd" { return .text("x") }
            return nil
        }
        let store = storeOf(connection)
        _ = try await store.perform(.createTable, ["id": "DOC-1", "sheet": 1, "properties": .object(["rowCount": 5, "columnCount": 4])])
        let made = try #require(connection.events.first { $0.eventID == "crel" })
        #expect(made.subject == Specifier.application.identified(NumbersTerms.document, .text("DOC-1")).element(NumbersTerms.sheet, 1))
        #expect(made.parameter("kocl") == .type(NumbersTerms.table))
        #expect(made.parameter("prdt") == .record([RecordField("NmTc", .integer(4)), RecordField("NmTr", .integer(5))]) || made.parameter("prdt") == .record([RecordField("NmTr", .integer(5)), RecordField("NmTc", .integer(4))]))
    }

    @Test("An image is made with the property file, never file name")
    func createImage() async throws {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        let counts = Counter(0)
        connection.react { event in
            if event.eventID == "crel" { _ = counts.next() }
            if event.eventID == "cnte", target(event) == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", target(event) == Fixtures.sheet { return .integer(counts.current) }
            return nil
        }
        let store = storeOf(connection)
        _ = try? await store.perform(.createItem, ["id": "DOC-1", "sheet": 1, "class": "image", "properties": .object([:]), "file": "/Users/user/logo.png", "readProperties": .array([])])
        let made = try #require(connection.events.first { $0.eventID == "crel" })
        #expect(made.parameter("prdt") == .record([RecordField("file", .file("/Users/user/logo.png"))]))
    }

    private func rangeConnection(_ cells: EventValue) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.table { return .integer(4) }
            if event.eventID == "getd", name.hasSuffix(".NmCl[*].NMCv") { return cells }
            return nil
        }
        return connection
    }

    private let rangeRequest: [String: Value] = [
        "id": "DOC-1", "sheet": 1, "table": 1, "firstRow": 1, "firstColumn": 1, "lastRow": 1, "lastColumn": 4,
        "properties": .array(["value"]), "budget": 5,
    ]

    @Test("A row with empty cells is read with each empty cell in its place")
    func missingInsideRange() async throws {
        let store = storeOf(rangeConnection(.list([.integer(1), .missing, .text("a"), .missing])))
        let result = try await store.perform(.readRange, rangeRequest)
        #expect(result.value.objectValue?["values"] == .array([.array([.int(1), .null, .string("a"), .null])]))
    }

    @Test("A count that does not match the cells is an error")
    func countMismatch() async {
        let store = storeOf(rangeConnection(.list([.integer(1), .text("a"), .text("b")])))
        let error = await thrown { _ = try await store.perform(.readRange, rangeRequest) }
        #expect(error as? ToolError == .numbersFailure("Numbers returned 3 cells for a row of 4."))
    }

    @Test("A date read in winter that was written in summer shows its own clock with this Mac's offset")
    func readsDate() async throws {
        let wanted = Date(timeIntervalSince1970: 1_814_097_600)
        let sent = CellClock(zone: TimeZone(identifier: "Europe/Paris")!, now: ISO8601DateFormatter().date(from: "2026-12-17T12:00:00Z")!).sent(for: wanted)
        let store = storeOf(rangeConnection(.list([.date(sent), .missing, .missing, .missing])))
        let result = try await store.perform(.readRange, rangeRequest)
        let shown = result.value.objectValue?["values"]?.arrayValue?.first?.arrayValue?.first?.objectValue?["date"]?.stringValue
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Europe/Paris")
        formatter.formatOptions = [.withInternetDateTime, .withColonSeparatorInTimeZone]
        #expect(shown == formatter.string(from: wanted))
    }

    private func writeConnection(found: EventValue, formula: EventValue = .list([.missing])) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.table { return .integer(4) }
            if event.eventID == "getd", name.hasSuffix(".NMCv") { return found }
            if event.eventID == "getd", name.hasSuffix(".NMCf") { return formula }
            return nil
        }
        return connection
    }

    private func write(_ value: Value, connection: FakeNumbersConnection, zone: String = "Europe/Paris", now: String = "2026-12-17T12:00:00Z") async throws -> Value {
        try await storeOf(connection, zone: zone, now: now).perform(
            .writeRange,
            ["id": "DOC-1", "sheet": 1, "table": 1, "firstRow": 1, "firstColumn": 1, "values": .array([.array([value])]), "budget": 5]
        ).value
    }

    @Test("A boolean is sent as a boolean, and the 1 the app stores for it is no difference")
    func booleans() async throws {
        let connection = writeConnection(found: .list([.integer(1)]))
        let result = try await write(.bool(true), connection: connection)
        let set = try #require(connection.events.first { $0.eventID == "setd" })
        #expect(set.parameter("data") == .boolean(true))
        #expect(result.objectValue?["differenceCount"] == .int(0))
    }

    @Test("A formula is compared with the cell's formula, not with its value")
    func formulas() async throws {
        let connection = writeConnection(found: .list([.real(4.5)]), formula: .list([.text("=SUM(B2:B4)")]))
        let result = try await write("=SUM(B2:B4)", connection: connection)
        #expect(result.objectValue?["differenceCount"] == .int(0))
    }

    @Test("A summer date written in winter is sent so that the app shows the wall clock that was meant", arguments: [
        ("2026-12-17T12:00:00Z", "2027-07-01T12:00:00+02:00", "2027-07-01T11:00:00Z"),
        ("2027-07-01T12:00:00Z", "2027-01-15T12:00:00+01:00", "2027-01-15T10:00:00Z"),
        ("2026-12-17T12:00:00Z", "2027-01-15T12:00:00+01:00", "2027-01-15T11:00:00Z"),
    ])
    func writesDate(now: String, text: String, expected: String) async throws {
        let formatter = ISO8601DateFormatter()
        let connection = writeConnection(found: .list([.missing]))
        _ = try? await write(.object(["date": .string(text)]), connection: connection, now: now)
        let set = try #require(connection.events.first { $0.eventID == "setd" })
        guard case .date(let sent)? = set.parameter("data") else {
            Issue.record("no date sent")
            return
        }
        #expect(formatter.string(from: sent) == expected)
    }

    @Test("A format with an enumeration is sent as an enumeration and read back by name")
    func formats() async throws {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.table { return .integer(4) }
            if event.eventID == "getd", name.hasSuffix(".NMCT") { return .enumerated("fdtm") }
            if event.eventID == "getd", name.hasSuffix(".texA") { return .enumerated("actr") }
            if event.eventID == "getd", name.hasSuffix(".texC") { return .list([.integer(65535), .integer(0), .integer(0)]) }
            return nil
        }
        let store = storeOf(connection)
        let result = try await store.perform(
            .formatRange,
            [
                "id": "DOC-1", "sheet": 1, "table": 1, "firstRow": 1, "firstColumn": 1, "lastRow": 2, "lastColumn": 2,
                "properties": .object([
                    "format": "date and time", "alignment": "center",
                    "textColor": .object(["red": 65535, "green": 0, "blue": 0]),
                ]),
            ])
        let sets = connection.events.filter { $0.eventID == "setd" }.compactMap { $0.parameter("data") }
        #expect(sets.contains(.enumerated("fdtm")) && sets.contains(.enumerated("actr")))
        #expect(sets.contains(.list([.integer(65535), .integer(0), .integer(0)])))
        #expect(result.value.objectValue?["format"]?.objectValue?["format"] == .string("date and time"))
    }

    private func formatConnection(readBack: [EventValue]) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.table { return .integer(4) }
            if event.eventID == "getd", name.hasSuffix(".texC") { return .list(readBack) }
            return nil
        }
        return connection
    }

    private func formatColor(_ readBack: [EventValue]) async throws -> Value {
        try await storeOf(formatConnection(readBack: readBack)).perform(
            .formatRange,
            [
                "id": "DOC-1", "sheet": 1, "table": 1, "firstRow": 1, "firstColumn": 1, "lastRow": 1, "lastColumn": 1,
                "properties": .object(["textColor": .object(["red": 0, "green": 0, "blue": 65535])]),
            ]
        ).value
    }

    @Test("A color the app converts between profiles is accepted within the tolerance, and the color read back is returned")
    func colorProfiles() async throws {
        let result = try await formatColor([.integer(7), .integer(114), .integer(65418)])
        #expect(result.objectValue?["format"]?.objectValue?["textColor"] == .object(["red": 7, "green": 114, "blue": 65418]))
        let farther = try? await formatColor([.integer(0), .integer(2500), .integer(65535 - 2500)])
        #expect(farther != nil)
        await #expect(throws: (any Error).self) { try await formatColor([.integer(0), .integer(2501), .integer(65535)]) }
    }

    @Test("The document a make answers with is the one that is returned, even when other documents appear at the same time")
    func createdDocumentFromReply() async throws {
        let connection = FakeNumbersConnection()
        let made = Counter(0)
        connection.react { event in
            if event.eventID == "crel" {
                _ = made.next()
                return .specifier(Specifier.application.element(NumbersTerms.document, 2))
            }
            if event.eventID == "getd", target(event) == "app.docu[*].ID  " {
                return .list(made.current == 0 ? [.text("OLD")] : [.text("OLD"), .text("NEW"), .text("REOPENED")])
            }
            if event.eventID == "getd", target(event) == "app.docu[2].ID  " { return .text("NEW") }
            if event.eventID == "getd", target(event) == "app.docu[id \"NEW\"].ID  " { return .text("NEW") }
            return nil
        }
        let result = try await storeOf(connection).perform(.createDocument, [:])
        #expect(result.value.objectValue?["id"] == .string("NEW"))
    }

    @Test("A table's size is read as numbers and a cell range reads back by name")
    func tableRecord() async throws {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "getd", name == "\(Fixtures.table).pnam" { return .text("Costs") }
            if event.eventID == "getd", name == "\(Fixtures.table).NmTr" { return .integer(12) }
            if event.eventID == "getd", name == "\(Fixtures.table).sipo" { return .list([.real(10), .real(20.4)]) }
            return nil
        }
        let store = storeOf(connection)
        let result = try await store.perform(.getTable, ["id": "DOC-1", "sheet": 1, "table": 1])
        #expect(result.value.objectValue?["name"] == .string("Costs"))
        #expect(result.value.objectValue?["rowCount"] == .int(12))
        #expect(result.value.objectValue?["position"] == .object(["x": .int(10), "y": .int(20)]))
    }

    @Test("A document that is gone is reported as not found")
    func documentGone() async {
        let connection = FakeNumbersConnection()
        connection.fail("get \(Fixtures.document).ID  ", EventFailure(number: -1728, message: nil))
        let store = storeOf(connection)
        let error = await thrown { _ = try await store.perform(.getDocument, ["id": "DOC-1"]) }
        #expect(error as? ToolError == .notFound(identifier: "DOC-1"))
    }

    @Test("An error in a reply reaches the tool as the event's own failure, so the tool can say what a timeout means for it")
    func replyError() async {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.fail("get \(Fixtures.document).pnam", EventFailure(number: -1743, message: "refused"))
        let store = storeOf(connection)
        let refused = await thrown { _ = try await store.perform(.getDocument, ["id": "DOC-1"]) }
        #expect(refused as? EventFailure == EventFailure(number: -1743, message: "refused"))
        #expect(ToolError(EventFailure(number: -1100, message: "no")).message == "Numbers did not carry out an Apple event (error -1100): no")
    }
}

@Suite("What a receipt says was changed")
struct ReceiptTests {

    private func tableConnection(rows start: Int) -> FakeNumbersConnection {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.answer("get \(Fixtures.document).pnam", .text("Budget"))
        connection.answer("get \(Fixtures.sheet).pnam", .text("Plan"))
        connection.answer("get \(Fixtures.table).pnam", .text("Costs"))
        let rows = Mutex(start)
        connection.react { event in
            let name = target(event)
            if event.eventID == "cnte", name == Fixtures.document || name == Fixtures.sheet { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.table {
                return event.parameter("kocl") == .type(NumbersTerms.row) ? .integer(rows.withLock { $0 }) : .integer(3)
            }
            if event.eventID == "ARaf" { rows.withLock { $0 += 1 }; return .missing }
            if event.eventID == "DLT " { rows.withLock { $0 -= 1 }; return .missing }
            if event.eventID == "getd", name.hasSuffix(".NMCv") {
                let range = name.split(separator: "\"").dropLast().last.flatMap { RangeAddress.parse(String($0)) }
                return .list((0..<(range?.cellCount ?? 1)).map { _ in .integer(7) })
            }
            return nil
        }
        return connection
    }

    private let request: [String: Value] = ["id": "DOC-1", "sheet": 1, "table": 1]

    @Test("Adding rows says how many and next to which row, and removing rows says which")
    func rows() async throws {
        let connection = tableConnection(rows: 5)
        let store = storeOf(connection)
        let added = try await store.perform(.addRows, request.merging(["row": 2, "side": "below", "count": 2]) { $1 })
        #expect(added.value.objectValue?["added"] == .int(2) && added.value.objectValue?["nextTo"] == .string("row 2"))
        #expect(added.value.objectValue?["side"] == .string("below") && added.value.objectValue?["rowCount"] == .int(7))
        let removed = try await store.perform(.removeRows, request.merging(["firstRow": 3, "lastRow": 4]) { $1 })
        #expect(removed.value.objectValue?["removed"] == .string("rows 3–4") && removed.value.objectValue?["rowCount"] == .int(5))
        #expect(removed.count == 2)
        #expect(removed.objects == [TouchedObject(name: "Budget / Plan / Costs: rows 3–4", identifier: "DOC-1 sheet 1 table 1 rows 3–4")])
    }

    @Test("A sort says which column, which direction and which rows, and a write and a format say which cells")
    func sortAndCells() async throws {
        let connection = tableConnection(rows: 5)
        let store = storeOf(connection)
        let sorted = try await store.perform(.sortTable, request.merging(["column": 2, "direction": "descending", "firstRow": 2, "lastRow": 5, "firstColumn": 1, "lastColumn": 3]) { $1 })
        #expect(sorted.value.objectValue?["by"] == .string("B") && sorted.value.objectValue?["direction"] == .string("descending"))
        #expect(sorted.value.objectValue?["rows"] == .string("rows 2–5"))
        let whole = try await store.perform(.sortTable, request.merging(["column": 1, "direction": "ascending"]) { $1 })
        #expect(whole.value.objectValue?["rows"] == .string("every row"))
        let written = try await store.perform(.writeRange, request.merging(["firstRow": 2, "firstColumn": 2, "values": .array([.array([.int(1)])]), "budget": 5]) { $1 })
        #expect(written.value.objectValue?["range"] == .string("B2"))
    }

    @Test("A sort without inRows on a table with header rows says to pass inRows, and one without header rows says nothing")
    func sortNote() async throws {
        let plain = try await storeOf(tableConnection(rows: 5)).perform(.sortTable, request.merging(["column": 1, "direction": "ascending"]) { $1 })
        #expect(plain.value.objectValue?["headerRows"] == nil)
        let connection = tableConnection(rows: 5)
        connection.answer("get \(Fixtures.table).NmHr", .integer(2))
        let headed = try await storeOf(connection).perform(.sortTable, request.merging(["column": 1, "direction": "ascending"]) { $1 })
        let note = try #require(headed.value.objectValue?["headerRows"]?.stringValue)
        #expect(note.contains("inRows from row 3"), "\(note)")
    }

    @Test("Updating a table refuses a lower rowCount or columnCount, names the tool that removes them and changes nothing")
    func updateNeverRemoves() async throws {
        for (key, tool) in [("rowCount", "numbers_delete_rows"), ("columnCount", "numbers_delete_columns")] {
            let connection = tableConnection(rows: 5)
            let error = await thrown { _ = try await storeOf(connection).perform(.updateTable, request.merging(["properties": .object([key: 1])]) { $1 }) }
            #expect((error as? ToolError)?.message.contains(tool) == true, "\(String(describing: error))")
            #expect(connection.events.allSatisfy { $0.eventID != "setd" })
        }
    }

    @Test("A range past the table says how rows and columns are counted")
    func rangeCounting() async {
        let error = await thrown { _ = try await storeOf(tableConnection(rows: 5)).perform(.readRange, request.merging(["firstRow": 1, "lastRow": 9, "firstColumn": 1, "lastColumn": 1, "limit": 10, "offset": 0, "properties": .array([.string("value")])]) { $1 }) }
        #expect((error as? ToolError)?.message.contains("header rows and columns included") == true, "\(String(describing: error))")
    }

    @Test("A table that was made but could not be read back says so, so that it is not made twice")
    func madeButUnread() async {
        let connection = FakeNumbersConnection()
        Fixtures.openDocument(connection)
        connection.answer("get \(Fixtures.document).pnam", .text("Budget"))
        connection.answer("get \(Fixtures.sheet).pnam", .text("Plan"))
        let made = Mutex(0)
        connection.react { event in
            let name = target(event)
            if event.eventID == "crel" { made.withLock { $0 += 1 }; return .missing }
            if event.eventID == "cnte", name == Fixtures.document { return .integer(1) }
            if event.eventID == "cnte", name == Fixtures.sheet { return .integer(made.withLock { $0 }) }
            if event.eventID == "getd", name.hasSuffix(".NmTr") { return .integer(9) }
            return nil
        }
        let error = await thrown { _ = try await storeOf(connection).perform(.createTable, ["id": "DOC-1", "sheet": 1, "properties": .object(["rowCount": 5])]) }
        #expect((error as? ToolError)?.message.contains("made table 1 of this sheet, so do not make it again") == true, "\(String(describing: error))")
    }
}

func thrown(_ body: () async throws -> Void) async -> (any Error)? {
    do {
        try await body()
        return nil
    } catch let stored as StoreFailure {
        return stored.error
    } catch {
        return error
    }
}
