import Foundation

public enum CameraAuthorizationState: Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
}

/// The five user-facing bridge states defined in the SimCam design specification.
public enum BridgeStatus: Sendable, Equatable {
    case disconnected
    case waitingForConnection(simulatorName: String, inputName: String)
    case streaming(simulatorName: String, inputName: String)
    case cameraNotFound(cameraName: String)
    case cameraPermissionRequired

    public var displayText: String {
        switch self {
        case .disconnected:
            return "未接続"
        case let .waitingForConnection(simulatorName, inputName):
            return "接続待ち（\(inputName) → \(simulatorName)）"
        case let .streaming(simulatorName, inputName):
            return "映像配信中（\(inputName) → \(simulatorName)）"
        case let .cameraNotFound(cameraName):
            return "カメラが見つかりません（\(cameraName)）"
        case .cameraPermissionRequired:
            return "カメラへのアクセスが必要です"
        }
    }

    public var symbolName: String {
        switch self {
        case .disconnected, .waitingForConnection:
            return "video"
        case .streaming:
            return "video.fill"
        case .cameraNotFound, .cameraPermissionRequired:
            return "video.slash"
        }
    }

    public var isConnected: Bool {
        switch self {
        case .waitingForConnection, .streaming:
            return true
        case .disconnected, .cameraNotFound, .cameraPermissionRequired:
            return false
        }
    }

    public static func resolve(
        isFixtureMode: Bool,
        hasValidFixture: Bool,
        cameraAuthorization: CameraAuthorizationState,
        cameraStatus: CameraConnectionStatus,
        connectedSimulatorName: String?,
        activeClientCount: Int
    ) -> BridgeStatus {
        if isFixtureMode {
            guard hasValidFixture else {
                return .cameraNotFound(cameraName: "診断用固定画像")
            }
            guard let simName = connectedSimulatorName else {
                return .disconnected
            }
            if activeClientCount > 0 {
                return .streaming(simulatorName: simName, inputName: "診断用固定画像")
            }
            return .waitingForConnection(simulatorName: simName, inputName: "診断用固定画像")
        }

        if cameraAuthorization == .denied {
            return .cameraPermissionRequired
        }

        if case let .disconnected(_, deviceName, _) = cameraStatus {
            return .cameraNotFound(cameraName: deviceName)
        }

        guard let simName = connectedSimulatorName else {
            return .disconnected
        }

        let inputName: String
        switch cameraStatus {
        case let .connected(camera):
            inputName = camera.localizedName
        case .unselected:
            return .cameraNotFound(cameraName: "未選択")
        case let .disconnected(_, deviceName, _):
            return .cameraNotFound(cameraName: deviceName)
        }

        if activeClientCount > 0 {
            return .streaming(simulatorName: simName, inputName: inputName)
        }
        return .waitingForConnection(simulatorName: simName, inputName: inputName)
    }
}
