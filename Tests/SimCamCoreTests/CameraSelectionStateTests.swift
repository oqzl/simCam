import XCTest
@testable import SimCamCore

final class CameraSelectionStateTests: XCTestCase {
    private let builtIn = CameraDescriptor(
        uniqueID: "macbook-builtin-01",
        localizedName: "FaceTime HD Camera",
        kind: .builtIn
    )
    private let continuityIPhone = CameraDescriptor(
        uniqueID: "iphone-continuity-99",
        localizedName: "iPhone 16 Pro Camera",
        kind: .continuity
    )

    func testDoesNotAutoSelectBuiltInCameraOnInitialReconcile() {
        var state = CameraSelectionState()
        let status = state.reconcile(availableDevices: [builtIn])

        XCTAssertEqual(status, .unselected)
        XCTAssertNil(state.selectedDeviceID)
        XCTAssertNil(state.activeDevice)
    }

    func testIPhoneDisconnectNeverFallsBackToBuiltInCamera() {
        var state = CameraSelectionState()
        state.select(continuityIPhone)
        XCTAssertEqual(state.status, .connected(continuityIPhone))

        // Continuity Camera iPhone disconnects while MacBook built-in camera remains available.
        let afterDisconnect = state.reconcile(availableDevices: [builtIn])
        XCTAssertEqual(
            afterDisconnect,
            .disconnected(
                deviceID: continuityIPhone.uniqueID,
                deviceName: continuityIPhone.localizedName,
                kind: .continuity
            )
        )
        XCTAssertEqual(state.selectedDeviceID, continuityIPhone.uniqueID)
        XCTAssertNil(state.activeDevice)

        // When the exact same iPhone reconnects, selection restores cleanly.
        let afterReconnect = state.reconcile(availableDevices: [builtIn, continuityIPhone])
        XCTAssertEqual(afterReconnect, .connected(continuityIPhone))
        XCTAssertEqual(state.activeDevice, continuityIPhone)
    }

    func testExplicitlySelectingBuiltInCameraSwitchesSelection() {
        var state = CameraSelectionState()
        state.select(continuityIPhone)
        _ = state.reconcile(availableDevices: [builtIn])
        XCTAssertNil(state.activeDevice)

        state.select(builtIn)
        XCTAssertEqual(state.status, .connected(builtIn))
        XCTAssertEqual(state.activeDevice, builtIn)
    }
}
