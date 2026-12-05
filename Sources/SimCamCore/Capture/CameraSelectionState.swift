import Foundation

public enum CameraConnectionStatus: Sendable, Equatable {
    case unselected
    case connected(CameraDescriptor)
    case disconnected(deviceID: String, deviceName: String, kind: CameraKind)
}

/// Pure state machine for explicit camera selection with strict no-fallback semantics.
///
/// When the selected camera (such as a Continuity Camera iPhone) disappears from the
/// available device list, this state transitions to `.disconnected` and **never**
/// switches to a built-in Mac camera automatically.
public struct CameraSelectionState: Sendable, Equatable {
    public private(set) var selectedDeviceID: String?
    public private(set) var selectedDeviceName: String?
    public private(set) var selectedKind: CameraKind?
    public private(set) var status: CameraConnectionStatus = .unselected

    public init() {}

    public init(savedDeviceID: String, savedDeviceName: String, savedKind: CameraKind = .continuity) {
        self.selectedDeviceID = savedDeviceID
        self.selectedDeviceName = savedDeviceName
        self.selectedKind = savedKind
        self.status = .disconnected(deviceID: savedDeviceID, deviceName: savedDeviceName, kind: savedKind)
    }

    public var activeDevice: CameraDescriptor? {
        if case let .connected(device) = status {
            return device
        }
        return nil
    }

    public mutating func select(_ device: CameraDescriptor) {
        selectedDeviceID = device.uniqueID
        selectedDeviceName = device.localizedName
        selectedKind = device.kind
        status = .connected(device)
    }

    public mutating func clearSelection() {
        selectedDeviceID = nil
        selectedDeviceName = nil
        selectedKind = nil
        status = .unselected
    }

    /// Reconciles the current explicit selection against the latest discovered devices.
    /// Returns the updated `CameraConnectionStatus`.
    @discardableResult
    public mutating func reconcile(availableDevices: [CameraDescriptor]) -> CameraConnectionStatus {
        guard let targetID = selectedDeviceID else {
            status = .unselected
            return status
        }

        if let matched = availableDevices.first(where: { $0.uniqueID == targetID }) {
            selectedDeviceName = matched.localizedName
            selectedKind = matched.kind
            status = .connected(matched)
            return status
        }

        // Explicitly do NOT fall back to any other camera (e.g. built-in MacBook camera).
        let name = selectedDeviceName ?? targetID
        let kind = selectedKind ?? .external
        status = .disconnected(deviceID: targetID, deviceName: name, kind: kind)
        return status
    }
}
