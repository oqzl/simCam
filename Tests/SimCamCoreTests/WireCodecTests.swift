import XCTest
@testable import SimCamCore

final class WireCodecTests: XCTestCase {
    private let codec = WireCodec()

    func testParseHeaderValidHello() throws {
        let hello = codec.encodeHello()
        XCTAssertEqual(hello.count, WireProtocol.headerByteCount + WireProtocol.helloBodyByteCount)

        let header = try codec.parseHeader(Array(hello.prefix(WireProtocol.headerByteCount)))
        XCTAssertEqual(header.magic, WireProtocol.magic)
        XCTAssertEqual(header.version, WireProtocol.version)
        XCTAssertEqual(header.type, .hello)
        XCTAssertEqual(header.bodyLength, UInt32(WireProtocol.helloBodyByteCount))
    }

    func testParseHeaderRejectsBadMagicVersionAndType() {
        var bytes = codec.encodeHello()
        bytes[0] = 0x00
        XCTAssertThrowsError(try codec.parseHeader(bytes)) { error in
            XCTAssertEqual(error as? WireError, .badMagic)
        }

        var badVersion = codec.encodeHello()
        badVersion[4] = 99
        XCTAssertThrowsError(try codec.parseHeader(badVersion)) { error in
            XCTAssertEqual(error as? WireError, .badVersion)
        }

        var badType = codec.encodeHello()
        badType[6] = 99
        XCTAssertThrowsError(try codec.parseHeader(badType)) { error in
            XCTAssertEqual(error as? WireError, .unknownType)
        }
    }

    func testDemandRoundTripAndValidation() throws {
        let demand = FrameDemand(position: .front, width: 1280, height: 720, fps: 30)
        let encoded = codec.encodeDemand(demand)
        let header = try codec.parseHeader(Array(encoded.prefix(WireProtocol.headerByteCount)))
        XCTAssertEqual(header.type, .demand)
        XCTAssertEqual(header.bodyLength, UInt32(WireProtocol.demandBodyByteCount))

        let decoded = try codec.decodeDemand(Array(encoded.dropFirst(WireProtocol.headerByteCount)))
        XCTAssertEqual(decoded, demand)

        let invalidDemand = FrameDemand(position: .back, width: 0, height: 720, fps: 30)
        let invalidEncoded = codec.encodeDemand(invalidDemand)
        XCTAssertThrowsError(
            try codec.decodeDemand(Array(invalidEncoded.dropFirst(WireProtocol.headerByteCount)))
        ) { error in
            XCTAssertEqual(error as? WireError, .malformed)
        }
    }

    func testEncodeFrameMatchesFauxWireLayout() throws {
        let payload: [UInt8] = [10, 20, 30, 255, 40, 50, 60, 255]
        let frame = EncodedFrame(
            position: .back,
            width: 2,
            height: 1,
            bytesPerRow: 8,
            presentationTimeNanoseconds: 0x0102_0304_0506_0708,
            pixelFormat: WireProtocol.pixelFormatBGRA32,
            payload: payload
        )

        let encoded = codec.encodeFrame(frame, sequence: 42)
        XCTAssertEqual(encoded.count, WireProtocol.headerByteCount + WireProtocol.frameHeaderByteCount + payload.count)

        let header = try codec.parseHeader(Array(encoded.prefix(WireProtocol.headerByteCount)))
        XCTAssertEqual(header.type, .frame)
        XCTAssertEqual(header.bodyLength, UInt32(WireProtocol.frameHeaderByteCount + payload.count))

        // Verify frame body header fields at exact offsets from Shared/faux_wire.h
        let body = Array(encoded.dropFirst(WireProtocol.headerByteCount))
        XCTAssertEqual(readU32(body, at: 0), 1) // position = back
        XCTAssertEqual(readU32(body, at: 4), 42) // seq
        XCTAssertEqual(readU64(body, at: 8), 0x0102_0304_0506_0708) // ptsNanos
        XCTAssertEqual(readU32(body, at: 16), 2) // width
        XCTAssertEqual(readU32(body, at: 20), 1) // height
        XCTAssertEqual(readU32(body, at: 24), 8) // bytesPerRow
        XCTAssertEqual(readU32(body, at: 28), WireProtocol.pixelFormatBGRA32) // pixelFormat
        XCTAssertEqual(readU32(body, at: 32), UInt32(payload.count)) // payloadLen
        XCTAssertEqual(Array(body.dropFirst(WireProtocol.frameHeaderByteCount)), payload)
    }

    private func readU32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private func readU64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        var result: UInt64 = 0
        for index in 0..<8 {
            result |= UInt64(bytes[offset + index]) << (8 * UInt64(index))
        }
        return result
    }
}
