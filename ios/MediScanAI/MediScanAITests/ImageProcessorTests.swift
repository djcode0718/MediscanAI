import XCTest
import UIKit
@testable import MediScanAI

final class ImageProcessorTests: XCTestCase {

    private func createTestImage(width: CGFloat, height: CGFloat, color: UIColor = .blue) -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testProcessValidImage() throws {
        let sourceImage = createTestImage(width: 800, height: 600)
        let processed = try ImageProcessor.process(image: sourceImage)

        XCTAssertEqual(processed.width, 800)
        XCTAssertEqual(processed.height, 600)
        XCTAssertGreaterThan(processed.byteSize, 100)
        XCTAssertLessThanOrEqual(processed.byteSize, ImageProcessor.maxUploadBytes)
        XCTAssertEqual(processed.jpegData.count, processed.byteSize)
    }

    func testDownscaleOversizedImage() throws {
        let oversized = createTestImage(width: 4000, height: 3000)
        let processed = try ImageProcessor.process(image: oversized)

        XCTAssertLessThanOrEqual(CGFloat(processed.width), ImageProcessor.maxDimension)
        XCTAssertLessThanOrEqual(CGFloat(processed.height), ImageProcessor.maxDimension)

        // Aspect ratio (4000/3000 = 1.333...) should be preserved
        let ratio = Double(processed.width) / Double(processed.height)
        XCTAssertEqual(ratio, 4.0 / 3.0, accuracy: 0.05)
    }

    func testPortraitOversizedImage() throws {
        let portraitOversized = createTestImage(width: 2400, height: 4800)
        let processed = try ImageProcessor.process(image: portraitOversized)

        XCTAssertLessThanOrEqual(CGFloat(processed.width), ImageProcessor.maxDimension)
        XCTAssertEqual(CGFloat(processed.height), ImageProcessor.maxDimension)
    }

    func testFixOrientation() {
        let original = createTestImage(width: 200, height: 100)
        guard let cgImage = original.cgImage else {
            XCTFail("Could not get CGImage")
            return
        }
        let rotated = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        XCTAssertEqual(rotated.imageOrientation, .right)

        let fixed = ImageProcessor.fixOrientation(of: rotated)
        XCTAssertEqual(fixed.imageOrientation, .up)
    }

    func testProcessDataValid() throws {
        let original = createTestImage(width: 400, height: 400)
        guard let data = original.jpegData(compressionQuality: 0.8) else {
            XCTFail("Failed to generate test JPEG")
            return
        }

        let processed = try ImageProcessor.process(data: data)
        XCTAssertEqual(processed.width, 400)
        XCTAssertEqual(processed.height, 400)
        XCTAssertGreaterThan(processed.byteSize, 0)
    }

    func testProcessDataCorruptFails() {
        let corruptData = Data([0x00, 0x01, 0x02, 0x03]) // less than 8 bytes
        XCTAssertThrowsError(try ImageProcessor.process(data: corruptData)) { error in
            XCTAssertEqual(error as? ImageProcessingError, .invalidImageData)
        }

        let nonImageData = "This is not an image at all".data(using: .utf8)!
        XCTAssertThrowsError(try ImageProcessor.process(data: nonImageData)) { error in
            XCTAssertEqual(error as? ImageProcessingError, .invalidImageData)
        }
    }

    func testImageProcessingErrorDescriptions() {
        let empty = ImageProcessingError.emptyImage
        XCTAssertTrue(empty.localizedDescription.contains("zero dimensions"))

        let invalid = ImageProcessingError.invalidImageData
        XCTAssertTrue(invalid.localizedDescription.contains("corrupt"))

        let tooLarge = ImageProcessingError.imageTooLarge(15 * 1024 * 1024)
        XCTAssertTrue(tooLarge.localizedDescription.contains("15.0 MB"))
        XCTAssertTrue(tooLarge.localizedDescription.contains("10 MB"))

        let compFail = ImageProcessingError.compressionFailed
        XCTAssertTrue(compFail.localizedDescription.contains("compress"))

        let decFail = ImageProcessingError.decodingFailed
        XCTAssertTrue(decFail.localizedDescription.contains("decode"))
    }
}
