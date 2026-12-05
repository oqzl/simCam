import Foundation

/// Binary wire constants matching `Shared/faux_wire.h`.
public enum WireProtocol {
    public static let magic: UInt32 = 0x4641_5558 // "FAUX"
    public static let version: UInt16 = 1
    public static let headerByteCount = 12
    public static let helloBodyByteCount = 8
    public static let demandBodyByteCount = 20
    public static let frameHeaderByteCount = 36
    public static let maxDemandDimension: UInt32 = 8192
    public static let maxFrameBodyByteCount: UInt32 = 256 * 1024 * 1024
    public static let pixelFormatBGRA32: UInt32 = 0x4247_5241 // "BGRA"

    public enum MessageType: UInt16, Sendable, Equatable {
        case hello = 1
        case demand = 2
        case frame = 3
        case bye = 4
    }

    public enum CameraPosition: UInt32, Sendable, Equatable {
        case unspecified = 0
        case back = 1
        case front = 2

        public init(wireValue: UInt32) {
            switch wireValue {
            case 2: self = .front
            case 1: self = .back
            default: self = .unspecified
            }
        }
    }
}

public struct WireHeader: Sendable, Equatable {
    public let magic: UInt32
    public let version: UInt16
    public let type: WireProtocol.MessageType
    public let bodyLength: UInt32

    public init(magic: UInt32, version: UInt16, type: WireProtocol.MessageType, bodyLength: UInt32) {
        self.magic = magic
        self.version = version
        self.type = type
        self.bodyLength = bodyLength
    }
}

public struct FrameDemand: Sendable, Equatable {
    public let position: WireProtocol.CameraPosition
    public let width: Int
    public let height: Int
    public let fps: Int
    public let pixelFormat: UInt32

    public init(position: WireProtocol.CameraPosition,
                width: Int,
                height: Int,
                fps: Int = SimCamConfig.defaultFPS,
                pixelFormat: UInt32 = WireProtocol.pixelFormatBGRA32) {
        self.position = position
        self.width = width
        self.height = height
        self.fps = fps
        self.pixelFormat = pixelFormat
    }
}

public struct EncodedFrame: Sendable, Equatable {
    public let position: WireProtocol.CameraPosition
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let presentationTimeNanoseconds: UInt64
    public let pixelFormat: UInt32
    public let payload: [UInt8]

    public init(position: WireProtocol.CameraPosition,
                width: Int,
                height: Int,
                bytesPerRow: Int,
                presentationTimeNanoseconds: UInt64,
                pixelFormat: UInt32 = WireProtocol.pixelFormatBGRA32,
                payload: [UInt8]) {
        self.position = position
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.presentationTimeNanoseconds = presentationTimeNanoseconds
        self.pixelFormat = pixelFormat
        self.payload = payload
    }
}

public enum WireError: Error, Equatable {
    case truncated
    case badMagic
    case badVersion
    case unknownType
    case oversize
    case malformed
}
