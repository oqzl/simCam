@preconcurrency import AppKit
import Darwin
import Foundation
import SimCamCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launchOptions: LaunchOptions
    private var coordinator: BridgeCoordinator?
    private var statusMenuController: StatusMenuController?
    private var signalSources: [DispatchSourceSignal] = []

    init(launchOptions: LaunchOptions) {
        self.launchOptions = launchOptions
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let coordinator = BridgeCoordinator(launchOptions: launchOptions)
        let menuController = StatusMenuController(coordinator: coordinator)
        self.coordinator = coordinator
        self.statusMenuController = menuController

        installSignalHandlers()

        Task {
            await coordinator.refreshAll()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.teardownSync()
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.coordinator?.teardownSync()
                NSApplication.shared.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
