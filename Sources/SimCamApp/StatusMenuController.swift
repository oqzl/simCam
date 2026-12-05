@preconcurrency import AppKit
import Foundation
import SimCamCore

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let coordinator: BridgeCoordinator
    private let statusItem: NSStatusItem
    private let menu: NSMenu

    init(coordinator: BridgeCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.menu = NSMenu()
        super.init()

        menu.delegate = self
        statusItem.menu = menu

        coordinator.onStateChange = { [weak self] in
            self?.updateStatusButton()
            self?.rebuildMenu()
        }

        updateStatusButton()
        rebuildMenu()
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
        Task { [weak self] in
            await self?.coordinator.refreshAll()
        }
    }

    // MARK: - UI Construction

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        let status = coordinator.bridgeStatus
        if let image = NSImage(systemSymbolName: status.symbolName, accessibilityDescription: SimCamConfig.appName) {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = SimCamConfig.appName
        }
        button.toolTip = status.displayText
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        let status = coordinator.bridgeStatus
        let statusLine = NSMenuItem(title: "状態: \(status.displayText)", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        if coordinator.connectedSimulator != nil {
            let restartHint = NSMenuItem(title: "アプリを再起動して反映してください", action: nil, keyEquivalent: "")
            restartHint.isEnabled = false
            menu.addItem(restartHint)
        }

        if let error = coordinator.lastError {
            let errorItem = NSMenuItem(title: "詳細: \(error)", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        if coordinator.isFixtureMode {
            let fixtureLine = NSMenuItem(title: "入力: 診断用固定画像", action: nil, keyEquivalent: "")
            fixtureLine.isEnabled = false
            menu.addItem(fixtureLine)
            menu.addItem(.separator())
        } else {
            let cameraHeader = NSMenuItem(title: "カメラ", action: nil, keyEquivalent: "")
            cameraHeader.isEnabled = false
            menu.addItem(cameraHeader)

            if case let .disconnected(_, deviceName, _) = coordinator.cameraSelection.status {
                let missingItem = NSMenuItem(
                    title: "\(deviceName)（未検出・自動切替なし）",
                    action: nil,
                    keyEquivalent: ""
                )
                missingItem.isEnabled = false
                missingItem.state = .mixed
                menu.addItem(missingItem)
            }

            if coordinator.availableCameras.isEmpty {
                let emptyItem = NSMenuItem(title: "カメラが見つかりません", action: nil, keyEquivalent: "")
                emptyItem.isEnabled = false
                menu.addItem(emptyItem)
            } else {
                for camera in coordinator.availableCameras {
                    let title = cameraTitle(for: camera)
                    let item = NSMenuItem(
                        title: title,
                        action: #selector(didSelectCamera(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = camera
                    item.state = (coordinator.cameraSelection.selectedDeviceID == camera.uniqueID) ? .on : .off
                    menu.addItem(item)
                }
            }

            menu.addItem(.separator())
        }

        let simHeader = NSMenuItem(title: "Simulator", action: nil, keyEquivalent: "")
        simHeader.isEnabled = false
        menu.addItem(simHeader)

        if case let .unavailable(_, name, runtime) = coordinator.simulatorSelection.status {
            let savedLabel = runtime.isEmpty ? name : "\(name) (\(runtime))"
            let missingSim = NSMenuItem(title: "\(savedLabel)（未起動）", action: nil, keyEquivalent: "")
            missingSim.isEnabled = false
            missingSim.state = .mixed
            menu.addItem(missingSim)
        }

        if coordinator.bootedSimulators.isEmpty {
            let emptyItem = NSMenuItem(title: "起動済みの iPhone Simulator がありません", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for sim in coordinator.bootedSimulators {
                let item = NSMenuItem(
                    title: sim.displayTitle,
                    action: #selector(didSelectSimulator(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = sim
                item.isEnabled = !coordinator.isBusy
                item.state = (coordinator.simulatorSelection.selectedUDID == sim.udid) ? .on : .off
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        if coordinator.connectedSimulator != nil {
            let disconnectItem = NSMenuItem(
                title: "切断",
                action: #selector(didClickDisconnect(_:)),
                keyEquivalent: ""
            )
            disconnectItem.target = self
            disconnectItem.isEnabled = !coordinator.isBusy
            menu.addItem(disconnectItem)
        } else {
            let connectItem = NSMenuItem(
                title: "接続",
                action: #selector(didClickConnect(_:)),
                keyEquivalent: ""
            )
            connectItem.target = self
            connectItem.isEnabled = coordinator.canConnect
            menu.addItem(connectItem)
        }

        let refreshItem = NSMenuItem(
            title: "更新",
            action: #selector(didClickRefresh(_:)),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "終了",
            action: #selector(didClickQuit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func cameraTitle(for camera: CameraDescriptor) -> String {
        switch camera.kind {
        case .builtIn:
            return "MacBook内蔵カメラ（\(camera.localizedName)）"
        case .continuity:
            return "\(camera.localizedName)（連係カメラ）"
        case .external:
            return camera.localizedName
        }
    }

    // MARK: - Actions

    @objc private func didSelectCamera(_ sender: NSMenuItem) {
        guard let camera = sender.representedObject as? CameraDescriptor else { return }
        Task { [weak self] in
            await self?.coordinator.selectCamera(camera)
        }
    }

    @objc private func didSelectSimulator(_ sender: NSMenuItem) {
        guard let simulator = sender.representedObject as? SimDevice else { return }
        Task { [weak self] in
            await self?.coordinator.selectSimulator(simulator)
        }
    }

    @objc private func didClickConnect(_ sender: NSMenuItem) {
        Task { [weak self] in
            await self?.coordinator.connectSelectedSimulator()
        }
    }

    @objc private func didClickDisconnect(_ sender: NSMenuItem) {
        Task { [weak self] in
            await self?.coordinator.disconnectSimulator()
        }
    }

    @objc private func didClickRefresh(_ sender: NSMenuItem) {
        Task { [weak self] in
            await self?.coordinator.refreshAll()
        }
    }

    @objc private func didClickQuit(_ sender: NSMenuItem) {
        NSApplication.shared.terminate(nil)
    }
}
