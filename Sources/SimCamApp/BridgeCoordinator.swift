@preconcurrency import CoreImage
import Foundation
import os
import SimCamCore

private final class SwitchingFrameSource: FrameSource {
    private let fixtureSource: FixtureFrameSource?
    private let cameraService: CameraCaptureService
    private let liveCaptureAllowed = OSAllocatedUnfairLock<Bool>(initialState: false)

    init(fixtureSource: FixtureFrameSource?, cameraService: CameraCaptureService) {
        self.fixtureSource = fixtureSource
        self.cameraService = cameraService
    }

    func setLiveCaptureAllowed(_ allowed: Bool) {
        liveCaptureAllowed.withLock { $0 = allowed }
    }

    func latestImage() -> CIImage? {
        if let fixtureSource {
            return fixtureSource.latestImage()
        }
        guard liveCaptureAllowed.withLock({ $0 }) else {
            return nil
        }
        return cameraService.latestImage()
    }
}

@MainActor
final class BridgeCoordinator {
    private enum DefaultsKey {
        static let selectedCameraID = "selectedCameraUniqueID"
        static let selectedCameraName = "selectedCameraLocalizedName"
        static let selectedCameraKind = "selectedCameraKind"
    }

    private let logger = Logger(subsystem: SimCamConfig.bundleIdentifier, category: "bridge")
    private let cameraService: CameraCaptureService
    private let simulatorDiscovery: SimulatorDiscovery
    private let simulatorEnv: SimulatorEnvController
    private let frameConfig: FrameConfig
    private let defaults: UserDefaults
    private let fixtureSource: FixtureFrameSource?
    private let frameSource: SwitchingFrameSource

    private var frameServer: FrameServer?

    private(set) var availableCameras: [CameraDescriptor] = []
    private(set) var cameraSelection: CameraSelectionState
    private(set) var bootedSimulators: [SimDevice] = []
    private(set) var connectedSimulator: SimDevice?
    private(set) var lastError: String?
    private(set) var isBusy = false

    let isFixtureMode: Bool

    var onStateChange: (() -> Void)?

    init(
        launchOptions: LaunchOptions,
        frameConfig: FrameConfig = FrameConfig(),
        defaults: UserDefaults = .standard
    ) {
        self.cameraService = CameraCaptureService()
        self.simulatorDiscovery = SimulatorDiscovery()
        self.simulatorEnv = SimulatorEnvController()
        self.frameConfig = frameConfig
        self.defaults = defaults

        if let fixturePath = launchOptions.fixtureImagePath {
            self.isFixtureMode = true
            do {
                self.fixtureSource = try FixtureFrameSource(contentsOfPath: fixturePath)
                self.lastError = nil
            } catch {
                self.fixtureSource = nil
                self.lastError = String(describing: error)
                logger.error("Failed to load fixture image: \(String(describing: error), privacy: .public)")
            }
        } else {
            self.isFixtureMode = false
            self.fixtureSource = nil
        }

        if let savedID = defaults.string(forKey: DefaultsKey.selectedCameraID),
           let savedName = defaults.string(forKey: DefaultsKey.selectedCameraName) {
            let savedKind = defaults.string(forKey: DefaultsKey.selectedCameraKind)
                .flatMap(CameraKind.init(rawValue:)) ?? .continuity
            self.cameraSelection = CameraSelectionState(
                savedDeviceID: savedID,
                savedDeviceName: savedName,
                savedKind: savedKind
            )
        } else {
            self.cameraSelection = CameraSelectionState()
        }

        self.frameSource = SwitchingFrameSource(
            fixtureSource: self.fixtureSource,
            cameraService: self.cameraService
        )

        self.cameraService.setDevicesChangedHandler { [weak self] in
            Task { @MainActor [weak self] in
                await self?.refreshCameras()
            }
        }
    }

    var statusSummary: String {
        if isFixtureMode {
            if fixtureSource == nil {
                return "Status: Fixture image failed to load"
            }
            if let sim = connectedSimulator {
                return "Status: Streaming fixture → \(sim.name)"
            }
            return "Status: Diagnostic fixture mode (idle)"
        }

        switch cameraSelection.status {
        case .unselected:
            if let sim = connectedSimulator {
                return "Status: Connected to \(sim.name) (select a camera)"
            }
            return "Status: Idle"
        case let .disconnected(_, deviceName, _):
            return "Status: Disconnected (\(deviceName) — no fallback)"
        case let .connected(camera):
            if let sim = connectedSimulator {
                return "Status: \(camera.localizedName) → \(sim.name)"
            }
            return "Status: Ready (\(camera.localizedName))"
        }
    }

    var statusSymbolName: String {
        if isFixtureMode {
            if fixtureSource == nil { return "video.slash" }
            return connectedSimulator != nil ? "video.fill" : "video"
        }
        switch cameraSelection.status {
        case .disconnected:
            return "video.slash"
        case .connected:
            return connectedSimulator != nil ? "video.fill" : "video"
        case .unselected:
            return "video"
        }
    }

    func refreshAll() async {
        await refreshCameras()
        await refreshSimulators()
    }

