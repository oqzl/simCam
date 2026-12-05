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
        static let selectedSimulatorUDID = "selectedSimulatorUDID"
        static let selectedSimulatorName = "selectedSimulatorName"
        static let selectedSimulatorRuntime = "selectedSimulatorRuntime"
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
    private(set) var cameraAuthorization: CameraAuthorizationState = .notDetermined
    private(set) var bootedSimulators: [SimDevice] = []
    private(set) var simulatorSelection: SimulatorSelectionState
    private(set) var connectedSimulator: SimDevice?
    private(set) var activeClientCount = 0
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

        if let savedSimUDID = defaults.string(forKey: DefaultsKey.selectedSimulatorUDID),
           let savedSimName = defaults.string(forKey: DefaultsKey.selectedSimulatorName) {
            let savedSimRuntime = defaults.string(forKey: DefaultsKey.selectedSimulatorRuntime) ?? ""
            self.simulatorSelection = SimulatorSelectionState(
                savedUDID: savedSimUDID,
                savedName: savedSimName,
                savedRuntime: savedSimRuntime
            )
        } else {
            self.simulatorSelection = SimulatorSelectionState()
        }

        self.cameraAuthorization = self.cameraService.authorizationStatus()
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

    var bridgeStatus: BridgeStatus {
        BridgeStatus.resolve(
            isFixtureMode: isFixtureMode,
            hasValidFixture: fixtureSource != nil,
            cameraAuthorization: cameraAuthorization,
            cameraStatus: cameraSelection.status,
            connectedSimulatorName: connectedSimulator?.name,
            activeClientCount: activeClientCount
        )
    }

    var canConnect: Bool {
        guard !isBusy, connectedSimulator == nil else { return false }
        guard simulatorSelection.availableDevice != nil else { return false }
        if isFixtureMode {
            return fixtureSource != nil
        }
        return cameraSelection.activeDevice != nil && cameraAuthorization != .denied
    }

    func refreshAll() async {
        await refreshCameras()
        await refreshSimulators()
    }

    func refreshCameras() async {
        cameraAuthorization = cameraService.authorizationStatus()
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
            simulatorSelection.reconcile(bootedDevices: devices)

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
        cameraAuthorization = cameraService.authorizationStatus()
        cameraSelection.select(device)
        defaults.set(device.uniqueID, forKey: DefaultsKey.selectedCameraID)
        defaults.set(device.localizedName, forKey: DefaultsKey.selectedCameraName)
        defaults.set(device.kind.rawValue, forKey: DefaultsKey.selectedCameraKind)

        if connectedSimulator != nil {
            await startCameraCaptureIfNeeded(device: device)
        }
        onStateChange?()
    }

    func selectSimulator(_ device: SimDevice) async {
        lastError = nil
        simulatorSelection.select(device)
        defaults.set(device.udid, forKey: DefaultsKey.selectedSimulatorUDID)
        defaults.set(device.name, forKey: DefaultsKey.selectedSimulatorName)
        defaults.set(device.runtime, forKey: DefaultsKey.selectedSimulatorRuntime)

        if let connected = connectedSimulator, connected.udid != device.udid {
            await connectSimulator(device)
        } else {
            onStateChange?()
        }
    }

    func connectSelectedSimulator() async {
        guard let target = simulatorSelection.availableDevice else { return }
        await connectSimulator(target)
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

        if !isFixtureMode, let activeCamera = cameraSelection.activeDevice {
            let started = await startCameraCaptureIfNeeded(device: activeCamera)
            cameraAuthorization = cameraService.authorizationStatus()
            if !started {
                return
            }
        } else if !isFixtureMode {
            lastError = "カメラを選択してください。"
            return
        }

        // Tear down existing server before switching simulators.
        frameServer?.stop()
        frameServer = nil
        activeClientCount = 0

        let socketPath = SimCamConfig.socketPath(forUDID: device.udid)
        let server = FrameServer(
            socketPath: socketPath,
            source: frameSource,
            onClientCountChanged: { [weak self] count in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeClientCount = count
                    self.onStateChange?()
                }
            }
        )

        do {
            try server.start()
        } catch {
            frameSource.setLiveCaptureAllowed(false)
            cameraService.stopCapture()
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
            activeClientCount = server.activeClientCount
            logger.info("Connected simulator \(device.name, privacy: .public) (\(device.udid, privacy: .public))")
        } catch {
            server.stop()
            frameSource.setLiveCaptureAllowed(false)
            cameraService.stopCapture()
            connectedSimulator = nil
            activeClientCount = 0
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
        activeClientCount = 0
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
        activeClientCount = 0
        simulatorEnv.disconnectSync()
    }

    // MARK: - Private

    @discardableResult
    private func startCameraCaptureIfNeeded(device: CameraDescriptor) async -> Bool {
        do {
            try await cameraService.startCapture(deviceID: device.uniqueID)
            cameraAuthorization = cameraService.authorizationStatus()
            frameSource.setLiveCaptureAllowed(true)
            lastError = nil
            return true
        } catch {
            cameraAuthorization = cameraService.authorizationStatus()
            frameSource.setLiveCaptureAllowed(false)
            cameraService.stopCapture()
            lastError = String(describing: error)
            logger.error("Camera capture start failed: \(String(describing: error), privacy: .public)")
            return false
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
