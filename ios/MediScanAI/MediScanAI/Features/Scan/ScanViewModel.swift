import Foundation
import UIKit
import SwiftUI
import PhotosUI
import os

// MARK: - Scan Flow Steps

public enum ScanStep: Equatable {
    case camera
    case processingImage
    case review
    case analyzing
    case result(AnalysisResultResponse)
    case error(String)

    public static func == (lhs: ScanStep, rhs: ScanStep) -> Bool {
        switch (lhs, rhs) {
        case (.camera, .camera): return true
        case (.processingImage, .processingImage): return true
        case (.review, .review): return true
        case (.analyzing, .analyzing): return true
        case (.result(let l), .result(let r)): return l == r
        case (.error(let l), .error(let r)): return l == r
        default: return false
        }
    }
}

// MARK: - Scan View Model

@Observable
public final class ScanViewModel: @unchecked Sendable {
    public private(set) var currentStep: ScanStep = .camera
    public private(set) var capturedImage: UIImage?
    public private(set) var processedImage: ProcessedImage?
    public var extractedText: String = ""
    public private(set) var ocrResult: OCRResult?
    public private(set) var ocrConfidence: Float = 0.0

    public var flashMode: CameraFlashMode = .auto
    public private(set) var isTorchOn: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var retryCountdown: Int?
    public private(set) var ocrDurationMs: Int? = nil

    public var selectedPhotoItem: PhotosPickerItem? {
        didSet {
            if let item = selectedPhotoItem {
                Task { @MainActor in
                    await handlePhotoSelection(item: item)
                }
            }
        }
    }

    public let cameraService: CameraServiceProtocol
    public let ocrService: VisionOCRServiceProtocol
    public let networkClient: NetworkClientProtocol
    public weak var authManager: AuthManager?

    private let logger = Logger(subsystem: "ai.mediscan.ios", category: "ScanViewModel")

    public init(
        cameraService: CameraServiceProtocol = AVFoundationCameraService(),
        ocrService: VisionOCRServiceProtocol = AppleVisionOCRService(),
        networkClient: NetworkClientProtocol,
        authManager: AuthManager? = nil
    ) {
        self.cameraService = cameraService
        self.ocrService = ocrService
        self.networkClient = networkClient
        self.authManager = authManager
    }

    // MARK: - Camera Lifecycle

    @MainActor
    public func onAppear() async {
        logger.info("Scan view appeared. Checking camera authorization...")
        if cameraService.isCameraAvailable {
            let status = cameraService.checkAuthorization()
            if status == .notDetermined {
                _ = await cameraService.requestAuthorization()
            }
            if cameraService.checkAuthorization() == .authorized && currentStep == .camera {
                await cameraService.startSession()
            }
        }
    }

    @MainActor
    public func onDisappear() async {
        logger.info("Scan view disappeared. Stopping camera session...")
        await cameraService.stopSession()
    }

    @MainActor
    public func toggleTorch() {
        do {
            let newState = !isTorchOn
            try cameraService.setTorch(enabled: newState)
            isTorchOn = newState
        } catch {
            logger.warning("Torch toggle failed: \(error.localizedDescription)")
        }
    }

