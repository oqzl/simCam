import Foundation

public struct SimDevice: Sendable, Equatable, Hashable, Identifiable {
    public let udid: String
    public let name: String
    public let runtime: String
    public let deviceTypeIdentifier: String?

    public var id: String { udid }

    public var displayTitle: String {
        runtime.isEmpty ? name : "\(name) (\(runtime))"
    }

    public init(udid: String, name: String, runtime: String, deviceTypeIdentifier: String? = nil) {
        self.udid = udid
        self.name = name
        self.runtime = runtime
        self.deviceTypeIdentifier = deviceTypeIdentifier
    }
}
