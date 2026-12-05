import XCTest
@testable import SimCamCore

final class LaunchOptionsTests: XCTestCase {
    func testNoFixtureOptionDefaultsToNil() throws {
        let options = try LaunchOptions.parse(arguments: ["SimCam"], environment: [:])
        XCTAssertNil(options.fixtureImagePath)
    }

    func testParsesFixtureCLIFlagAndEqualsForm() throws {
        let split = try LaunchOptions.parse(
            arguments: ["SimCam", "--fixture", "/tmp/sample.png"],
            environment: [:]
        )
        XCTAssertEqual(split.fixtureImagePath, "/tmp/sample.png")

        let equals = try LaunchOptions.parse(
            arguments: ["SimCam", "--fixture=/tmp/other.png"],
            environment: [:]
        )
        XCTAssertEqual(equals.fixtureImagePath, "/tmp/other.png")
    }

    func testParsesEnvironmentVariableAndPrefersCLIOverEnv() throws {
        let envOnly = try LaunchOptions.parse(
            arguments: ["SimCam"],
            environment: [LaunchOptions.fixtureEnvironmentKey: "/tmp/from-env.png"]
        )
        XCTAssertEqual(envOnly.fixtureImagePath, "/tmp/from-env.png")

        let cliWins = try LaunchOptions.parse(
            arguments: ["SimCam", "--fixture", "/tmp/from-cli.png"],
            environment: [LaunchOptions.fixtureEnvironmentKey: "/tmp/from-env.png"]
        )
        XCTAssertEqual(cliWins.fixtureImagePath, "/tmp/from-cli.png")
    }

    func testMissingFixturePathThrows() {
        XCTAssertThrowsError(try LaunchOptions.parse(arguments: ["SimCam", "--fixture"], environment: [:])) { error in
            XCTAssertEqual(error as? LaunchOptionError, .missingFixturePath)
        }
        XCTAssertThrowsError(try LaunchOptions.parse(arguments: ["SimCam", "--fixture="], environment: [:])) { error in
            XCTAssertEqual(error as? LaunchOptionError, .missingFixturePath)
        }
    }

    func testSocketPathStaysWithinUnixSunPathLimit() {
        let veryLongUDID = String(repeating: "ABCDEF0123456789-", count: 10)
        let path = SimCamConfig.socketPath(forUDID: veryLongUDID)
        XCTAssertLessThan(path.utf8.count + 1, 104)
        XCTAssertTrue(path.hasPrefix(SimCamConfig.socketDirectory + "/"))
        XCTAssertTrue(path.hasSuffix(".sock"))
    }
}
