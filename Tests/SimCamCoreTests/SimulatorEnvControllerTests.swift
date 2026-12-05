import os
import XCTest
@testable import SimCamCore

final class SimulatorEnvControllerTests: XCTestCase {
    private final class MockProcessRunner: ProcessRunning {
        struct Invocation: Equatable, Sendable {
            let executablePath: String
            let arguments: [String]
        }

        private let state = OSAllocatedUnfairLock(initialState: ([Invocation](), [String: Int32]()))

        func failWhenArgumentContains(_ token: String, exitCode: Int32 = 1) {
            state.withLock { $0.1[token] = exitCode }
        }

        var invocations: [Invocation] {
            state.withLock { $0.0 }
        }

        func run(_ executablePath: String, arguments: [String]) async throws -> ProcessOutput {
            try runSync(executablePath, arguments: arguments)
        }

        func runSync(_ executablePath: String, arguments: [String]) throws -> ProcessOutput {
            let exitCode = state.withLock { pair -> Int32 in
                pair.0.append(Invocation(executablePath: executablePath, arguments: arguments))
                for (token, code) in pair.1 where arguments.contains(token) {
                    return code
                }
                return 0
            }
            return ProcessOutput(exitCode: exitCode)
        }
    }

    func testConnectSetsAllFiveEnvVarsAndDisconnectUnsetsThem() async throws {
        let runner = MockProcessRunner()
        let controller = SimulatorEnvController(runner: runner)

        try await controller.connect(
            udid: "UDID-A",
            dylibPath: "/Applications/SimCam.app/Contents/Resources/libFaux.dylib",
            socketPath: "/private/tmp/net.oqzl.wh.simCam/UDID-A.sock",
            frameConfig: FrameConfig(width: 1280, height: 720, fps: 30)
        )

        XCTAssertEqual(controller.connectedUDID, "UDID-A")
        XCTAssertEqual(
            runner.invocations.map(\.arguments),
            [
                ["simctl", "spawn", "UDID-A", "launchctl", "setenv", "DYLD_INSERT_LIBRARIES", "/Applications/SimCam.app/Contents/Resources/libFaux.dylib"],
                ["simctl", "spawn", "UDID-A", "launchctl", "setenv", "FAUXCAM_SOCKET", "/private/tmp/net.oqzl.wh.simCam/UDID-A.sock"],
                ["simctl", "spawn", "UDID-A", "launchctl", "setenv", "FAUXCAM_WIDTH", "1280"],
                ["simctl", "spawn", "UDID-A", "launchctl", "setenv", "FAUXCAM_HEIGHT", "720"],
                ["simctl", "spawn", "UDID-A", "launchctl", "setenv", "FAUXCAM_FPS", "30"],
            ]
        )

        await controller.disconnect()
        XCTAssertNil(controller.connectedUDID)
        XCTAssertEqual(
            runner.invocations.suffix(5).map(\.arguments),
            [
                ["simctl", "spawn", "UDID-A", "launchctl", "unsetenv", "DYLD_INSERT_LIBRARIES"],
                ["simctl", "spawn", "UDID-A", "launchctl", "unsetenv", "FAUXCAM_SOCKET"],
                ["simctl", "spawn", "UDID-A", "launchctl", "unsetenv", "FAUXCAM_WIDTH"],
                ["simctl", "spawn", "UDID-A", "launchctl", "unsetenv", "FAUXCAM_HEIGHT"],
                ["simctl", "spawn", "UDID-A", "launchctl", "unsetenv", "FAUXCAM_FPS"],
            ]
        )
    }

    func testSwitchingSimulatorsUnsetsPreviousBeforeSettingNew() async throws {
        let runner = MockProcessRunner()
        let controller = SimulatorEnvController(runner: runner)

        try await controller.connect(
            udid: "UDID-A",
            dylibPath: "/tmp/libFaux.dylib",
            socketPath: "/tmp/a.sock"
        )
        try await controller.connect(
            udid: "UDID-B",
            dylibPath: "/tmp/libFaux.dylib",
            socketPath: "/tmp/b.sock"
        )

        XCTAssertEqual(controller.connectedUDID, "UDID-B")
        let allArgs = runner.invocations.map(\.arguments)
        XCTAssertEqual(allArgs.count, 15)
        // First 5: setenv on A; next 5: unsetenv on A; last 5: setenv on B
        XCTAssertTrue(allArgs[0..<5].allSatisfy { $0[2] == "UDID-A" && $0[4] == "setenv" })
        XCTAssertTrue(allArgs[5..<10].allSatisfy { $0[2] == "UDID-A" && $0[4] == "unsetenv" })
        XCTAssertTrue(allArgs[10..<15].allSatisfy { $0[2] == "UDID-B" && $0[4] == "setenv" })

        controller.disconnectSync()
        XCTAssertNil(controller.connectedUDID)
        XCTAssertTrue(runner.invocations.suffix(5).allSatisfy { $0.arguments[2] == "UDID-B" && $0.arguments[4] == "unsetenv" })
    }

    func testPartialSetenvFailureRollsBackAllKeys() async {
        let runner = MockProcessRunner()
        runner.failWhenArgumentContains("FAUXCAM_WIDTH", exitCode: 42)
        let controller = SimulatorEnvController(runner: runner)

        do {
            try await controller.connect(
                udid: "UDID-FAIL",
                dylibPath: "/tmp/libFaux.dylib",
                socketPath: "/tmp/fail.sock"
            )
            XCTFail("Expected setenv failure")
        } catch let error as SimulatorEnvError {
            XCTAssertEqual(error, .setenvFailed(key: "FAUXCAM_WIDTH", exitCode: 42))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertNil(controller.connectedUDID)
        let unsetCalls = runner.invocations.filter { $0.arguments.contains("unsetenv") }
        XCTAssertEqual(unsetCalls.count, 5)
    }
}
