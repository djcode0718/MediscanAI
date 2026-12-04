import XCTest
import UIKit
import Vision
@testable import MediScanAI

final class VisionOCRServiceTests: XCTestCase {

    private func createTextImage(text: String, size: CGSize = CGSize(width: 600, height: 200)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 32),
                .foregroundColor: UIColor.black
            ]
            let string = NSAttributedString(string: text, attributes: attributes)
            string.draw(at: CGPoint(x: 20, y: 70))
        }
    }

    private func createBlankImage(size: CGSize = CGSize(width: 200, height: 200)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testAppleVisionTextRecognitionWithText() async throws {
        let service = AppleVisionOCRService()
        let testImage = createTextImage(text: "ASPIRIN 100MG")

        let result = try await service.recognizeText(in: testImage)

        XCTAssertTrue(result.hasText)
        XCTAssertEqual(result.status, .success)
        XCTAssertTrue(result.rawText.contains("ASPIRIN") || result.rawText.contains("100"))
        XCTAssertGreaterThan(result.lines.count, 0)
        XCTAssertGreaterThan(result.averageConfidence, 0.0)
    }

    func testAppleVisionTextRecognitionOnBlankImageReturnsEmpty() async throws {
        let service = AppleVisionOCRService()
        let blankImage = createBlankImage()

        let result = try await service.recognizeText(in: blankImage)

        XCTAssertFalse(result.hasText)
        XCTAssertEqual(result.status, .empty)
        XCTAssertEqual(result.lines.count, 0)
    }

    func testAppleVisionEmptyDataThrows() async {
        let service = AppleVisionOCRService()
        do {
            _ = try await service.recognizeText(in: Data())
            XCTFail("Expected empty data to throw")
        } catch let error as VisionOCRError {
            XCTAssertEqual(error, .emptyImageData)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testAppleVisionCorruptDataThrows() async {
        let service = AppleVisionOCRService()
        do {
            _ = try await service.recognizeText(in: Data([0xDE, 0xAD, 0xBE, 0xEF]))
            XCTFail("Expected corrupt data to throw")
        } catch let error as VisionOCRError {
            XCTAssertEqual(error, .invalidImage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMockVisionOCRService() async throws {
        let mock = MockVisionOCRService()
        let blank = createBlankImage()

        let defaultResult = try await mock.recognizeText(in: blank)
        XCTAssertEqual(mock.invocationCount, 1)
        XCTAssertTrue(defaultResult.hasText)
        XCTAssertTrue(defaultResult.rawText.contains("AMOXICILLIN"))

        // Error simulation
        mock.simulatedError = .recognitionFailed("OCR subsystem failure")
        do {
            _ = try await mock.recognizeText(in: blank)
            XCTFail("Expected mock to throw simulated error")
        } catch let error as VisionOCRError {
            XCTAssertEqual(error, .recognitionFailed("OCR subsystem failure"))
        }

        // Custom result
        mock.simulatedError = nil
        mock.simulatedResult = OCRResult.empty
        let emptyResult = try await mock.recognizeText(in: blank)
        XCTAssertFalse(emptyResult.hasText)
        XCTAssertEqual(emptyResult.status, .empty)
    }

    func testVisionOCRErrorDescriptions() {
        let invalid = VisionOCRError.invalidImage
        XCTAssertTrue(invalid.localizedDescription.contains("could not be processed"))

        let empty = VisionOCRError.emptyImageData
        XCTAssertTrue(empty.localizedDescription.contains("empty or corrupted"))

        let failed = VisionOCRError.recognitionFailed("Timeout")
        XCTAssertTrue(failed.localizedDescription.contains("Timeout"))
    }
}
