@preconcurrency import CoreImage
import Darwin
import os
import XCTest
@testable import SimCamCore

final class FrameServerTests: XCTestCase {
    func testUnixSocketHandshakeAndFrameDelivery() throws {
        let socketPath = "/tmp/simcam-test-\(UUID().uuidString.prefix(8)).sock"
        let solidGreen = CIImage(color: CIColor(red: 0, green: 1, blue: 0, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let source = FixtureFrameSource(image: solidGreen)
        let observedCounts = OSAllocatedUnfairLock<[Int]>(initialState: [])
        let server = FrameServer(
            socketPath: socketPath,
            source: source,
            onClientCountChanged: { count in
                observedCounts.withLock { $0.append(count) }
            }
        )

        try server.start()
        defer { server.stop() }

        let clientFD = try connectUnixSocket(path: socketPath)
        defer { Darwin.close(clientFD) }

        let codec = WireCodec()
        XCTAssertTrue(SocketIO.writeFully(clientFD, codec.encodeHello()))
        XCTAssertTrue(
            SocketIO.writeFully(
                clientFD,
                codec.encodeDemand(FrameDemand(position: .back, width: 8, height: 8, fps: 30))
            )
        )

        let headerBytes = try XCTUnwrap(SocketIO.readFully(clientFD, count: WireProtocol.headerByteCount))
        let header = try codec.parseHeader(headerBytes)
        XCTAssertEqual(header.type, .frame)
        XCTAssertEqual(header.bodyLength, UInt32(WireProtocol.frameHeaderByteCount + 8 * 8 * 4))

        let bodyBytes = try XCTUnwrap(SocketIO.readFully(clientFD, count: Int(header.bodyLength)))
        let payload = Array(bodyBytes.dropFirst(WireProtocol.frameHeaderByteCount))
        XCTAssertEqual(payload.count, 8 * 8 * 4)

        let center = (4 * 8 + 4) * 4
        XCTAssertLessThan(payload[center], 10)          // B
        XCTAssertGreaterThan(payload[center + 1], 240)  // G
        XCTAssertLessThan(payload[center + 2], 10)      // R
        XCTAssertEqual(payload[center + 3], 255)        // A

        XCTAssertEqual(server.activeClientCount, 1)

        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketPath))
        XCTAssertEqual(server.activeClientCount, 0)
        XCTAssertEqual(observedCounts.withLock { $0 }, [1, 0])
    }

    private func connectUnixSocket(path: String) throws -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        _ = withUnsafeMutablePointer(to: &addr.sun_path) { raw in
            raw.withMemoryRebound(to: CChar.self, capacity: capacity) { dst in
                path.withCString { strncpy(dst, $0, capacity - 1) }
            }
        }

        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return fd
    }
}
