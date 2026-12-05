import Foundation

public enum CameraKind: String, Sendable, Equatable, Hashable {
    case continuity
    case builtIn
    case external

    public var sortRank: Int {
        switch self {
        case .continuity: return 0
        case .builtIn: return 1
        case .external: return 2
        }
    }

    public var label: String {
        switch self {
        case .continuity: return "Continuity"
        case .builtIn: return "Built-in"
        case .external: return "External"
        }
    }
}

public struct CameraDescriptor: Sendable, Equatable, Hashable, Identifiable {
    public let uniqueID: String
    public let localizedName: String
    public let kind: CameraKind

    public var id: String { uniqueID }

    public init(uniqueID: String, localizedName: String, kind: CameraKind) {
        self.uniqueID = uniqueID
        self.localizedName = localizedName
        self.kind = kind
    }
}
