@preconcurrency import CoreImage
import XCTest
@testable import SimCamCore

final class FrameCompositorTests: XCTestCase {
    func testNilImageRendersOpaqueBlackBGRA32() {
        let compositor = FrameCompositor()
        let demand = FrameDemand(position: .back, width: 4, height: 2, fps: 30)
        let frame = compositor.render(image: nil, for: demand, presentationTimeNanoseconds: 123)

        XCTAssertEqual(frame.width, 4)
        XCTAssertEqual(frame.height, 2)
        XCTAssertEqual(frame.bytesPerRow, 16)
        XCTAssertEqual(frame.payload.count, 32)
        XCTAssertEqual(frame.presentationTimeNanoseconds, 123)

        for pixel in 0..<(4 * 2) {
            let base = pixel * 4
            XCTAssertEqual(frame.payload[base], 0)
            XCTAssertEqual(frame.payload[base + 1], 0)
            XCTAssertEqual(frame.payload[base + 2], 0)
            XCTAssertEqual(frame.payload[base + 3], 255)
        }
    }

    func testSolidColorImageRendersExpectedBGRABytes() {
        let compositor = FrameCompositor()
        let redImage = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let demand = FrameDemand(position: .front, width: 8, height: 8, fps: 30)
        let frame = compositor.render(image: redImage, for: demand, presentationTimeNanoseconds: 456)

        XCTAssertEqual(frame.payload.count, 8 * 8 * 4)
        // Center pixel in BGRA32 should be high R, low B/G, opaque A.
        let centerOffset = (4 * 8 + 4) * 4
        XCTAssertLessThan(frame.payload[centerOffset], 10)     // B
        XCTAssertLessThan(frame.payload[centerOffset + 1], 10) // G
        XCTAssertGreaterThan(frame.payload[centerOffset + 2], 240) // R
        XCTAssertEqual(frame.payload[centerOffset + 3], 255)   // A
    }
}
