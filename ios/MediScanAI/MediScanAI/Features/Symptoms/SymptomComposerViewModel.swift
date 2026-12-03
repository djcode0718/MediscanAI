import Foundation
import SwiftUI
import UIKit
import PhotosUI
import os

// MARK: - Analysis Target Routing

public enum AnalysisTargetRouting: String, CaseIterable, Equatable {
    case symptomOnly = "SYMPTOM_ONLY"
    case imageOnly = "IMAGE_ONLY"
    case combined = "COMBINED"

    public var title: String {
        switch self {
        case .symptomOnly: return "Symptom-Only Evaluation"
        case .imageOnly: return "Packaging-Only Inspection"
        case .combined: return "Combined Clinical Analysis"
        }
    }

    public var subtitle: String {
        switch self {
        case .symptomOnly: return "Evaluates symptoms against clinical disease monographs."
        case .imageOnly: return "Identifies packaging, approved uses, and safety warnings."
        case .combined: return "Cross-checks medicine appropriateness and contraindications against reported symptoms."
        }
    }

    public var badgeIcon: String {
        switch self {
        case .symptomOnly: return "stethoscope"
        case .imageOnly: return "pills.fill"
        case .combined: return "cross.case.fill"
        }
    }
}

// MARK: - Symptom Composer Flow Steps

public enum SymptomStep: Equatable {
    case compose
    case review
    case analyzing
    case result(AnalysisResultResponse)
    case error(String)

    public static func == (lhs: SymptomStep, rhs: SymptomStep) -> Bool {
        switch (lhs, rhs) {
        case (.compose, .compose): return true
        case (.review, .review): return true
        case (.analyzing, .analyzing): return true
        case (.result(let l), .result(let r)): return l == r
        case (.error(let l), .error(let r)): return l == r
        default: return false
        }
    }
}

// MARK: - Clinical Context Enums

public enum SymptomDuration: String, CaseIterable, Identifiable {
    case lessThan24Hours = "Less than 24 hours"
    case oneToThreeDays = "1–3 days"
    case fourToSevenDays = "4–7 days"
    case oneToTwoWeeks = "1–2 weeks"
    case moreThanTwoWeeks = "More than 2 weeks"

    public var id: String { rawValue }
}

public enum SymptomSeverity: String, CaseIterable, Identifiable {
    case mild = "Mild"
    case moderate = "Moderate"
    case severe = "Severe"

    public var id: String { rawValue }
}

// MARK: - Symptom Composer View Model

@Observable
public final class SymptomComposerViewModel: @unchecked Sendable {

    // MARK: - Limits & Constants
    public static let maxCharacterLimit: Int = 4000

    public static let standardChips: [String] = [
        "Headache",
        "Fever",
        "Cough",
        "Nausea",
        "Sore Throat",
        "Fatigue",
        "Shortness of Breath",
        "Dizziness",
        "Body Aches",
        "Chest Discomfort"
    ]

    private static let emergencyKeywords: [String] = [
        "chest pain", "chect pain", "chest pressure", "chest tightness", "chest discomfort",
        "heart attack", "myocardial infarction",
        "radiating to left arm", "radiating to arm", "pain radiating",
        "difficulty breathing", "shortness of breath", "struggling to breathe",
        "cannot breathe", "can't breathe", "cant breathe", "trouble breathing", "breathless",
        "loss of consciousness", "passed out", "unconscious", "fainted", "blackout", "syncope",
        "severe bleeding", "uncontrolled bleeding", "coughing up blood", "vomiting blood",
        "stroke", "facial drooping", "face drooping", "arm weakness", "slurred speech",
        "sudden numbness", "sudden paralysis",
        "anaphylaxis", "throat swelling", "throat closing", "swollen tongue",
        "suicide", "suicidal", "want to die"
    ]

    // MARK: - Published State
    public private(set) var currentStep: SymptomStep = .compose

    public var symptomText: String = ""
    public var selectedChips: Set<String> = []
    public var duration: SymptomDuration? = nil
    public var severity: SymptomSeverity? = nil
    public var ageText: String = ""
    public var additionalContext: String = ""

