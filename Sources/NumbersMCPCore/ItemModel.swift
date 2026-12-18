import Foundation

public enum ItemClass: String, Sendable, CaseIterable {
    case shape
    case textItem = "text item"
    case line
    case image
    case chart
    case group
    case movie
    case audioClip = "audio clip"

    static let frame = ["position", "width", "height"]

    public var readable: [String] {
        switch self {
        case .shape, .textItem:
            return Self.frame + [
                "locked", "rotation", "opacity", "reflectionShowing", "reflectionValue", "objectText",
                "backgroundFillType",
            ]
        case .line:
            return Self.frame + [
                "locked", "startPoint", "endPoint", "rotation", "reflectionShowing", "reflectionValue",
            ]
        case .image:
            return Self.frame + [
                "locked", "description", "file", "fileName", "opacity", "reflectionShowing",
                "reflectionValue", "rotation",
            ]
        case .chart:
            return Self.frame + ["locked"]
        case .group:
            return Self.frame + ["rotation"]
        case .movie:
            return Self.frame + [
                "locked", "fileName", "movieVolume", "opacity", "reflectionShowing", "reflectionValue",
                "repetitionMethod", "rotation",
            ]
        case .audioClip:
            return Self.frame + ["locked", "fileName", "clipVolume", "repetitionMethod"]
        }
    }

    public var writable: [String] {
        readable.filter { $0 != "backgroundFillType" && $0 != "file" }
    }

    public static let creatable: [ItemClass] = [.shape, .textItem, .line, .image, .chart]
}
