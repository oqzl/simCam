@preconcurrency import CoreImage
import Foundation
import ImageIO

public enum FixtureFrameError: Error, Equatable, CustomStringConvertible {
    case unreadableImage(String)

    public var description: String {
        switch self {
        case let .unreadableImage(path):
            return "Could not decode diagnostic fixture image at path: \(path)"
        }
    }
}

/// Static image frame source used exclusively in non-UI diagnostic mode (`--fixture` / `SIMCAM_FIXTURE_PATH`).
public final class FixtureFrameSource: FrameSource, @unchecked Sendable {
    public static let defaultMaximumPixelSize = 1920

    private let image: CIImage

    public init(image: CIImage) {
        self.image = image
    }

    public convenience init(
        contentsOfPath path: String,
        maximumPixelSize: Int = FixtureFrameSource.defaultMaximumPixelSize
    ) throws {
        let url = URL(fileURLWithPath: path)
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw FixtureFrameError.unreadableImage(path)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
            throw FixtureFrameError.unreadableImage(path)
        }
        self.init(image: CIImage(cgImage: cgImage))
    }

    public func latestImage() -> CIImage? {
        image
    }
}
