import Foundation

public enum SimulatorDiscoveryError: Error, Equatable {
    case commandFailed(exitCode: Int32)
    case malformedJSON
}

/// Discovers booted iPhone Simulators via `xcrun simctl list devices booted -j`.
public struct SimulatorDiscovery: Sendable {
    private let runner: any ProcessRunning
    private let xcrunPath: String

    public init(runner: any ProcessRunning = FoundationProcessRunner(), xcrunPath: String = "/usr/bin/xcrun") {
        self.runner = runner
        self.xcrunPath = xcrunPath
    }

    public func bootedIPhones() async throws -> [SimDevice] {
        let output = try await runner.run(xcrunPath, arguments: ["simctl", "list", "devices", "booted", "-j"])
        guard output.isSuccess else {
            throw SimulatorDiscoveryError.commandFailed(exitCode: output.exitCode)
        }
        return try Self.parseBootedIPhones(from: output.standardOutput)
    }

    public static func parseBootedIPhones(from data: Data) throws -> [SimDevice] {
        guard let dto = try? JSONDecoder().decode(SimctlDeviceListDTO.self, from: data) else {
            throw SimulatorDiscoveryError.malformedJSON
        }

        var devices: [SimDevice] = []
        for (runtimeKey, runtimeDevices) in dto.devices {
            guard isIOSRuntime(runtimeKey) else { continue }
            let readableRuntime = formatRuntimeName(runtimeKey)
            for item in runtimeDevices {
                guard item.state == "Booted" else { continue }
                guard isIPhoneDevice(name: item.name, deviceTypeIdentifier: item.deviceTypeIdentifier) else {
                    continue
                }
                devices.append(
                    SimDevice(
                        udid: item.udid,
                        name: item.name,
                        runtime: readableRuntime,
                        deviceTypeIdentifier: item.deviceTypeIdentifier
                    )
                )
            }
        }

        return devices.sorted { ($0.name, $0.runtime, $0.udid) < ($1.name, $1.runtime, $1.udid) }
    }

    private static func isIOSRuntime(_ runtimeKey: String) -> Bool {
        let lower = runtimeKey.lowercased()
        return lower.contains(".ios-") || lower.hasSuffix(".ios") || lower.hasPrefix("ios ")
    }

    private static func isIPhoneDevice(name: String, deviceTypeIdentifier: String?) -> Bool {
        if let typeID = deviceTypeIdentifier, !typeID.isEmpty {
            return typeID.localizedCaseInsensitiveContains("iPhone")
        }
        return name.localizedCaseInsensitiveContains("iPhone")
    }

    private static func formatRuntimeName(_ runtimeKey: String) -> String {
        let stripped = runtimeKey.replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
        let parts = stripped.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else { return stripped }
        let version = parts[1].replacingOccurrences(of: "-", with: ".")
        return "\(parts[0]) \(version)"
    }
}

private struct SimctlDeviceListDTO: Decodable {
    let devices: [String: [DeviceDTO]]

    struct DeviceDTO: Decodable {
        let udid: String
        let name: String
        let state: String
        let deviceTypeIdentifier: String?
    }
}
