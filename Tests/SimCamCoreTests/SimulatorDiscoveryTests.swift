import XCTest
@testable import SimCamCore

final class SimulatorDiscoveryTests: XCTestCase {
    func testParseBootedIPhonesFiltersNonIPhoneAndShutdownDevices() throws {
        let json = """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [
              {
                "udid": "BBBB-2222",
                "name": "iPhone 16 Pro",
                "state": "Booted",
                "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro"
              },
              {
                "udid": "AAAA-1111",
                "name": "iPhone 15",
                "state": "Shutdown",
                "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-15"
              },
              {
                "udid": "CCCC-3333",
                "name": "iPad Pro 13-inch",
                "state": "Booted",
                "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch"
              },
              {
                "udid": "DDDD-4444",
                "name": "iPhone 16",
                "state": "Booted",
                "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-16"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.watchOS-11-2": [
              {
                "udid": "EEEE-5555",
                "name": "Apple Watch Series 10",
                "state": "Booted",
                "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-10"
              }
            ]
          }
        }
        """

        let devices = try SimulatorDiscovery.parseBootedIPhones(from: Data(json.utf8))
        XCTAssertEqual(devices.count, 2)
        XCTAssertEqual(devices[0].udid, "DDDD-4444")
        XCTAssertEqual(devices[0].name, "iPhone 16")
        XCTAssertEqual(devices[0].runtime, "iOS 18.2")
        XCTAssertEqual(devices[1].udid, "BBBB-2222")
        XCTAssertEqual(devices[1].name, "iPhone 16 Pro")
        XCTAssertEqual(devices[1].displayTitle, "iPhone 16 Pro (iOS 18.2)")
    }

    func testParseMalformedJSONThrows() {
        XCTAssertThrowsError(try SimulatorDiscovery.parseBootedIPhones(from: Data("not json".utf8))) { error in
            XCTAssertEqual(error as? SimulatorDiscoveryError, .malformedJSON)
        }
    }
}
