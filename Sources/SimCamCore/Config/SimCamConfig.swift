import Foundation

public struct FrameConfig: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let fps: Int

    public init(width: Int = SimCamConfig.defaultWidth,
                height: Int = SimCamConfig.defaultHeight,
                fps: Int = SimCamConfig.defaultFPS) {
        self.width = max(16, min(8192, width))
        self.height = max(16, min(8192, height))
        self.fps = max(1, min(120, fps))
    }
}

public enum SimCamConfig {
    public static let appName = "SimCam"
    public static let bundleIdentifier = "net.oqzl.wh.simCam"
    public static let socketDirectory = "/private/tmp/net.oqzl.wh.simCam"
    public static let defaultWidth = 1280
    public static let defaultHeight = 720
    public static let defaultFPS = 30

    /// Returns a per-simulator AF_UNIX socket path guaranteed to stay well within macOS's
    /// 104-byte `sockaddr_un.sun_path` limit.
    public static func socketPath(forUDID udid: String, directory: String = socketDirectory) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let sanitized = udid.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        let token = sanitized.isEmpty ? "sim" : String(sanitized.prefix(36))
        return "\(directory)/\(token).sock"
    }
}
