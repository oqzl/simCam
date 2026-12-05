@preconcurrency import AppKit
import Darwin
import Foundation
import SimCamCore

let launchOptions: LaunchOptions
do {
    launchOptions = try LaunchOptions.parse(
        arguments: CommandLine.arguments,
        environment: ProcessInfo.processInfo.environment
    )
} catch {
    fputs("SimCam: \(error)\n", stderr)
    exit(EXIT_FAILURE)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate(launchOptions: launchOptions)
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
