@preconcurrency import CoreGraphics
@preconcurrency import CoreImage
import Foundation

public protocol FrameSource: Sendable {
    func latestImage() -> CIImage?
}

/// Renders an optional `CIImage` into an aspect-preserving BGRA32 byte buffer over black.
/// When `image` is `nil`, produces an opaque black frame so the guest socket remains healthy
/// without falling back to another camera.
public final class FrameCompositor: @unchecked Sendable {
    private let context: CIContext
    private let colorSpace: CGColorSpace

    public init(
        context: CIContext = CIContext(options: [
            .workingColorSpace: NSNull(),
            .outputColorSpace: NSNull(),
        ])
    ) {
        self.context = context
        self.colorSpace = CGColorSpaceCreateDeviceRGB()
    }

    public func render(
        image: CIImage?,
        for demand: FrameDemand,
        presentationTimeNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds
    ) -> EncodedFrame {
        let width = max(2, demand.width)
        let height = max(2, demand.height)
        let bytesPerRow = width * 4
        let byteCount = bytesPerRow * height
        var payload = [UInt8](repeating: 0, count: byteCount)

        if let image, let composed = Self.fitAspectPreserving(image, width: width, height: height) {
            payload.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return }
                context.render(
                    composed,
                    toBitmap: base,
                    rowBytes: bytesPerRow,
                    bounds: CGRect(x: 0, y: 0, width: width, height: height),
                    format: .BGRA8,
                    colorSpace: colorSpace
                )
            }
        } else {
            // Opaque black in BGRA32: (B=0, G=0, R=0, A=255)
            for idx in stride(from: 3, to: byteCount, by: 4) {
                payload[idx] = 255
            }
        }

        return EncodedFrame(
            position: demand.position,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            presentationTimeNanoseconds: presentationTimeNanoseconds,
            pixelFormat: WireProtocol.pixelFormatBGRA32,
            payload: payload
        )
    }

    static func fitAspectPreserving(_ image: CIImage, width: Int, height: Int) -> CIImage? {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return nil
        }

        let targetW = CGFloat(width)
        let targetH = CGFloat(height)
        let scale = min(targetW / extent.width, targetH / extent.height)
        let scaledW = extent.width * scale
        let scaledH = extent.height * scale

        let originAligned = image.transformed(
            by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y)
        )
        let scaled = originAligned.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let offsetX = (targetW - scaledW) / 2.0
        let offsetY = (targetH - scaledH) / 2.0
        let centered = scaled.transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))

        let frameRect = CGRect(x: 0, y: 0, width: targetW, height: targetH)
        let background = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: frameRect)
        return centered.composited(over: background).cropped(to: frameRect)
    }
}
