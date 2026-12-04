import Foundation
import UIKit
import Vision

// MARK: - Recognized Text Line

public struct RecognizedTextLine: Equatable, Sendable {
    public let text: String
    public let confidence: Float
    public let boundingBox: CGRect // Normalized coordinates in 0...1 space

    public init(text: String, confidence: Float, boundingBox: CGRect) {
        self.text = text
        self.confidence = confidence
        self.boundingBox = boundingBox
    }
}

// MARK: - OCR Status

public enum OCRStatus: Equatable, Sendable {
    case idle
    case recognizing
    case success
    case empty
    case failed(String)
}

// MARK: - OCR Result

public struct OCRResult: Equatable, Sendable {
    public let rawText: String
    public let lines: [RecognizedTextLine]
    public let averageConfidence: Float
    public let status: OCRStatus

    public init(
        rawText: String,
        lines: [RecognizedTextLine],
        averageConfidence: Float,
        status: OCRStatus
    ) {
        self.rawText = rawText
        self.lines = lines
        self.averageConfidence = averageConfidence
        self.status = status
    }

    public static var empty: OCRResult {
        OCRResult(rawText: "", lines: [], averageConfidence: 0.0, status: .empty)
    }

    public var hasText: Bool {
        !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - Vision OCR Errors

public enum VisionOCRError: LocalizedError, Equatable {
    case invalidImage
    case emptyImageData
    case recognitionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "The image could not be processed for text recognition."
        case .emptyImageData:
            return "Image data is empty or corrupted."
        case .recognitionFailed(let detail):
            return "Vision text recognition failed: \(detail)"
        }
    }
}

// MARK: - Vision OCR Service Protocol

public protocol VisionOCRServiceProtocol: Sendable {
    func recognizeText(in image: UIImage) async throws -> OCRResult
    func recognizeText(in data: Data) async throws -> OCRResult
}

// MARK: - Production Vision OCR Service

public final class AppleVisionOCRService: VisionOCRServiceProtocol {
    public init() {}

    public func recognizeText(in image: UIImage) async throws -> OCRResult {
        guard let cgImage = image.cgImage else {
            throw VisionOCRError.invalidImage
        }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: VisionOCRError.recognitionFailed(error.localizedDescription))
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: OCRResult.empty)
                    return
                }

                var recognizedLines: [RecognizedTextLine] = []
                var totalConfidence: Float = 0.0

                for observation in observations {
                    if let candidate = observation.topCandidates(1).first {
                        let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { continue }

                        recognizedLines.append(
                            RecognizedTextLine(
                                text: text,
                                confidence: candidate.confidence,
                                boundingBox: observation.boundingBox
                            )
                        )
                        totalConfidence += candidate.confidence
                    }
                }

                if recognizedLines.isEmpty {
                    continuation.resume(returning: OCRResult.empty)
                    return
                }

                let rawText = recognizedLines.map(\.text).joined(separator: "\n")
                let avgConfidence = totalConfidence / Float(recognizedLines.count)

                let result = OCRResult(
                    rawText: rawText,
                    lines: recognizedLines,
                    averageConfidence: avgConfidence,
                    status: .success
                )
                continuation.resume(returning: result)
            }

            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: VisionOCRError.recognitionFailed(error.localizedDescription))
            }
        }
    }

    public func recognizeText(in data: Data) async throws -> OCRResult {
        guard !data.isEmpty else {
            throw VisionOCRError.emptyImageData
        }
        guard let image = UIImage(data: data) else {
            throw VisionOCRError.invalidImage
        }
        return try await recognizeText(in: image)
    }
}

// MARK: - Mock Vision OCR Service for Unit Tests

public final class MockVisionOCRService: VisionOCRServiceProtocol, @unchecked Sendable {
    public var simulatedResult: OCRResult?
    public var simulatedError: VisionOCRError?
    public var invocationCount: Int = 0

    public init(simulatedResult: OCRResult? = nil, simulatedError: VisionOCRError? = nil) {
        self.simulatedResult = simulatedResult
        self.simulatedError = simulatedError
    }

    public func recognizeText(in image: UIImage) async throws -> OCRResult {
        invocationCount += 1
        if let error = simulatedError {
            throw error
        }
        if let result = simulatedResult {
            return result
        }
        return OCRResult(
            rawText: "AMOXICILLIN 500MG CAPSULES\nTAKE ONE THREE TIMES DAILY",
            lines: [
                RecognizedTextLine(text: "AMOXICILLIN 500MG CAPSULES", confidence: 0.98, boundingBox: .zero),
                RecognizedTextLine(text: "TAKE ONE THREE TIMES DAILY", confidence: 0.95, boundingBox: .zero)
            ],
            averageConfidence: 0.965,
            status: .success
        )
    }

    public func recognizeText(in data: Data) async throws -> OCRResult {
        guard !data.isEmpty else {
            throw VisionOCRError.emptyImageData
        }
        guard let image = UIImage(data: data) else {
            throw VisionOCRError.invalidImage
        }
        return try await recognizeText(in: image)
    }
}
