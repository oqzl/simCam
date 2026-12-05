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
        let symbolName = coordinator.statusSymbolName
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: SimCamConfig.appName) {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = SimCamConfig.appName
        }
        button.toolTip = coordinator.statusSummary
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        let statusLine = NSMenuItem(title: coordinator.statusSummary, action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        if let error = coordinator.lastError {
            let errorItem = NSMenuItem(title: "Error: \(error)", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        if !coordinator.isFixtureMode {
            let cameraHeader = NSMenuItem(title: "Camera", action: nil, keyEquivalent: "")
            cameraHeader.isEnabled = false
            menu.addItem(cameraHeader)

            if case let .disconnected(_, deviceName, _) = coordinator.cameraSelection.status {
                let missingItem = NSMenuItem(
                    title: "\(deviceName) (Disconnected — waiting)",
                    action: nil,
                    keyEquivalent: ""
                )
                missingItem.isEnabled = false
                missingItem.state = .mixed
                menu.addItem(missingItem)
            }

            if coordinator.availableCameras.isEmpty {
                let emptyItem = NSMenuItem(title: "No cameras available", action: nil, keyEquivalent: "")
                emptyItem.isEnabled = false
                menu.addItem(emptyItem)
            } else {
                for camera in coordinator.availableCameras {
                    let item = NSMenuItem(
                        title: camera.localizedName,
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

        let simHeader = NSMenuItem(title: "iPhone Simulator", action: nil, keyEquivalent: "")
        simHeader.isEnabled = false
        menu.addItem(simHeader)

        if coordinator.bootedSimulators.isEmpty {
            let emptyItem = NSMenuItem(title: "No booted iPhone simulators", action: nil, keyEquivalent: "")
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
                item.state = (coordinator.connectedSimulator?.udid == sim.udid) ? .on : .off
                menu.addItem(item)
            }
        }

        if coordinator.connectedSimulator != nil {
            let hintItem = NSMenuItem(title: "Relaunch simulator app to apply", action: nil, keyEquivalent: "")
            hintItem.isEnabled = false
            menu.addItem(hintItem)
        }

        menu.addItem(.separator())

        let disconnectItem = NSMenuItem(
            title: "Disconnect Simulator",
            action: #selector(didClickDisconnect(_:)),
            keyEquivalent: ""
        )
        disconnectItem.target = self
        disconnectItem.isEnabled = (coordinator.connectedSimulator != nil && !coordinator.isBusy)
        menu.addItem(disconnectItem)

        let refreshItem = NSMenuItem(
            title: "Refresh Devices",
            action: #selector(didClickRefresh(_:)),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit SimCam",
            action: #selector(didClickQuit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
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
            await self?.coordinator.connectSimulator(simulator)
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