    // Unified Multimodal Image Attachment State (Stage 2)
    public private(set) var attachedImage: UIImage? = nil
    public private(set) var processedImage: ProcessedImage? = nil
    public var extractedOcrText: String = ""
    public private(set) var ocrConfidence: Float = 0.0
    public private(set) var ocrDurationMs: Int? = nil
    public private(set) var isProcessingImage: Bool = false

    public var selectedPhotoItem: PhotosPickerItem? {
        didSet {
            if let item = selectedPhotoItem {
                Task { @MainActor in
                    await attachPhoto(from: item)
                }
            }
        }
    }

    public private(set) var errorMessage: String? = nil
    public private(set) var retryCountdown: Int? = nil
    public private(set) var isSubmitting: Bool = false

    // Voice Input State (Phase 8.2)
    public private(set) var isRecordingVoice: Bool = false
    public private(set) var isTranscribingVoice: Bool = false
    public private(set) var voiceRecordingDuration: TimeInterval = 0.0
    public var activeTranscript: String? = nil
    public private(set) var voiceErrorMessage: String? = nil
    public var confirmedSpokenTranscript: String? = nil

    // MARK: - Dependencies
    public let networkClient: NetworkClientProtocol
    public weak var authManager: AuthManager?
    public let ocrService: VisionOCRServiceProtocol
    public let audioRecordingService: AudioRecordingServiceProtocol

    private let logger = Logger(subsystem: "ai.mediscan.ios", category: "SymptomComposerViewModel")
    private var durationTimer: Timer?

    // MARK: - Initialization

    @MainActor
    public init(
        networkClient: NetworkClientProtocol,
        authManager: AuthManager? = nil,
        ocrService: VisionOCRServiceProtocol = AppleVisionOCRService(),
        audioRecordingService: AudioRecordingServiceProtocol? = nil
    ) {
        self.networkClient = networkClient
        self.authManager = authManager
        self.ocrService = ocrService
        self.audioRecordingService = audioRecordingService ?? AudioRecordingService()
    }

    // MARK: - Deterministic Assembled Payload

    public var assembledPayload: String {
        var sections: [String] = []

        // 1. Reported Symptoms
        var symptomLines: [String] = []
        let trimmedText = symptomText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedText.isEmpty {
            symptomLines.append(trimmedText)
        }
        if !selectedChips.isEmpty {
            let chipsSorted = selectedChips.sorted().joined(separator: ", ")
            symptomLines.append("Selected symptoms: \(chipsSorted)")
        }

        if !symptomLines.isEmpty {
            sections.append("Reported symptoms:\n" + symptomLines.joined(separator: "\n"))
        }

        // 2. Duration
        if let duration = duration {
            sections.append("Duration: \(duration.rawValue)")
        }

        // 3. Severity
        if let severity = severity {
            sections.append("Severity: \(severity.rawValue)")
        }

        // 4. Age
        let trimmedAge = ageText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAge.isEmpty {
            sections.append("Patient age: \(trimmedAge)")
        }

        // 5. Additional Context
        let trimmedContext = additionalContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            sections.append("Additional context:\n\(trimmedContext)")
        }

