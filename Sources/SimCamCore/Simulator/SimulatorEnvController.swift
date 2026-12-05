import Foundation
import os

public enum SimulatorEnvError: Error, Equatable, CustomStringConvertible {
    case setenvFailed(key: String, exitCode: Int32)

    public var description: String {
        switch self {
        case let .setenvFailed(key, exitCode):
            return "Failed to set simulator launchctl env \(key) (exit code \(exitCode))."
        }
    }
}

/// Manages `xcrun simctl spawn <udid> launchctl setenv/unsetenv` for a single selected iPhone Simulator.
public final class SimulatorEnvController: Sendable {
    public static let dyldKey = "DYLD_INSERT_LIBRARIES"
    public static let socketKey = "FAUXCAM_SOCKET"
    public static let widthKey = "FAUXCAM_WIDTH"
    public static let heightKey = "FAUXCAM_HEIGHT"
    public static let fpsKey = "FAUXCAM_FPS"

    public static let managedKeys: [String] = [
        dyldKey,
        socketKey,
        widthKey,
        heightKey,
        fpsKey,
    ]

    private let runner: any ProcessRunning
    private let xcrunPath: String
    private let connectedUDIDLock = OSAllocatedUnfairLock<String?>(initialState: nil)

    public init(runner: any ProcessRunning = FoundationProcessRunner(), xcrunPath: String = "/usr/bin/xcrun") {
        self.runner = runner
        self.xcrunPath = xcrunPath
    }

    public var connectedUDID: String? {
        connectedUDIDLock.withLock { $0 }
    }

    /// Configures only the selected simulator. If another simulator is currently connected,
    /// its environment variables are unset first so only one simulator is active at a time.
    public func connect(
        udid: String,
        dylibPath: String,
        socketPath: String,
        frameConfig: FrameConfig = FrameConfig()
    ) async throws {
        if let existing = connectedUDID, existing != udid {
            await disconnect()
        }

        let entries: [(String, String)] = [
            (Self.dyldKey, dylibPath),
            (Self.socketKey, socketPath),
            (Self.widthKey, String(frameConfig.width)),
            (Self.heightKey, String(frameConfig.height)),
            (Self.fpsKey, String(frameConfig.fps)),
        ]

        for (key, value) in entries {
            let output = try await runner.run(
                xcrunPath,
                arguments: ["simctl", "spawn", udid, "launchctl", "setenv", key, value]
            )
            if !output.isSuccess {
                await unsetAll(on: udid)
                throw SimulatorEnvError.setenvFailed(key: key, exitCode: output.exitCode)
            }
        }

        connectedUDIDLock.withLock { $0 = udid }
    }

    /// Unsets all managed environment variables from the currently connected simulator.
    public func disconnect() async {
        let udid = connectedUDIDLock.withLock { current -> String? in
            let previous = current
            current = nil
            return previous
        }
        guard let udid else { return }
        await unsetAll(on: udid)
    }

    /// Synchronous teardown for `applicationWillTerminate` and POSIX termination signals.
    public func disconnectSync() {
        let udid = connectedUDIDLock.withLock { current -> String? in
            let previous = current
            current = nil
            return previous
        }
        guard let udid else { return }
        for key in Self.managedKeys {
            _ = try? runner.runSync(
                xcrunPath,
                arguments: ["simctl", "spawn", udid, "launchctl", "unsetenv", key]
            )
        }
    }

    private func unsetAll(on udid: String) async {
        for key in Self.managedKeys {
            _ = try? await runner.run(
                xcrunPath,
                arguments: ["simctl", "spawn", udid, "launchctl", "unsetenv", key]
            )
        }
    }
}
