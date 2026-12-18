import Foundation

struct DocumentHandle: Sendable {
    let specifier: Specifier
    let identifier: String
    let name: String

    var value: Value { ["id": .string(identifier), "name": .string(name)] }
    var objectName: String { name.isEmpty ? "(unnamed document)" : name }

    static func sameName(_ first: String, _ second: String) -> Bool {
        func folded(_ text: String) -> String {
            let plain = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return plain.hasSuffix(".numbers") ? String(plain.dropLast(8)).trimmingCharacters(in: .whitespaces) : plain
        }
        return folded(first) == folded(second)
    }
}

struct SheetHandle: Sendable {
    let document: DocumentHandle
    let specifier: Specifier
    let number: Int
    let name: String
}

struct TableHandle: Sendable {
    let sheet: SheetHandle
    let specifier: Specifier
    let number: Int
    let name: String
}

func sameName(_ first: String, _ second: String) -> Bool {
    first.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        == second.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

struct Place: Sendable {
    let document: DocumentHandle
    var sheet: (number: Int, name: String)?
    var table: (number: Int, name: String)?
    var detail: String?

    init(_ document: DocumentHandle) {
        self.document = document
    }

    init(_ sheet: SheetHandle, detail: String? = nil) {
        self.document = sheet.document
        self.sheet = (sheet.number, sheet.name)
        self.detail = detail
    }

    init(_ table: TableHandle, detail: String? = nil) {
        self.document = table.sheet.document
        self.sheet = (table.sheet.number, table.sheet.name)
        self.table = (table.number, table.name)
        self.detail = detail
    }

    var fields: [String: Value] {
        var named: [String: Value] = ["document": document.value]
        if let sheet { named["sheet"] = ["number": .int(sheet.number), "name": .string(sheet.name)] }
        if let table { named["table"] = ["number": .int(table.number), "name": .string(table.name)] }
        return named
    }

    var touched: TouchedObject {
        var names = [document.objectName]
        var identifier = document.identifier
        if let sheet {
            names.append(sheet.name.isEmpty ? "sheet \(sheet.number)" : sheet.name)
            identifier += " sheet \(sheet.number)"
        }
        if let table {
            names.append(table.name.isEmpty ? "table \(table.number)" : table.name)
            identifier += " table \(table.number)"
        }
        var name = names.joined(separator: " / ")
        if let detail {
            name += ": \(detail)"
            identifier += " \(detail)"
        }
        return TouchedObject(name: name, identifier: identifier)
    }
}

extension EventNumbersStore {

    func done(_ value: Value, _ place: Place, request: Request, includeDocument: Bool = true, count: Int? = nil) -> StoreResult {
        var shown = value
        if case .object(var fields) = value {
            for (key, decoration) in place.fields where includeDocument || key != "document" {
                fields[key] = decoration
            }
            shown = .object(fields)
        }
        let touched = place.touched
        request.trace.note(touched)
        return StoreResult(shown, objects: [touched], count: count)
    }

    func done(_ value: Value, objects: [TouchedObject], count: Int? = nil) -> StoreResult {
        StoreResult(value, objects: objects, count: count)
    }
}
