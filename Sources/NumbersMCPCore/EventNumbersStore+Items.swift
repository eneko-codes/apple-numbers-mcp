import Foundation

extension EventNumbersStore {

    static let itemClassOrder: [ItemClass] = [.shape, .textItem, .line, .image, .chart, .group, .movie, .audioClip]

    func itemClass(_ name: String?) throws -> ItemClass {
        guard let name, let itemClass = ItemClass(rawValue: name) else {
            throw ToolError.badArgument(name: "class", reason: "Numbers has no item class by that name.")
        }
        return itemClass
    }

    func readItem(_ item: Specifier, className: String, index: Int, keys: [String]) async throws -> [String: Value] {
        var record: [String: Value] = ["class": .string(className), "index": .int(index)]
        for key in keys {
            guard let definition = NumbersTerms.itemProperties.first(where: { $0.name == key }) else { continue }
            do {
                let reply = try await session.get(item.property(definition.code), asText: definition.isRichText)
                record[key] = json(reply, kind: definition.kind)
            } catch let failure as EventFailure where !failure.numbersIsLost {
                record[key] = .null
            }
        }
        return record
    }

    func existingItem(_ request: Request) async throws -> (
        handle: SheetHandle, item: Specifier, itemClass: ItemClass, index: Int, count: Int
    ) {
        let handle = try await sheetOf(request)
        let itemClass = try itemClass(request.string("class"))
        let count = try await session.count(itemClass.code, of: handle.specifier)
        let index = request.int("index")
        guard index >= 1, index <= count else { throw Self.outOfRange(itemClass.rawValue, index, count) }
        return (handle, handle.specifier.element(itemClass.code, index), itemClass, index, count)
    }

    func itemPlace(_ handle: SheetHandle, _ itemClass: ItemClass, _ index: Int) -> Place {
        Place(handle, detail: "\(itemClass.rawValue) \(index)")
    }

    func listItems(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let sheet = handle.specifier
        let classes = request.strings("classes")
        let keys = request.strings("properties")
        let offset = request.int("offset")
        let limit = request.int("limit")
        var total = 0
        var rows: [Value] = []
        var counts: [String: Value] = [:]
        for itemClass in Self.itemClassOrder where classes.contains(itemClass.rawValue) {
            let count = try await session.count(itemClass.code, of: sheet)
            counts[itemClass.rawValue] = .int(count)
            if count > 0 {
                for index in 1...count where total + index > offset && rows.count < limit {
                    rows.append(
                        .object(
                            try await readItem(
                                sheet.element(itemClass.code, index), className: itemClass.rawValue, index: index, keys: keys)))
                }
            }
            total += count
        }
        return done(
            .object(["total": .int(total), "counts": .object(counts), "items": .array(rows)]), Place(handle), request: request)
    }

    func getItem(_ request: Request) async throws -> StoreResult {
        let found = try await existingItem(request)
        return done(
            .object(
                try await readItem(
                    found.item, className: found.itemClass.rawValue, index: found.index, keys: request.strings("properties"))),
            itemPlace(found.handle, found.itemClass, found.index), request: request)
    }

    func itemAssignments(_ properties: [String: Value]) throws -> [(PropertyDefinition, EventValue)] {
        try properties.keys.sorted().map { key in
            guard let definition = NumbersTerms.itemProperties.first(where: { $0.name == key && $0.writable }),
                let value = encode(properties[key] ?? .null, as: definition.kind)
            else { throw ToolError.badArgument(name: key, reason: "The value for '\(key)' is not one Numbers accepts.") }
            return (definition, value)
        }
    }

    func verifyItem(_ item: Specifier, className: String, _ properties: [String: Value]) async throws {
        let record = try await readItem(item, className: className, index: 0, keys: Array(properties.keys))
        let differing = properties.filter { key, value in
            NumbersTerms.itemProperties.contains { $0.name == key } && !Self.same(value, record[key] ?? .null)
        }.keys.sorted()
        guard differing.isEmpty else { throw Self.difference(differing) }
    }

    func createItem(_ request: Request) async throws -> StoreResult {
        let handle = try await sheetOf(request)
        let sheet = handle.specifier
        let itemClass = try itemClass(request.string("class"))
        let properties = request.object("properties")
        var creation: [String: Value] = [:]
        for key in ["position", "width", "height", "rotation", "opacity"] where properties[key] != nil {
            creation[key] = properties[key]
        }
        var fields = try itemAssignments(creation).map { RecordField($0.0.code, $0.1) }
        if let file = request.string("file"), !file.isEmpty {
            fields.append(RecordField(NumbersTerms.imageFile.code, .file(file)))
        }
        let count = try await makeCounted(itemClass.code, in: sheet, things: "items of that class", properties: fields)
        let created = sheet.element(itemClass.code, count)
        let remaining = properties.filter { creation[$0.key] == nil }
        if !remaining.isEmpty {
            for (definition, value) in try itemAssignments(remaining) {
                try await session.set(created.property(definition.code), to: value)
            }
        }
        if !properties.isEmpty {
            do {
                try await verifyItem(created, className: itemClass.rawValue, properties)
            } catch let failure as ToolError {
                throw ToolError.numbersFailure(
                    "Numbers made \(itemClass.rawValue) \(count) on this sheet, so do not make it again, but \(failure.message)")
            }
        }
        return done(
            .object(
                try await readItem(created, className: itemClass.rawValue, index: count, keys: request.strings("readProperties"))),
            itemPlace(handle, itemClass, count), request: request)
    }

    func updateItem(_ request: Request) async throws -> StoreResult {
        let found = try await existingItem(request)
        let properties = request.object("properties")
        for (definition, value) in try itemAssignments(properties) {
            try await session.set(found.item.property(definition.code), to: value)
        }
        try await verifyItem(found.item, className: found.itemClass.rawValue, properties)
        return done(
            .object(
                try await readItem(
                    found.item, className: found.itemClass.rawValue, index: found.index, keys: request.strings("readProperties"))),
            itemPlace(found.handle, found.itemClass, found.index), request: request)
    }

    func deleteItem(_ request: Request) async throws -> StoreResult {
        let found = try await existingItem(request)
        let record = try await readItem(
            found.item, className: found.itemClass.rawValue, index: found.index, keys: ["position", "width", "height"])
        try await session.delete(found.item)
        guard try await session.count(found.itemClass.code, of: found.handle.specifier) == found.count - 1 else {
            throw ToolError.numbersFailure("Numbers accepted the command but the item is still there.")
        }
        return done(.object(record), itemPlace(found.handle, found.itemClass, found.index), request: request)
    }
}
