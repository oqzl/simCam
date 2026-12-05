import XCTest
@testable import SimCamCore

final class BridgeStatusTests: XCTestCase {
    private let iPhone = CameraDescriptor(
        uniqueID: "iphone-1",
        localizedName: "iPhone 16 Pro",
        kind: .continuity
    )

    func testResolvesAllFiveDesignSpecStates() {
        // 1. 未接続
        let idle = BridgeStatus.resolve(
            isFixtureMode: false,
            hasValidFixture: false,
            cameraAuthorization: .authorized,
            cameraStatus: .connected(iPhone),
            connectedSimulatorName: nil,
            activeClientCount: 0
        )
        XCTAssertEqual(idle, .disconnected)
        XCTAssertEqual(idle.displayText, "未接続")

        // 2. 接続待ち
        let waiting = BridgeStatus.resolve(
            isFixtureMode: false,
            hasValidFixture: false,
            cameraAuthorization: .authorized,
            cameraStatus: .connected(iPhone),
            connectedSimulatorName: "iPhone 16 Pro",
            activeClientCount: 0
        )
        XCTAssertEqual(waiting, .waitingForConnection(simulatorName: "iPhone 16 Pro", inputName: "iPhone 16 Pro"))
        XCTAssertTrue(waiting.displayText.hasPrefix("接続待ち"))

        // 3. 映像配信中（入力名確認可）
        let streaming = BridgeStatus.resolve(
            isFixtureMode: false,
            hasValidFixture: false,
            cameraAuthorization: .authorized,
            cameraStatus: .connected(iPhone),
            connectedSimulatorName: "iPhone 16 Pro",
            activeClientCount: 1
        )
        XCTAssertEqual(streaming, .streaming(simulatorName: "iPhone 16 Pro", inputName: "iPhone 16 Pro"))
        XCTAssertTrue(streaming.displayText.hasPrefix("映像配信中"))
        XCTAssertTrue(streaming.displayText.contains("iPhone 16 Pro"))
        XCTAssertEqual(streaming.symbolName, "video.fill")

        // 4. カメラが見つかりません
        let missing = BridgeStatus.resolve(
            isFixtureMode: false,
            hasValidFixture: false,
            cameraAuthorization: .authorized,
            cameraStatus: .disconnected(deviceID: iPhone.uniqueID, deviceName: iPhone.localizedName, kind: .continuity),
            connectedSimulatorName: "iPhone 16 Pro",
            activeClientCount: 1
        )
        XCTAssertEqual(missing, .cameraNotFound(cameraName: "iPhone 16 Pro"))
        XCTAssertTrue(missing.displayText.hasPrefix("カメラが見つかりません"))
        XCTAssertEqual(missing.symbolName, "video.slash")

        // 5. カメラへのアクセスが必要です
        let denied = BridgeStatus.resolve(
            isFixtureMode: false,
            hasValidFixture: false,
            cameraAuthorization: .denied,
            cameraStatus: .connected(iPhone),
            connectedSimulatorName: nil,
            activeClientCount: 0
        )
        XCTAssertEqual(denied, .cameraPermissionRequired)
        XCTAssertEqual(denied.displayText, "カメラへのアクセスが必要です")
        XCTAssertEqual(denied.symbolName, "video.slash")
    }

    func testFixtureModeIgnoresCameraAuthorization() {
        let streaming = BridgeStatus.resolve(
            isFixtureMode: true,
            hasValidFixture: true,
            cameraAuthorization: .denied,
            cameraStatus: .unselected,
            connectedSimulatorName: "iPhone 16",
            activeClientCount: 1
        )
        XCTAssertEqual(streaming, .streaming(simulatorName: "iPhone 16", inputName: "診断用固定画像"))
    }
}
