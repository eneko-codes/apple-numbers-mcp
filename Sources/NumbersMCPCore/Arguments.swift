import Foundation

public final class Arguments {
    private let values: [String: Value]

    public private(set) var notices: [String] = []

    private let access: AccessFolders

    public init(_ values: [String: Value]?, access: AccessFolders = AccessFolders()) {
        self.values = values ?? [:]
        self.access = access
    }

    public func has(_ name: String) -> Bool { given(name) != nil }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    private func text(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        return text
    }

    public func requiredString(_ name: String) throws -> String {
        guard let raw = try text(name) else { throw ToolError.missingArgument(name) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError.badArgument(name: name, reason: "it is empty") }
        return trimmed
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = try text(name) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func verbatimString(_ name: String) throws -> String? {
        try text(name)
    }

    public func path(_ name: String, forNewFile: Bool = false) throws -> String? {
        guard let raw = try optionalString(name) else { return nil }
        let expanded = UserHome.expandingTilde(in: raw)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: name, reason: "an absolute path was expected, got \"\(ToolStandard.echo(raw))\"")
        }
        let folders = forNewFile ? [access.downloads] : access.readable
        do {
            return try FinderAlias.following(expanded, includingLast: !forNewFile) { original in
                FinderAlias.processCanRead(original) && folders.contains { access.holds(original, in: $0) }
            }
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    public func requiredPath(_ name: String, forNewFile: Bool = false) throws -> String {
        guard let path = try path(name, forNewFile: forNewFile) else { throw ToolError.missingArgument(name) }
        return path
    }

    public func bool(_ name: String, default fallback: Bool = false) throws -> Bool {
        guard let raw = given(name) else { return fallback }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    public func optionalBool(_ name: String) throws -> Bool? {
        guard has(name) else { return nil }
        return try bool(name)
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let raw = given(name) else { return fallback }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: Configuration.offsetRange)
        )
    }

    public func strictInt(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        guard range.contains(number) else {
            throw ToolError.badArgument(
                name: name, reason: "\(number) is outside \(range.lowerBound)–\(range.upperBound)")
        }
        return number
    }

    public func quantity(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func requiredInt(_ name: String, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try strictInt(name, in: range) else { throw ToolError.missingArgument(name) }
        return number
    }

    public func column(_ name: String) throws -> Int {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        if raw.intValue != nil, raw.stringValue == nil {
            return try requiredInt(name, in: Configuration.tableColumns)
        }
        if let letters = raw.stringValue?.trimmingCharacters(in: .whitespaces),
            !letters.isEmpty, letters.count <= 3, letters.allSatisfy({ $0.isASCII && $0.isLetter }),
            let address = RangeAddress.parse(letters + "1")
        {
            return address.firstColumn
        }
        throw ToolError.badArgument(
            name: name,
            reason: "a column letter such as \"B\" or a column number from 1 to \(Configuration.tableColumns.upperBound) was expected, counted from the table's first column, header columns included")
    }

    public func index(_ name: String) throws -> Int {
        try requiredInt(name, in: 1...10_000_000)
    }

    public func sizeValue(_ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.doubleValue else {
            throw ToolError.badArgument(name: name, reason: "a number was expected")
        }
        let used = Swift.min(Swift.max(number, range.lowerBound), range.upperBound)
        if used != number {
            notices.append(Notice.adjusted(argument: name, asked: number, range: range, used: used))
        }
        return used
    }

    public func choice(_ name: String, among options: [String]) throws -> String? {
        guard let raw = try optionalString(name) else { return nil }
        guard options.contains(raw) else {
            throw ToolError.badArgument(
                name: name,
                reason: "expected one of \(options.joined(separator: ", ")), got \"\(ToolStandard.echo(raw))\"")
        }
        return raw
    }

    public func requiredChoice(_ name: String, among options: [String]) throws -> String {
        guard let choice = try choice(name, among: options) else { throw ToolError.missingArgument(name) }
        return choice
    }

    public func choices(_ name: String, among options: [String]) throws -> [String]? {
        guard let raw = given(name) else { return nil }
        guard let entries = raw.arrayValue, !entries.isEmpty else {
            throw ToolError.badArgument(name: name, reason: "a non-empty array was expected; leave it out for the default")
        }
        var chosen: [String] = []
        for entry in entries {
            guard let option = entry.stringValue, options.contains(option) else {
                throw ToolError.badArgument(
                    name: name, reason: "every entry must be one of \(options.joined(separator: ", "))")
            }
            if !chosen.contains(option) { chosen.append(option) }
        }
        return chosen
    }

    public func range(_ name: String) throws -> RangeAddress {
        let raw = try requiredString(name)
        guard let address = RangeAddress.parse(raw) else {
            throw ToolError.badArgument(
                name: name,
                reason: "\"\(ToolStandard.echo(raw))\" is not a cell or a range such as B2 or A1:C9. "
                    + "Columns run A to \(RangeAddress.columnLetters(RangeAddress.lastColumn)) and rows 1 to \(RangeAddress.lastRow).")
        }
        return address
    }

    public func point(_ name: String) throws -> Value? {
        guard let raw = given(name) else { return nil }
        guard let fields = raw.objectValue, Set(fields.keys) == ["x", "y"],
            let x = fields["x"]?.intValue, let y = fields["y"]?.intValue
        else {
            throw ToolError.badArgument(
                name: name,
                reason: "an object {\"x\": whole number, \"y\": whole number} within "
                    + "\(Configuration.itemCoordinate.lowerBound)–\(Configuration.itemCoordinate.upperBound) was expected")
        }
        return .object([
            "x": .int(ToolStandard.clamp(x, to: Configuration.itemCoordinate, argument: "\(name).x", notices: &notices)),
            "y": .int(ToolStandard.clamp(y, to: Configuration.itemCoordinate, argument: "\(name).y", notices: &notices)),
        ])
    }

    public func rawObject(_ name: String) throws -> [String: Value] {
        guard let raw = given(name), let fields = raw.objectValue else {
            throw ToolError.badArgument(name: name, reason: "an object was expected")
        }
        return fields
    }

    public func color(_ name: String) throws -> Value? {
        guard let raw = given(name) else { return nil }
        guard let fields = raw.objectValue, Set(fields.keys) == ["red", "green", "blue"],
            let red = fields["red"]?.intValue, let green = fields["green"]?.intValue,
            let blue = fields["blue"]?.intValue,
            [red, green, blue].allSatisfy({ (0...65535).contains($0) })
        else {
            throw ToolError.badArgument(
                name: name,
                reason: "an object {\"red\", \"green\", \"blue\"} of whole numbers from 0 to 65535 was expected")
        }
        return .object(["red": .int(red), "green": .int(green), "blue": .int(blue)])
    }

    public func rows(_ name: String) throws -> [[Value]] {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        guard let lines = raw.arrayValue, !lines.isEmpty else {
            throw ToolError.badArgument(name: name, reason: "a non-empty array of rows was expected")
        }
        let rows = try lines.enumerated().map { index, line -> [Value] in
            guard let cells = line.arrayValue, !cells.isEmpty else {
                throw ToolError.badArgument(name: name, reason: "row \(index + 1) is not a non-empty array")
            }
            return cells
        }
        guard Set(rows.map(\.count)).count == 1 else {
            throw ToolError.badArgument(name: name, reason: "every row must hold the same number of cells")
        }
        return rows
    }
}
