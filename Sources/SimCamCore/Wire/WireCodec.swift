import Foundation

public struct WireCodec: Sendable {
    public init() {}

    public func parseHeader(_ bytes: [UInt8]) throws -> WireHeader {
        guard bytes.count >= WireProtocol.headerByteCount else {
            throw WireError.truncated
        }
        var reader = ByteReader(bytes)
        let magic = try reader.readUInt32()
        let version = try reader.readUInt16()
        let rawType = try reader.readUInt16()
        let bodyLength = try reader.readUInt32()

        guard magic == WireProtocol.magic else { throw WireError.badMagic }
        guard version == WireProtocol.version else { throw WireError.badVersion }
        guard let messageType = WireProtocol.MessageType(rawValue: rawType) else {
            throw WireError.unknownType
        }
        guard bodyLength <= WireProtocol.maxFrameBodyByteCount else {
            throw WireError.oversize
        }
        return WireHeader(magic: magic, version: version, type: messageType, bodyLength: bodyLength)
    }

    public func decodeDemand(_ body: [UInt8]) throws -> FrameDemand {
        guard body.count >= WireProtocol.demandBodyByteCount else {
            throw WireError.truncated
        }
        var reader = ByteReader(body)
        let rawPosition = try reader.readUInt32()
        let width = try reader.readUInt32()
        let height = try reader.readUInt32()
        let fps = try reader.readUInt32()
        let pixelFormat = try reader.readUInt32()

        guard width > 0, height > 0,
              width <= WireProtocol.maxDemandDimension,
              height <= WireProtocol.maxDemandDimension
        else {
            throw WireError.malformed
        }

        return FrameDemand(
            position: WireProtocol.CameraPosition(wireValue: rawPosition),
            width: Int(width),
            height: Int(height),
            fps: Int(fps),
            pixelFormat: pixelFormat
        )
    }

    public func encodeHello() -> [UInt8] {
        var writer = ByteWriter(capacity: WireProtocol.headerByteCount + WireProtocol.helloBodyByteCount)
        writer.write(WireProtocol.magic)
        writer.write(WireProtocol.version)
        writer.write(WireProtocol.MessageType.hello.rawValue)
        writer.write(UInt32(WireProtocol.helloBodyByteCount))
        writer.write(WireProtocol.magic)
        writer.write(WireProtocol.version)
        writer.write(UInt16(0))
        return writer.bytes
    }

    public func encodeDemand(_ demand: FrameDemand) -> [UInt8] {
        var writer = ByteWriter(capacity: WireProtocol.headerByteCount + WireProtocol.demandBodyByteCount)
        writer.write(WireProtocol.magic)
        writer.write(WireProtocol.version)
        writer.write(WireProtocol.MessageType.demand.rawValue)
        writer.write(UInt32(WireProtocol.demandBodyByteCount))
        writer.write(demand.position.rawValue)
        writer.write(UInt32(demand.width))
        writer.write(UInt32(demand.height))
        writer.write(UInt32(demand.fps))
        writer.write(demand.pixelFormat)
        return writer.bytes
    }

    public func encodeFrame(_ frame: EncodedFrame, sequence: UInt32) -> [UInt8] {
        let payloadLen = frame.payload.count
        let bodyLength = WireProtocol.frameHeaderByteCount + payloadLen
        var writer = ByteWriter(capacity: WireProtocol.headerByteCount + bodyLength)

        writer.write(WireProtocol.magic)
        writer.write(WireProtocol.version)
        writer.write(WireProtocol.MessageType.frame.rawValue)
        writer.write(UInt32(bodyLength))

        let wirePosition: UInt32 = (frame.position == .front) ? 2 : 1
        writer.write(wirePosition)
        writer.write(sequence)
        writer.write(frame.presentationTimeNanoseconds)
        writer.write(UInt32(frame.width))
        writer.write(UInt32(frame.height))
        writer.write(UInt32(frame.bytesPerRow))
        writer.write(frame.pixelFormat)
        writer.write(UInt32(payloadLen))
        writer.write(contentsOf: frame.payload)

        return writer.bytes
    }
}

private struct ByteWriter {
    private(set) var bytes: [UInt8] = []

    init(capacity: Int) {
        bytes.reserveCapacity(capacity)
    }

    mutating func write(_ value: UInt16) {
        bytes.append(UInt8(truncatingIfNeeded: value))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func write(_ value: UInt32) {
        bytes.append(UInt8(truncatingIfNeeded: value))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        bytes.append(UInt8(truncatingIfNeeded: value >> 16))
        bytes.append(UInt8(truncatingIfNeeded: value >> 24))
    }

    mutating func write(_ value: UInt64) {
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> shift))
        }
    }

    mutating func write(contentsOf data: [UInt8]) {
        bytes.append(contentsOf: data)
    }
}

private struct ByteReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var remaining: Int { bytes.count - offset }

    mutating func readUInt16() throws -> UInt16 {
        guard remaining >= 2 else { throw WireError.truncated }
        defer { offset += 2 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    mutating func readUInt32() throws -> UInt32 {
        guard remaining >= 4 else { throw WireError.truncated }
        defer { offset += 4 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
