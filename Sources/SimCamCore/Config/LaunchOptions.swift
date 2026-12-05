import Foundation

public enum LaunchOptionError: Error, Equatable, CustomStringConvertible {
    case missingFixturePath

    public var description: String {
        switch self {
        case .missingFixturePath:
            return "Missing file path after --fixture option."
        }
    }
}

/// Parses non-UI diagnostic launch options (`--fixture <path>` or `SIMCAM_FIXTURE_PATH`).
public struct LaunchOptions: Sendable, Equatable {
    public static let fixtureEnvironmentKey = "SIMCAM_FIXTURE_PATH"

    public let fixtureImagePath: String?

    public init(fixtureImagePath: String? = nil) {
        self.fixtureImagePath = fixtureImagePath
    }

    public static func parse(arguments: [String], environment: [String: String]) throws -> LaunchOptions {
        var cliFixturePath: String?
        var index = 1 // Skip executable name at index 0

        while index < arguments.count {
            let arg = arguments[index]
            if arg == "--fixture" {
                let nextIndex = index + 1
                guard nextIndex < arguments.count else {
                    throw LaunchOptionError.missingFixturePath
                }
                let candidate = arguments[nextIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !candidate.isEmpty, !candidate.hasPrefix("-") else {
                    throw LaunchOptionError.missingFixturePath
                }
                cliFixturePath = candidate
                index += 2
                continue
            }
            if arg.hasPrefix("--fixture=") {
                let value = String(arg.dropFirst("--fixture=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else {
                    throw LaunchOptionError.missingFixturePath
                }
                cliFixturePath = value
                index += 1
                continue
            }
            index += 1
        }

        let envFixturePath = environment[fixtureEnvironmentKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedRaw = cliFixturePath ?? (envFixturePath?.isEmpty == false ? envFixturePath : nil)
        let expanded = resolvedRaw.map { ($0 as NSString).expandingTildeInPath }
        return LaunchOptions(fixtureImagePath: expanded)
    }
}
