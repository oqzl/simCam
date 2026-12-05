import Foundation

public enum SimulatorAvailabilityStatus: Sendable, Equatable {
    case unselected
    case available(SimDevice)
    case unavailable(udid: String, name: String, runtime: String)
}

/// Pure state machine remembering the user's chosen target iPhone Simulator across launches
/// and reconciling it against currently booted simulators without switching targets automatically.
public struct SimulatorSelectionState: Sendable, Equatable {
    public private(set) var selectedUDID: String?
    public private(set) var selectedName: String?
    public private(set) var selectedRuntime: String?
    public private(set) var status: SimulatorAvailabilityStatus = .unselected

    public init() {}

    public init(savedUDID: String, savedName: String, savedRuntime: String) {
        self.selectedUDID = savedUDID
        self.selectedName = savedName
        self.selectedRuntime = savedRuntime
        self.status = .unavailable(udid: savedUDID, name: savedName, runtime: savedRuntime)
    }

    public var availableDevice: SimDevice? {
        if case let .available(device) = status {
            return device
        }
        return nil
    }

    public mutating func select(_ device: SimDevice) {
        selectedUDID = device.udid
        selectedName = device.name
        selectedRuntime = device.runtime
        status = .available(device)
    }

    public mutating func clearSelection() {
        selectedUDID = nil
        selectedName = nil
        selectedRuntime = nil
        status = .unselected
    }

    @discardableResult
    public mutating func reconcile(bootedDevices: [SimDevice]) -> SimulatorAvailabilityStatus {
        guard let targetUDID = selectedUDID else {
            status = .unselected
            return status
        }

        if let matched = bootedDevices.first(where: { $0.udid == targetUDID }) {
            selectedName = matched.name
            selectedRuntime = matched.runtime
            status = .available(matched)
            return status
        }

        let name = selectedName ?? targetUDID
        let runtime = selectedRuntime ?? ""
        status = .unavailable(udid: targetUDID, name: name, runtime: runtime)
        return status
    }
}