    @MainActor
    public func toggleFlash() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on: flashMode = .off
        case .off: flashMode = .auto
        }
        cameraService.flashMode = flashMode
    }

    // MARK: - Capture & Image Ingestion

    @MainActor
    public func capturePhoto() async {
        guard currentStep == .camera else { return }

        logger.info("Initiating photo capture...")
        currentStep = .processingImage
        errorMessage = nil

        do {
            let rawImage = try await cameraService.capturePhoto()
            await cameraService.stopSession()
            await processAndExtract(rawImage: rawImage)
        } catch {
            logger.error("Capture failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            currentStep = .error(error.localizedDescription)
        }
    }

    @MainActor
    public func handlePhotoSelection(item: PhotosPickerItem) async {
        logger.info("Loading photo from photo library...")
        currentStep = .processingImage
        errorMessage = nil
        await cameraService.stopSession()

        do {
            let processed = try await ImageProcessor.loadFromPickerItem(item)
            self.capturedImage = processed.image
            self.processedImage = processed
            await extractText(from: processed.image)
        } catch {
            logger.error("Failed to load image from picker: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            currentStep = .error(error.localizedDescription)
        }
    }

    @MainActor
    private func processAndExtract(rawImage: UIImage) async {
        do {
            let processed = try ImageProcessor.process(image: rawImage)
            self.capturedImage = processed.image
            self.processedImage = processed
            await extractText(from: processed.image)
        } catch {
            logger.error("Image processing failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            currentStep = .error(error.localizedDescription)
        }
    }

    @MainActor
    public func extractText(from image: UIImage) async {
        let engine = OCREngineManager.shared.selectedEngine
        if engine == .paddleOCR {
            logger.info("PaddleOCR engine selected. On-device Vision OCR skipped for single backend engine execution.")
            self.ocrResult = OCRResult.empty
            self.ocrConfidence = 0.0
            self.extractedText = ""
            self.ocrDurationMs = nil
            self.currentStep = .review
            return
        }

        logger.info("Starting on-device Apple Vision OCR recognition...")
        let startTime = CFAbsoluteTimeGetCurrent()
        do {
            let result = try await ocrService.recognizeText(in: image)
            let duration = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
            self.ocrDurationMs = duration
            self.ocrResult = result
            self.ocrConfidence = result.averageConfidence
            self.extractedText = result.rawText
            self.currentStep = .review
            logger.info("Vision OCR completed in \(duration)ms. Detected lines: \(result.lines.count), avg confidence: \(result.averageConfidence)")
        } catch {
            logger.warning("OCR extraction failed, proceeding to review with empty text: \(error.localizedDescription)")
            self.ocrResult = OCRResult.empty
            self.ocrConfidence = 0.0
            self.extractedText = ""
            self.ocrDurationMs = nil
            self.currentStep = .review
        }
    }

    @MainActor
    public func retryOCR() async {
        guard let image = processedImage?.image else { return }
        currentStep = .processingImage
        await extractText(from: image)
    }

    @MainActor
    public func retake() async {
        logger.info("Retaking photo. Resetting state to camera...")
        capturedImage = nil
        processedImage = nil
        extractedText = ""
        ocrResult = nil
        ocrConfidence = 0.0
        ocrDurationMs = nil
        selectedPhotoItem = nil
        errorMessage = nil
        retryCountdown = nil
        currentStep = .camera
        await cameraService.startSession()
    }

    // MARK: - Backend Submission (POST /api/analyze)

    @MainActor
    public func submitAnalysis() async {
        guard let processed = processedImage else {
            errorMessage = "No image available to analyze."
            currentStep = .error("No image available to analyze.")
            return
        }

        currentStep = .analyzing
        errorMessage = nil
        retryCountdown = nil

        let selectedEngine = OCREngineManager.shared.selectedEngine
        let trimmedText = extractedText.trimmingCharacters(in: .whitespacesAndNewlines)

        let imageItem = MultipartFileItem(
            fieldName: "image",
            filename: "medicine_packaging.jpg",
            mimeType: "image/jpeg",
            data: processed.jpegData
        )

        // Single-engine submission: packaging text is sent in clientOcrText (never in text,
        // which is strictly reserved for clinical patient symptoms in Phase 8).
        let payload: AnalysisUploadPayload
        if selectedEngine == .appleVision {
            let clientText = trimmedText.isEmpty ? nil : trimmedText
            payload = AnalysisUploadPayload(
                text: nil,
                image: imageItem,
                audioClips: [],
                ocrEngine: "apple_vision",
                clientOcrText: clientText,
                ocrDurationMs: ocrDurationMs
            )
        } else {
            payload = AnalysisUploadPayload(
                text: nil,
                image: imageItem,
                audioClips: [],
                ocrEngine: "paddleocr",
                clientOcrText: nil,
                ocrDurationMs: nil
            )
        }

        logger.info("Submitting analysis payload [engine: \(selectedEngine.rawValue)]: imageSize=\(processed.byteSize)B, clientOcr=\(payload.clientOcrText?.count ?? 0) chars")

        do {
            let result: AnalysisResultResponse = try await networkClient.sendMultipart(
                endpoint: .analyze,
                payload: payload,
                responseType: AnalysisResultResponse.self
            )
            logger.info("Analysis completed successfully. Result ID: \(result.analysisId ?? 0)")
            currentStep = .result(result)
        } catch let apiError as APIError {
            handleSubmissionError(apiError)
        } catch {
            logger.error("Analysis submission encountered unexpected error: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            currentStep = .error(error.localizedDescription)
        }
    }

    @MainActor
    private func handleSubmissionError(_ error: APIError) {
        logger.error("Analysis submission APIError: \(error.localizedDescription)")
        switch error {
        case .unauthorized:
            authManager?.handleUnauthorized()
            errorMessage = "Your session has expired. Please log in again."
            currentStep = .error("Your session has expired. Please log in again.")

        case .rateLimited(let retryAfter, let detail):
            self.retryCountdown = retryAfter
            let msg = detail ?? "Rate limit exceeded. Please wait \(retryAfter ?? 60) seconds."
            errorMessage = msg
            currentStep = .error(msg)

        case .serviceUnavailable(let retryAfter, let detail):
            self.retryCountdown = retryAfter
            let msg = detail ?? "MediScanAI server is currently busy. Please retry shortly."
            errorMessage = msg
            currentStep = .error(msg)

        case .badRequest(let detail):
            let msg = detail ?? "Invalid request submitted."
            errorMessage = msg
            currentStep = .error(msg)

        case .timeout:
            let msg = "Clinical inference pipeline timed out. Please check your connection and retry."
            errorMessage = msg
            currentStep = .error(msg)

        case .noConnection:
            let msg = "No network connection. Please check your local Wi-Fi connection to your MacBook Air server."
            errorMessage = msg
            currentStep = .error(msg)

        default:
            errorMessage = error.localizedDescription
            currentStep = .error(error.localizedDescription)
        }
    }

    @MainActor
    public func reset() async {
        await retake()
    }
}