        return sections.joined(separator: "\n\n")
    }

    // MARK: - Validation & Character Count

    public var assembledCharacterCount: Int {
        assembledPayload.count
    }

    public var isPayloadExceedingLimit: Bool {
        assembledCharacterCount > Self.maxCharacterLimit
    }

    public var remainingCharacters: Int {
        Self.maxCharacterLimit - assembledCharacterCount
    }

    public var hasMinimumInput: Bool {
        let hasText = !symptomText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasChips = !selectedChips.isEmpty
        let hasTranscript = !(activeTranscript?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasText || hasChips || hasTranscript
    }

    public var hasValidInput: Bool {
        hasMinimumInput || attachedImage != nil
    }

    public var targetRouting: AnalysisTargetRouting {
        let hasSymptoms = hasMinimumInput
        let hasImage = attachedImage != nil
        if hasSymptoms && hasImage {
            return .combined
        } else if hasImage {
            return .imageOnly
        } else {
            return .symptomOnly
        }
    }

    public var canProceedToReview: Bool {
        hasValidInput && !isPayloadExceedingLimit && !isProcessingImage && currentStep == .compose
    }

    public var canSubmit: Bool {
        hasValidInput && !isPayloadExceedingLimit && !isSubmitting && !isProcessingImage && (currentStep == .review || currentStep == .compose)
    }

    public var validationErrorMessage: String? {
        if isPayloadExceedingLimit {
            return "Assembled payload exceeds the 4,000 character maximum (\(assembledCharacterCount)/\(Self.maxCharacterLimit)). Please shorten your description."
        }
        return nil
    }

    // MARK: - Emergency Warning Detection

    public var hasEmergencyKeywords: Bool {
        let textToScan = [
            symptomText,
            activeTranscript ?? "",
            confirmedSpokenTranscript ?? "",
            selectedChips.joined(separator: " "),
            additionalContext
        ].joined(separator: " ").lowercased()

        // 1. Direct keyword check
        for keyword in Self.emergencyKeywords {
            if textToScan.contains(keyword) {
                return true
            }
        }

        // 2. Resilient pattern matching for clinical emergency indicators and common typos
        let patterns = [
            #"che[sc]t\s*(pain|pressure|tightness|discomfort|ache|hurt)"#,
            #"(radiat|spread|shoot)\w*\s*(to|down)?\s*(my\s*)?(left\s*)?arm"#,
            #"(can'?t|cannot|trouble|difficult|struggl\w*)\s*(to\s*)?breath"#,
            #"short(ness)?\s*of\s*breath"#,
            #"(loss\s*of\s*consciousness|passed\s*out|blackout|unconscious|fainted|syncope)"#,
            #"(stroke|facial\s*droop|arm\s*weakness|slurred\s*speech|sudden\s*numbness|sudden\s*paralysis)"#,
            #"(anaphylaxis|throat\s*clos|throat\s*swell|swollen\s*tongue)"#,
            #"(coughing\s*up\s*blood|vomiting\s*blood|severe\s*bleeding)"#,
            #"(suicid|want\s*to\s*die)"#
        ]

        for pattern in patterns {
            if textToScan.range(of: pattern, options: .regularExpression) != nil {
                return true
            }
        }

        return false
    }

    // MARK: - Chip Interaction

    public func toggleChip(_ chip: String) {
        if selectedChips.contains(chip) {
            selectedChips.remove(chip)
        } else {
            selectedChips.insert(chip)
        }
    }

    // MARK: - Navigation Transitions

    @MainActor
    public func goToReview() {
        guard canProceedToReview else { return }
        // Ensure any active transcript is committed into symptomText before review
        // so that the user explicitly reviews all submitted text on the review screen
        if let transcript = activeTranscript?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty {
            insertTranscript(replace: false)
        }
        logger.info("Proceeding to symptom review. Assembled payload length: \(self.assembledCharacterCount) chars.")
        currentStep = .review
    }

    public func backToCompose() {
        logger.info("Returning to symptom compose. Preserving all entered fields.")
        currentStep = .compose
    }

    @MainActor
    public func reset() {
        logger.info("Resetting symptom composer state.")
        symptomText = ""
        selectedChips.removeAll()
        duration = nil
        severity = nil
        ageText = ""
        additionalContext = ""
        confirmedSpokenTranscript = nil
        activeTranscript = nil
        voiceErrorMessage = nil
        isRecordingVoice = false
        isTranscribingVoice = false
        voiceRecordingDuration = 0.0
        stopDurationTimer()
        audioRecordingService.cancelRecording()
        attachedImage = nil
        processedImage = nil
        extractedOcrText = ""
        ocrConfidence = 0.0
        ocrDurationMs = nil
        selectedPhotoItem = nil
        isProcessingImage = false
        errorMessage = nil
        retryCountdown = nil
        isSubmitting = false
        currentStep = .compose
    }

    // MARK: - Image Attachment & Vision OCR (Stage 2)

    @MainActor
    public func attachPhoto(from item: PhotosPickerItem) async {
        logger.info("Loading attached medicine photo from PhotosPicker...")
        isProcessingImage = true
        defer { isProcessingImage = false }
        do {
            let processed = try await ImageProcessor.loadFromPickerItem(item)
            self.attachedImage = processed.image
            self.processedImage = processed
            await runOCR(on: processed.image)
        } catch {
            logger.error("Failed to load attached image from picker: \(error.localizedDescription)")
            errorMessage = "Could not load image: \(error.localizedDescription)"
        }
    }

    @MainActor
    public func attachImage(_ rawImage: UIImage) async {
        logger.info("Processing captured medicine photo...")
        isProcessingImage = true
        defer { isProcessingImage = false }
        do {
            let processed = try ImageProcessor.process(image: rawImage)
            self.attachedImage = processed.image
            self.processedImage = processed
            await runOCR(on: processed.image)
        } catch {
            logger.error("Failed to process attached photo: \(error.localizedDescription)")
            errorMessage = "Image processing failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    public func removeAttachedImage() {
        logger.info("Removing attached medicine photo.")
        attachedImage = nil
        processedImage = nil
        extractedOcrText = ""
        ocrConfidence = 0.0
        ocrDurationMs = nil
        selectedPhotoItem = nil
    }

    @MainActor
    public func runOCR(on image: UIImage) async {
        let engine = OCREngineManager.shared.selectedEngine
        if engine == .paddleOCR {
            logger.info("PaddleOCR engine selected. On-device Vision OCR skipped for single backend engine execution.")
            self.extractedOcrText = ""
            self.ocrConfidence = 0.0
            self.ocrDurationMs = nil
            return
        }

        logger.info("Running on-device Apple Vision OCR on attached medicine image...")
        let startTime = CFAbsoluteTimeGetCurrent()
        do {
            let result = try await ocrService.recognizeText(in: image)
            let duration = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
            self.ocrDurationMs = duration
            self.ocrConfidence = result.averageConfidence
            self.extractedOcrText = result.rawText
            logger.info("Vision OCR completed in \(duration)ms. Extracted \(result.rawText.count) chars.")
        } catch {
            logger.warning("Vision OCR failed on attached image: \(error.localizedDescription)")
            self.extractedOcrText = ""
            self.ocrConfidence = 0.0
            self.ocrDurationMs = nil
        }
    }

    // MARK: - Phase 8.2 Voice Recording & Transcription Controls

    @MainActor
    public func startVoiceRecording() async {
        logger.info("Starting voice recording session...")
        voiceErrorMessage = nil
        let perm = audioRecordingService.checkPermission()
        if perm == .notDetermined {
            let granted = await audioRecordingService.requestPermission()
            if !granted {
                voiceErrorMessage = "Microphone access has not been granted. Please enable microphone access in Settings."
                return
            }
        } else if perm != .authorized {
            voiceErrorMessage = "Microphone access has not been granted. Please enable microphone access in Settings."
            return
        }

        do {
            try audioRecordingService.startRecording()
            isRecordingVoice = true
            voiceRecordingDuration = 0.0
            startDurationTimer()
        } catch {
            logger.error("Failed to start voice recording: \(error.localizedDescription)")
            voiceErrorMessage = error.localizedDescription
            isRecordingVoice = false
            stopDurationTimer()
        }
    }

    @MainActor
    public func pauseVoiceRecording() {
        audioRecordingService.pauseRecording()
        stopDurationTimer()
    }

    @MainActor
    public func resumeVoiceRecording() {
        do {
            try audioRecordingService.resumeRecording()
            startDurationTimer()
        } catch {
            voiceErrorMessage = "Could not resume recording: \(error.localizedDescription)"
        }
    }

    @MainActor
    public func stopVoiceRecordingAndTranscribe() async {
        logger.info("Stopping voice recording and transcribing...")
        stopDurationTimer()
        isRecordingVoice = false
        guard let url = audioRecordingService.stopRecording() else {
            voiceErrorMessage = "No recorded audio found."
            return
        }

        guard let audioData = try? Data(contentsOf: url), !audioData.isEmpty else {
            audioRecordingService.cleanupRecording(at: url)
            voiceErrorMessage = "Recorded audio file is empty or missing."
            return
        }

        // Cleanup local file immediately after reading
        audioRecordingService.cleanupRecording(at: url)

        isTranscribingVoice = true
        voiceErrorMessage = nil
        defer { isTranscribingVoice = false }

        do {
            let response = try await networkClient.transcribeAudio(fileData: audioData, filename: "symptom_voice.m4a")
            self.activeTranscript = response.text
            logger.info("Voice transcription received (\(response.text.count) chars, infer: \(response.inferenceMs)ms).")
        } catch {
            logger.error("Audio transcription failed: \(error.localizedDescription)")
            self.voiceErrorMessage = "Transcription failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    public func cancelVoiceRecording() {
        logger.info("Cancelling voice recording.")
        stopDurationTimer()
        audioRecordingService.cancelRecording()
        isRecordingVoice = false
        voiceRecordingDuration = 0.0
    }

    @MainActor
    public func insertTranscript(replace: Bool) {
        guard let transcript = activeTranscript?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty else {
            activeTranscript = nil
            return
        }

        confirmedSpokenTranscript = transcript
        if replace {
            symptomText = transcript
        } else {
            let current = symptomText.trimmingCharacters(in: .whitespacesAndNewlines)
            if current.isEmpty {
                symptomText = transcript
            } else if !current.contains(transcript) {
                // Prevent duplicate insertion if transcript is already present in symptom text
                symptomText = "\(current)\n\nAdditional spoken details:\n\(transcript)"
            }
        }
        activeTranscript = nil
        voiceErrorMessage = nil
        logger.info("Transcript inserted into symptom text. Replace: \(replace)")
    }

    @MainActor
    public func discardTranscript() {
        activeTranscript = nil
        voiceErrorMessage = nil
    }

    private func startDurationTimer() {
        stopDurationTimer()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                if self.isRecordingVoice {
                    self.voiceRecordingDuration = self.audioRecordingService.recordingDuration
                }
            }
        }
    }

    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
    }

    public func mergeTranscript(_ transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        confirmedSpokenTranscript = trimmed
        let currentTrimmed = symptomText.trimmingCharacters(in: .whitespacesAndNewlines)
        if currentTrimmed.isEmpty {
            symptomText = trimmed
        } else {
            symptomText = currentTrimmed + "\n\nSpoken details: " + trimmed
        }
        logger.info("Merged transcript into symptom text. New length: \(self.symptomText.count)")
    }

    // MARK: - Backend Submission (POST /api/analyze Unified Multimodal)

    @MainActor
    public func submitAnalysis() async {
        guard canSubmit else {
            if !hasValidInput {
                errorMessage = "Please describe your symptoms or attach a medicine packaging photo."
            } else if isPayloadExceedingLimit {
                errorMessage = "Input exceeds 4,000 character limit. Please shorten your description."
            }
            return
        }

        // Prevent duplicate concurrent submissions
        guard !isSubmitting else { return }

        // Automatically incorporate confirmed voice transcript if present
        if let transcript = activeTranscript?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty {
            if symptomText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                symptomText = transcript
            } else {
                symptomText = "\(symptomText)\n\nAdditional spoken details:\n\(transcript)"
            }
            confirmedSpokenTranscript = transcript
            activeTranscript = nil
        }

        isSubmitting = true
        currentStep = .analyzing
        errorMessage = nil
        retryCountdown = nil

        let routing = targetRouting
        let selectedEngine = OCREngineManager.shared.selectedEngine

        let symptomsText = hasMinimumInput ? assembledPayload : nil

        let imageItem: MultipartFileItem?
        if let processed = processedImage {
            imageItem = MultipartFileItem(
                fieldName: "image",
                filename: "medicine_packaging.jpg",
                mimeType: "image/jpeg",
                data: processed.jpegData
            )
        } else {
            imageItem = nil
        }

        let clientOcrText: String?
        if selectedEngine == .appleVision && imageItem != nil {
            let trimmed = extractedOcrText.trimmingCharacters(in: .whitespacesAndNewlines)
            clientOcrText = trimmed.isEmpty ? nil : trimmed
        } else {
            clientOcrText = nil
        }

        let payload = AnalysisUploadPayload(
            text: symptomsText,
            image: imageItem,
            audioClips: [],
            ocrEngine: selectedEngine == .appleVision ? "apple_vision" : "paddleocr",
            clientOcrText: clientOcrText,
            ocrDurationMs: selectedEngine == .appleVision ? ocrDurationMs : nil
        )

        logger.info("Submitting unified multimodal analysis [Routing: \(routing.rawValue), Symptoms: \(symptomsText?.count ?? 0) chars, HasImage: \(imageItem != nil), ClientOCR: \(clientOcrText?.count ?? 0) chars]")

        do {
            var result: AnalysisResultResponse = try await networkClient.sendMultipart(
                endpoint: .analyze,
                payload: payload,
                responseType: AnalysisResultResponse.self
            )

            // Ensure fallback modality tagging if missing from legacy response
            if result.modality == nil {
                let defaultModality = routing == .symptomOnly ? "text" : (routing == .imageOnly ? "image" : "multimodal")
                result = AnalysisResultResponse(
                    card: result.card,
                    meta: result.meta,
                    analysisId: result.analysisId,
                    timings: result.timings,
                    structuredReport: result.structuredReport,
                    modality: defaultModality,
                    analysisIntent: routing.rawValue
                )
            }

            logger.info("Unified analysis completed successfully. Analysis ID: \(result.analysisId ?? 0)")
            self.isSubmitting = false
            self.currentStep = .result(result)
        } catch let apiError as APIError {
            self.isSubmitting = false
            handleSubmissionError(apiError)
        } catch {
            self.isSubmitting = false
            logger.error("Unified analysis encountered unexpected error: \(error.localizedDescription)")
            self.errorMessage = error.localizedDescription
            self.currentStep = .error(error.localizedDescription)
        }
    }

    // MARK: - Error Handling

    @MainActor
    private func handleSubmissionError(_ error: APIError) {
        logger.error("Symptom analysis submission APIError: \(error.localizedDescription)")
        switch error {
        case .unauthorized:
            authManager?.handleUnauthorized()
            let msg = "Your session has expired. Please log in again."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .rateLimited(let retryAfter, let detail):
            self.retryCountdown = retryAfter
            let msg = detail ?? "Rate limit exceeded. Please wait \(retryAfter ?? 60) seconds."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .serviceUnavailable(let retryAfter, let detail):
            self.retryCountdown = retryAfter
            let msg = detail ?? "MediScanAI server is busy. Please retry shortly."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .badRequest(let detail):
            let msg = detail ?? "Invalid symptom request submitted."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .timeout:
            let msg = "Clinical inference pipeline timed out. Please check your connection and retry."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .noConnection:
            let msg = "No network connection. Please check your connection to the MediScanAI server."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .serverError(let statusCode, let detail):
            let msg = detail ?? "Server error (\(statusCode)). Please try again later."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .decodingError(let detail):
            let msg = "Failed to parse analysis response: \(detail)"
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .invalidURL, .invalidResponse:
            let msg = "Network communication error. Please try again."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .forbidden(let detail):
            let msg = detail ?? "You do not have permission to perform this analysis."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .notFound(let detail):
            let msg = detail ?? "The requested resource was not found."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .unprocessableEntity(let detail):
            let msg = detail ?? "Validation error. Please verify your symptom details."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .cancelled:
            let msg = "Analysis request was cancelled."
            self.errorMessage = msg
            self.currentStep = .error(msg)

        case .unknown(let message):
            self.errorMessage = message
            self.currentStep = .error(message)
        }
    }
}
