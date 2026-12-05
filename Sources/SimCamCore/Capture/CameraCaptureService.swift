@preconcurrency import AVFoundation
@preconcurrency import CoreImage
@preconcurrency import CoreVideo
import Foundation
import os

public enum CameraCaptureError: Error, Equatable, CustomStringConvertible {
    case permissionDenied
    case deviceNotFound(String)
    case inputConfigurationFailed(String)

    public var description: String {
        switch self {
        case .permissionDenied:
            return "Camera permission was denied. Enable camera access for SimCam in System Settings."
        case let .deviceNotFound(id):
            return "Selected camera (\(id)) is not currently connected."
        case let .inputConfigurationFailed(name):
            return "Failed to configure video capture input for \(name)."
        }
    }
}

/// Discovers cameras via `AVCaptureDevice.DiscoverySession` and captures frames strictly from
/// the explicitly selected `uniqueID` without ever falling back to `AVCaptureDevice.default`.
public final class CameraCaptureService: NSObject, FrameSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let captureQueue = DispatchQueue(label: "net.oqzl.wh.simCam.camera-capture")
    private let latestImageLock = OSAllocatedUnfairLock<CIImage?>(uncheckedState: nil)
    private let activeDeviceIDLock = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let observerLock = OSAllocatedUnfairLock<[NSObjectProtocol]>(uncheckedState: [])
    private let changeHandlerLock = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)

    public override init() {
        super.init()
        installDeviceNotifications()
    }

    deinit {
        let tokens = observerLock.withLockUnchecked { current -> [NSObjectProtocol] in
            let old = current
            current = []
            return old
        }
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
        stopCapture()
    }

    public func setDevicesChangedHandler(_ handler: (@Sendable () -> Void)?) {
        changeHandlerLock.withLock { $0 = handler }
    }

    /// Discovers built-in, Continuity Camera (iPhone), and external video capture devices.
    public func availableCameras() -> [CameraDescriptor] {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.continuityCamera, .builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        )
        return discovery.devices
            .map { device in
                CameraDescriptor(
                    uniqueID: device.uniqueID,
                    localizedName: device.localizedName,
                    kind: Self.classify(device)
                )
            }
            .sorted { lhs, rhs in
                if lhs.kind.sortRank != rhs.kind.sortRank {
                    return lhs.kind.sortRank < rhs.kind.sortRank
                }
                if lhs.localizedName != rhs.localizedName {
                    return lhs.localizedName < rhs.localizedName
                }
                return lhs.uniqueID < rhs.uniqueID
            }
    }

    public func latestImage() -> CIImage? {
        latestImageLock.withLockUnchecked { $0 }
    }

    public func authorizationStatus() -> CameraAuthorizationState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    public func startCapture(deviceID: String) async throws {
        let authorized = await ensureCameraPermission()
        guard authorized else {
            throw CameraCaptureError.permissionDenied
        }

        guard let device = findDevice(uniqueID: deviceID) else {
            stopCapture()
            throw CameraCaptureError.deviceNotFound(deviceID)
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            captureQueue.async {
                do {
                    try self.configureAndStartLocked(device: device)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func stopCapture() {
        activeDeviceIDLock.withLock { $0 = nil }
        latestImageLock.withLockUnchecked { $0 = nil }
        captureQueue.async { [session, latestImageLock] in
            if session.isRunning {
                session.stopRunning()
            }
            session.beginConfiguration()
            for input in session.inputs {
                session.removeInput(input)
            }
            session.commitConfiguration()
            latestImageLock.withLockUnchecked { $0 = nil }
        }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard activeDeviceIDLock.withLock({ $0 != nil }) else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        latestImageLock.withLockUnchecked { $0 = image }
    }

    // MARK: - Private

    private func ensureCameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func findDevice(uniqueID: String) -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.continuityCamera, .builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        )
        return discovery.devices.first { $0.uniqueID == uniqueID }
    }

    private func configureAndStartLocked(device: AVCaptureDevice) throws {
        let currentID = activeDeviceIDLock.withLock { $0 }
        if currentID == device.uniqueID, session.isRunning {
            return
        }

        if session.isRunning {
            session.stopRunning()
        }
        latestImageLock.withLockUnchecked { $0 = nil }

        session.beginConfiguration()
        for existingInput in session.inputs {
            session.removeInput(existingInput)
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            session.commitConfiguration()
            throw CameraCaptureError.inputConfigurationFailed(device.localizedName)
        }

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CameraCaptureError.inputConfigurationFailed(device.localizedName)
        }
        session.addInput(input)

        if session.outputs.isEmpty {
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ]
            output.setSampleBufferDelegate(self, queue: captureQueue)
            if session.canAddOutput(output) {
                session.addOutput(output)
            }
        }

        session.commitConfiguration()
        activeDeviceIDLock.withLock { $0 = device.uniqueID }
        session.startRunning()
    }

    private func installDeviceNotifications() {
        let center = NotificationCenter.default
        let connectedToken = center.addObserver(
            forName: AVCaptureDevice.wasConnectedNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.notifyDevicesChanged()
        }

        let disconnectedToken = center.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self else { return }
            if let device = notification.object as? AVCaptureDevice,
               self.activeDeviceIDLock.withLock({ $0 == device.uniqueID }) {
                // Stop immediately so no stale frame or implicit fallback occurs.
                self.stopCapture()
            }
            self.notifyDevicesChanged()
        }

        observerLock.withLockUnchecked { $0 = [connectedToken, disconnectedToken] }
    }

    private func notifyDevicesChanged() {
        let handler = changeHandlerLock.withLock { $0 }
        handler?()
    }

    private static func classify(_ device: AVCaptureDevice) -> CameraKind {
        if device.deviceType == .continuityCamera {
            return .continuity
        }
        if device.deviceType == .builtInWideAngleCamera {
            return .builtIn
        }
        return .external
    }
}
