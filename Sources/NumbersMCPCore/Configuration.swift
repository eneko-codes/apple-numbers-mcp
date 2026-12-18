import Foundation

public enum Configuration {
    public static let callTimeout = Duration.seconds(120)
    public static let openWait = Duration.seconds(45)
    public static let cellBudgetSeconds = 60

    public static let offsetRange = 0...10_000_000
    public static let listLimitRange = 1...100
    public static let defaultListLimit = 25
    public static let sheetLimitRange = 1...50
    public static let defaultSheetLimit = 20

    public static let rowLimitRange = 1...200
    public static let defaultRowLimit = 50
    public static let maximumCellsPerRead = 2_000
    public static let maximumCellsPerWrite = 500
    public static let maximumColumnsPerCall = 100
    public static let maximumTextPerWrite = 100_000
    public static let maximumLinesPerCall = 100
    public static let maximumRowsToAdd = 50

    public static let tableRows = 1...1_000_000
    public static let tableColumns = 1...1_000
    public static let headerOrFooterCount = 0...5
    public static let itemCoordinate = -100_000...100_000
    public static let itemExtent = 1...100_000
    public static let percentage = 0...100
    public static let rotation = 0...359
    public static let colorProfileTolerance = 2500
}