    func refreshCameras() async {
        guard !isFixtureMode else {
            onStateChange?()
            return
        }

        availableCameras = cameraService.availableCameras()
        let status = cameraSelection.reconcile(availableDevices: availableCameras)

        switch status {
        case let .connected(device):
            if connectedSimulator != nil {
                await startCameraCaptureIfNeeded(device: device)
            } else {
                frameSource.setLiveCaptureAllowed(false)
                cameraService.stopCapture()
            }
        case .disconnected, .unselected:
            // Never fall back to MacBook built-in camera when selected camera disconnects.
            frameSource.setLiveCaptureAllowed(false)
            cameraService.stopCapture()
        }

        onStateChange?()
    }

    func refreshSimulators() async {
        do {
            let devices = try await simulatorDiscovery.bootedIPhones()
            bootedSimulators = devices

            if let connected = connectedSimulator,
               !devices.contains(where: { $0.udid == connected.udid }) {
                await disconnectSimulator()
            } else if let connected = connectedSimulator,
                      let updated = devices.first(where: { $0.udid == connected.udid }) {
                connectedSimulator = updated
            }
        } catch {
            logger.error("Failed to list booted simulators: \(String(describing: error), privacy: .public)")
            lastError = "Unable to query simulators via xcrun simctl."
        }
        onStateChange?()
    }

    func selectCamera(_ device: CameraDescriptor) async {
        guard !isFixtureMode else { return }

        lastError = nil
        cameraSelection.select(device)
        defaults.set(device.uniqueID, forKey: DefaultsKey.selectedCameraID)
        defaults.set(device.localizedName, forKey: DefaultsKey.selectedCameraName)
        defaults.set(device.kind.rawValue, forKey: DefaultsKey.selectedCameraKind)

        if connectedSimulator != nil {
            await startCameraCaptureIfNeeded(device: device)
        }
        onStateChange?()
    }

    func connectSimulator(_ device: SimDevice) async {
        guard !isBusy else { return }
        if connectedSimulator?.udid == device.udid {
            return
        }

        isBusy = true
        lastError = nil
        onStateChange?()
        defer {
            isBusy = false
            onStateChange?()
        }

        guard let dylibPath = resolveDylibPath() else {
            lastError = "Bundled libFaux.dylib not found."
            logger.error("Bundled libFaux.dylib not found.")
            return
        }

        // Tear down existing server before switching simulators.
        frameServer?.stop()
        frameServer = nil
        frameSource.setLiveCaptureAllowed(false)
        cameraService.stopCapture()

        let socketPath = SimCamConfig.socketPath(forUDID: device.udid)
        let server = FrameServer(socketPath: socketPath, source: frameSource)
        do {
            try server.start()
        } catch {
            lastError = "Failed to start frame socket server."
            logger.error("FrameServer start failed: \(String(describing: error), privacy: .public)")
            return
        }

        do {
            try await simulatorEnv.connect(
                udid: device.udid,
                dylibPath: dylibPath,
                socketPath: socketPath,
                frameConfig: frameConfig
            )
            frameServer = server
            connectedSimulator = device
            logger.info("Connected simulator \(device.name, privacy: .public) (\(device.udid, privacy: .public))")

            if !isFixtureMode, let activeCamera = cameraSelection.activeDevice {
                await startCameraCaptureIfNeeded(device: activeCamera)
            }
        } catch {
            server.stop()
            connectedSimulator = nil
            lastError = String(describing: error)
            logger.error("Simulator connect failed: \(String(describing: error), privacy: .public)")
        }
    }

    func disconnectSimulator() async {
        frameSource.setLiveCaptureAllowed(false)
        cameraService.stopCapture()
        frameServer?.stop()
        frameServer = nil
        connectedSimulator = nil
        await simulatorEnv.disconnect()
        onStateChange?()
    }

    /// Synchronous cleanup invoked on app termination / POSIX signals.
    func teardownSync() {
        frameSource.setLiveCaptureAllowed(false)
        cameraService.stopCapture()
        frameServer?.stop()
        frameServer = nil
        connectedSimulator = nil
        simulatorEnv.disconnectSync()
    }

    // MARK: - Private

    private func startCameraCaptureIfNeeded(device: CameraDescriptor) async {
        do {
            try await cameraService.startCapture(deviceID: device.uniqueID)
            frameSource.setLiveCaptureAllowed(true)
            lastError = nil
        } catch {
            frameSource.setLiveCaptureAllowed(false)
            cameraService.stopCapture()
            lastError = String(describing: error)
            logger.error("Camera capture start failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func resolveDylibPath() -> String? {
        let fm = FileManager.default
        if let resourcePath = Bundle.main.resourceURL?.appendingPathComponent("libFaux.dylib").path,
           fm.fileExists(atPath: resourcePath) {
            return resourcePath
        }
        if let execURL = Bundle.main.executableURL {
            let siblingResource = execURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/libFaux.dylib")
                .path
            if fm.fileExists(atPath: siblingResource) {
                return siblingResource
            }
        }
        let devFallback = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("dist/libFaux.dylib")
            .path
        if fm.fileExists(atPath: devFallback) {
            return devFallback
        }
        return nil
    }
}
