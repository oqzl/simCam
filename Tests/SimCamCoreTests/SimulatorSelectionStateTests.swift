import XCTest
@testable import SimCamCore

final class SimulatorSelectionStateTests: XCTestCase {
    private let simA = SimDevice(udid: "UDID-A", name: "iPhone 16 Pro", runtime: "iOS 18.2")
    private let simB = SimDevice(udid: "UDID-B", name: "iPhone 16", runtime: "iOS 18.2")

    func testRememberedSimulatorRestoresWhenBootedAndNeverSwitchesAutomatically() {
        var state = SimulatorSelectionState(
            savedUDID: simA.udid,
            savedName: simA.name,
            savedRuntime: simA.runtime
        )

        // Only simB is booted: must stay unavailable for simA, never switch to simB.
        let missingStatus = state.reconcile(bootedDevices: [simB])
        XCTAssertEqual(missingStatus, .unavailable(udid: simA.udid, name: simA.name, runtime: simA.runtime))
        XCTAssertNil(state.availableDevice)

        // When simA boots, it becomes available automatically.
        let availableStatus = state.reconcile(bootedDevices: [simB, simA])
        XCTAssertEqual(availableStatus, .available(simA))
        XCTAssertEqual(state.availableDevice, simA)
    }

    func testExplicitSelectionUpdatesTarget() {
        var state = SimulatorSelectionState()
        XCTAssertEqual(state.reconcile(bootedDevices: [simA]), .unselected)

        state.select(simB)
        XCTAssertEqual(state.status, .available(simB))
        XCTAssertEqual(state.selectedUDID, simB.udid)
    }
}
