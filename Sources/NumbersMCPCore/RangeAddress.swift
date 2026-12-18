import Foundation

public struct RangeAddress: Sendable, Equatable {
    public static let lastRow = 1_000_000
    public static let lastColumn = 1_000

    public let firstRow: Int
    public let firstColumn: Int
    public let lastRow: Int
    public let lastColumn: Int

    public var rowCount: Int { lastRow - firstRow + 1 }
    public var columnCount: Int { lastColumn - firstColumn + 1 }
    public var cellCount: Int { rowCount * columnCount }

    public var name: String {
        let first = Self.cellName(row: firstRow, column: firstColumn)
        let last = Self.cellName(row: lastRow, column: lastColumn)
        return first == last ? first : "\(first):\(last)"
    }

    public init(firstRow: Int, firstColumn: Int, lastRow: Int, lastColumn: Int) {
        self.firstRow = firstRow
        self.firstColumn = firstColumn
        self.lastRow = lastRow
        self.lastColumn = lastColumn
    }

    public static func columnLetters(_ column: Int) -> String {
        var remaining = column
        var letters = ""
        while remaining > 0 {
            remaining -= 1
            letters = String(UnicodeScalar(UInt8(65 + remaining % 26))) + letters
            remaining /= 26
        }
        return letters
    }

    public static func cellName(row: Int, column: Int) -> String {
        "\(columnLetters(column))\(row)"
    }

    private static func cell(_ text: Substring) -> (row: Int, column: Int)? {
        let letters = text.prefix { $0.isASCII && $0.isLetter }
        let digits = text.dropFirst(letters.count)
        guard !letters.isEmpty, letters.count <= 3, !digits.isEmpty,
            digits.allSatisfy({ $0.isASCII && $0.isNumber }), digits.count <= 7,
            let row = Int(digits), row >= 1, row <= lastRow
        else { return nil }
        var column = 0
        for letter in letters.uppercased().unicodeScalars {
            column = column * 26 + Int(letter.value) - 64
        }
        guard column <= lastColumn else { return nil }
        return (row, column)
    }

    public static func parse(_ text: String) -> RangeAddress? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2, let first = cell(parts[0]),
            let last = parts.count == 2 ? cell(parts[1]) : first
        else { return nil }
        return RangeAddress(
            firstRow: min(first.row, last.row), firstColumn: min(first.column, last.column),
            lastRow: max(first.row, last.row), lastColumn: max(first.column, last.column))
    }
}
