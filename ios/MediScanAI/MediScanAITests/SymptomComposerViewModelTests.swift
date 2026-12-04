import XCTest
import SwiftUI
@testable import MediScanAI

// MARK: - Symptom Composer View Model Tests (Phase 8.1)

final class SymptomComposerViewModelTests: XCTestCase {

    private var mockTransport: MockNetworkTransport!
    private var networkClient: NetworkClient!
    private var authProvider: InMemoryAuthorizationHeaderProvider!

    override func setUp() {
        super.setUp()
        mockTransport = MockNetworkTransport()
        authProvider = InMemoryAuthorizationHeaderProvider()
        authProvider.setToken("mock-test-auth-token-123")
        networkClient = NetworkClient(transport: mockTransport, authProvider: authProvider)
    }

    override func tearDown() {
        mockTransport = nil
        networkClient = nil
        authProvider = nil
        super.tearDown()
    }

    private func makeSuccessResponse(id: Int = 801) -> Data {
        let json = """
        {
            "analysis_id": \(id),
            "verdict": "Migraine Assessment — Suitable",
            "card": {
                "user_text": "Reported symptoms:\\nThrobbing headache",
                "ocr_text": null,
                "llm_output": "Clinical assessment indicates tension/migraine profile.",
                "retrieved": {
                    "diseases": [
                        {
                            "key": "D001",
                            "score": 0.95,
                            "preview": { "disease": "Migraine" },
                            "channel": "diseases"
                        }
                    ],
                    "drugs": [
                        {
                            "key": "DRUG001",
                            "score": 0.92,
                            "preview": { "generic_name": "Sumatriptan" },
                            "channel": "drugs"
                        }
                    ]
                },
                "structured_report": {
                    "medicine_name": "Sumatriptan",
                    "suitability_state": "SUITABLE",
                    "suitability_explanation": "First-line migraine abortive therapy.",
                    "general_uses": ["Acute migraine attacks with or without aura"],
                    "safety_warnings": ["Contraindicated in ischemic cardiac disease"]
                }
            },
            "meta": {
                "ocr_status": "SUCCESS",
                "fast_path": false
            },
            "timings": {
                "total_duration_ms": 1200
            }
        }
        """
        return json.data(using: .utf8)!
    }

    // MARK: - 1. Empty and Whitespace-Only Input Validation

    @MainActor
    func testEmptyAndWhitespaceInputValidation() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Initially empty
        XCTAssertEqual(vm.currentStep, .compose)
        XCTAssertFalse(vm.hasMinimumInput)
        XCTAssertFalse(vm.canProceedToReview)
        XCTAssertFalse(vm.canSubmit)

        // Whitespace only in text
        vm.symptomText = "   \n\t  "
        XCTAssertFalse(vm.hasMinimumInput)
        XCTAssertFalse(vm.canProceedToReview)
        XCTAssertFalse(vm.canSubmit)

        // Transition should be rejected
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .compose)
    }

    // MARK: - 2. Valid Text Input

    @MainActor
    func testValidTextInput() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Persistent throbbing headache behind the left eye."

        XCTAssertTrue(vm.hasMinimumInput)
        XCTAssertTrue(vm.canProceedToReview)
        XCTAssertNil(vm.validationErrorMessage)
        XCTAssertTrue(vm.assembledPayload.contains("Persistent throbbing headache behind the left eye."))

        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .review)
        XCTAssertTrue(vm.canSubmit)
    }

    // MARK: - 3. 4,000-Character Boundary

    @MainActor
    func test4000CharacterBoundary() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Prefix "Reported symptoms:\n" is 19 characters
        let prefixCount = "Reported symptoms:\n".count
        let exactCount = SymptomComposerViewModel.maxCharacterLimit - prefixCount
        vm.symptomText = String(repeating: "a", count: exactCount)

        XCTAssertEqual(vm.assembledCharacterCount, SymptomComposerViewModel.maxCharacterLimit)
        XCTAssertFalse(vm.isPayloadExceedingLimit)
        XCTAssertEqual(vm.remainingCharacters, 0)
        XCTAssertTrue(vm.canProceedToReview)
        XCTAssertNil(vm.validationErrorMessage)
    }

    // MARK: - 4. Rejection of Assembled Payloads Exceeding 4,000 Characters

    @MainActor
    func testRejectionOfAssembledPayloadExceeding4000Characters() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = String(repeating: "x", count: 4050)

        XCTAssertTrue(vm.isPayloadExceedingLimit)
        XCTAssertLessThan(vm.remainingCharacters, 0)
        XCTAssertFalse(vm.canProceedToReview)
        XCTAssertFalse(vm.canSubmit)
        XCTAssertNotNil(vm.validationErrorMessage)
        XCTAssertTrue(vm.validationErrorMessage!.contains("exceeds the 4,000 character maximum"))

        // Cannot navigate to review
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .compose)
    }

    // MARK: - 5. Chip Selection and Deselection

    @MainActor
    func testChipSelectionAndDeselection() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Select chip alone without typing text
        vm.toggleChip("Headache")
        XCTAssertTrue(vm.selectedChips.contains("Headache"))
        XCTAssertTrue(vm.hasMinimumInput)
        XCTAssertTrue(vm.canProceedToReview)
        XCTAssertTrue(vm.assembledPayload.contains("Selected symptoms: Headache"))

        // Add second chip
        vm.toggleChip("Fever")
        XCTAssertEqual(vm.selectedChips.count, 2)
        XCTAssertTrue(vm.assembledPayload.contains("Fever, Headache"))

        // Deselect first chip
        vm.toggleChip("Headache")
        XCTAssertFalse(vm.selectedChips.contains("Headache"))
        XCTAssertTrue(vm.selectedChips.contains("Fever"))
        XCTAssertTrue(vm.assembledPayload.contains("Selected symptoms: Fever"))

        // Deselect remaining chip -> back to empty
        vm.toggleChip("Fever")
        XCTAssertTrue(vm.selectedChips.isEmpty)
        XCTAssertFalse(vm.hasMinimumInput)
    }

    // MARK: - 6. Context Field Assembly

    @MainActor
    func testContextFieldAssembly() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Mild productive cough with clear phlegm."
        vm.toggleChip("Cough")
        vm.duration = .fourToSevenDays
        vm.severity = .moderate
        vm.ageText = "42"
        vm.additionalContext = "History of seasonal allergic rhinitis. No known drug allergies."

        let payload = vm.assembledPayload

        XCTAssertTrue(payload.contains("Reported symptoms:\nMild productive cough with clear phlegm.\nSelected symptoms: Cough"))
        XCTAssertTrue(payload.contains("Duration: 4–7 days"))
        XCTAssertTrue(payload.contains("Severity: Moderate"))
        XCTAssertTrue(payload.contains("Patient age: 42"))
        XCTAssertTrue(payload.contains("Additional context:\nHistory of seasonal allergic rhinitis. No known drug allergies."))
    }

    // MARK: - 7. Emergency Notice Detection

    @MainActor
    func testEmergencyNoticeDetection() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Non-emergency input
        vm.symptomText = "Mild headache after staring at computer screen."
        XCTAssertFalse(vm.hasEmergencyKeywords)

        // Emergency input in description
        vm.symptomText = "Sudden severe chest pain radiating down left arm with sweating."
        XCTAssertTrue(vm.hasEmergencyKeywords)

        // Notice does NOT block review or submission
        XCTAssertTrue(vm.canProceedToReview)
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .review)
        XCTAssertTrue(vm.canSubmit)

        // Emergency keyword in chip
        vm.symptomText = "Feeling unwell."
        vm.toggleChip("Shortness of Breath")
        XCTAssertTrue(vm.hasEmergencyKeywords)

        // Emergency keyword in additional context
        vm.selectedChips.removeAll()
        vm.symptomText = "Headache."
        vm.additionalContext = "Patient experienced a transient loss of consciousness yesterday."
        XCTAssertTrue(vm.hasEmergencyKeywords)

        // Resilient typo and radiation matching (Phase 8.1.1 defect resolution)
        vm.additionalContext = ""
        vm.symptomText = "Inhave sudden severe chect pain radiating to left arm"
        XCTAssertTrue(vm.hasEmergencyKeywords, "Typo 'chect pain' and 'radiating to left arm' must trigger emergency detection")

        vm.symptomText = "I can't breathe and feel like passed out"
        XCTAssertTrue(vm.hasEmergencyKeywords, "Colloquial breathlessness and blackout must trigger emergency detection")
    }

    // MARK: - 8. Review/Edit State Retention

    @MainActor
    func testReviewEditStateRetention() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Throbbing right-sided migraine."
        vm.toggleChip("Nausea")
        vm.duration = .oneToThreeDays
        vm.severity = .severe
        vm.ageText = "29"
        vm.additionalContext = "Taking daily multivitamin."

        // Go to review
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .review)

        // Return to compose
        vm.backToCompose()
        XCTAssertEqual(vm.currentStep, .compose)

        // All fields strictly preserved
        XCTAssertEqual(vm.symptomText, "Throbbing right-sided migraine.")
        XCTAssertTrue(vm.selectedChips.contains("Nausea"))
        XCTAssertEqual(vm.duration, .oneToThreeDays)
        XCTAssertEqual(vm.severity, .severe)
        XCTAssertEqual(vm.ageText, "29")
        XCTAssertEqual(vm.additionalContext, "Taking daily multivitamin.")
    }

    // MARK: - 9. Correct Text-Only API Payload

    @MainActor
    func testCorrectTextOnlyAPIPayload() async throws {
        var capturedEndpoint: APIEndpoint?
        var capturedBodyData: Data?

        mockTransport.handler = { request in
            capturedBodyData = request.httpBody
            let responseData = self.makeSuccessResponse(id: 999)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Continuous dry cough for 3 days."
        vm.duration = .oneToThreeDays
        vm.severity = .mild

        vm.goToReview()
        await vm.submitAnalysis()

        XCTAssertFalse(vm.isSubmitting)
        if case .result(let result) = vm.currentStep {
            XCTAssertEqual(result.analysisId, 999)
            XCTAssertEqual(result.modality, "text")
            XCTAssertEqual(result.structuredReport?.medicineName, "Sumatriptan")
        } else {
            XCTFail("Expected .result step, got \(vm.currentStep)")
        }
    }

    // MARK: - 10. Double-Submission Prevention

    @MainActor
    func testDoubleSubmissionPrevention() async {
        let expectation1 = expectation(description: "First request finishes")
        var callCount = 0

        mockTransport.handler = { request in
            callCount += 1
            let responseData = self.makeSuccessResponse(id: 101)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Mild fever and body aches."
        vm.goToReview()

        // Submit first request
        let task1 = Task {
            await vm.submitAnalysis()
            expectation1.fulfill()
        }

        // Concurrent submission attempt immediately after
        let task2 = Task {
            await vm.submitAnalysis()
        }

        await fulfillment(of: [expectation1], timeout: 5.0)
        _ = await (task1.value, task2.value)

        // Only one network dispatch occurred
        XCTAssertEqual(callCount, 1)
    }

    // MARK: - 11. API Failure Handling

    @MainActor
    func testAPIFailureUnauthorized() async {
        mockTransport.handler = { request in
            let errorJson = "{\"detail\":\"Invalid or expired credentials\"}".data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (errorJson, response)
        }

        let authManager = AuthManager(networkClient: networkClient)
        let vm = SymptomComposerViewModel(networkClient: networkClient, authManager: authManager)
        vm.symptomText = "Fever and chills."
        vm.goToReview()

        await vm.submitAnalysis()

        XCTAssertFalse(vm.isSubmitting)
        if case .error(let msg) = vm.currentStep {
            XCTAssertTrue(msg.contains("session has expired") || msg.contains("log in"))
        } else {
            XCTFail("Expected .error step")
        }
    }

    @MainActor
    func testAPIFailureRateLimited() async {
        mockTransport.handler = { request in
            let errorJson = "{\"detail\":\"Daily Groq token quota exhausted\"}".data(using: .utf8)!
            let headers = ["Retry-After": "30"]
            let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: headers)!
            return (errorJson, response)
        }

        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Sinus pressure."
        vm.goToReview()

        await vm.submitAnalysis()

        XCTAssertEqual(vm.retryCountdown, 30)
        if case .error(let msg) = vm.currentStep {
            XCTAssertTrue(msg.contains("Daily Groq token quota") || msg.contains("Rate limit exceeded"))
        } else {
            XCTFail("Expected .error step")
        }
    }

    @MainActor
    func testAPIFailureServerError() async {
        mockTransport.handler = { request in
            let errorJson = "{\"detail\":\"Internal inference pipeline failure\"}".data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (errorJson, response)
        }

        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Stomach pain."
        vm.goToReview()

        await vm.submitAnalysis()

        if case .error(let msg) = vm.currentStep {
            XCTAssertTrue(msg.contains("Server error (500)") || msg.contains("Internal inference"))
        } else {
            XCTFail("Expected .error step")
        }
    }

    // MARK: - 12. Phase 8.2 Voice Extension Hook

    @MainActor
    func testPhase82VoiceMergeTranscriptHook() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Merging into empty text
        vm.mergeTranscript("I feel dizzy when standing up.")
        XCTAssertEqual(vm.symptomText, "I feel dizzy when standing up.")
        XCTAssertEqual(vm.confirmedSpokenTranscript, "I feel dizzy when standing up.")

        // Merging into existing text
        vm.mergeTranscript("Also feeling lightheaded.")
        XCTAssertEqual(vm.symptomText, "I feel dizzy when standing up.\n\nSpoken details: Also feeling lightheaded.")
    }

    // MARK: - 13. Unified Multimodal Routing & Attachment Tests (Stage 2)

    private func createTestImage() -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100))
        return renderer.image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }
    }

    @MainActor
    func testUnifiedRoutingDeterministicLogic() async {
        let mockOCR = MockVisionOCRService()
        mockOCR.simulatedResult = OCRResult(rawText: "Paracetamol 500mg", lines: [], averageConfidence: 0.95, status: .success)
        let vm = SymptomComposerViewModel(networkClient: networkClient, ocrService: mockOCR)

        // 1. Initial empty state
        XCTAssertFalse(vm.hasValidInput)
        XCTAssertEqual(vm.targetRouting, .symptomOnly)

        // 2. Text only -> SYMPTOM_ONLY
        vm.symptomText = "Fever and mild headache"
        XCTAssertTrue(vm.hasValidInput)
        XCTAssertEqual(vm.targetRouting, .symptomOnly)

        // 3. Text + Image -> COMBINED
        let testImage = createTestImage()
        await vm.attachImage(testImage)
        XCTAssertNotNil(vm.attachedImage)
        XCTAssertEqual(vm.targetRouting, .combined)

        // 4. Image only (clear symptoms) -> IMAGE_ONLY
        vm.symptomText = ""
        vm.selectedChips.removeAll()
        XCTAssertTrue(vm.hasValidInput)
        XCTAssertEqual(vm.targetRouting, .imageOnly)

        // 5. Remove image -> back to initial empty
        vm.removeAttachedImage()
        XCTAssertNil(vm.attachedImage)
        XCTAssertFalse(vm.hasValidInput)
        XCTAssertEqual(vm.targetRouting, .symptomOnly)
    }

    @MainActor
    func testCombinedMultimodalSubmissionPayload() async throws {
        var capturedMultipartData: Data?

        mockTransport.handler = { request in
            capturedMultipartData = request.httpBody
            let responseData = self.makeSuccessResponse(id: 1001)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let mockOCR = MockVisionOCRService()
        mockOCR.simulatedResult = OCRResult(rawText: "Amoxicillin 250mg", lines: [], averageConfidence: 0.90, status: .success)
        let vm = SymptomComposerViewModel(networkClient: networkClient, ocrService: mockOCR)

        vm.symptomText = "Persistent sore throat with difficulty swallowing."
        let testImage = createTestImage()
        await vm.attachImage(testImage)

        XCTAssertEqual(vm.targetRouting, .combined)
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .review)

        await vm.submitAnalysis()

        XCTAssertFalse(vm.isSubmitting)
        if case .result(let result) = vm.currentStep {
            XCTAssertEqual(result.analysisId, 1001)
        } else {
            XCTFail("Expected .result step")
        }
    }

    @MainActor
    func testImageOnlySubmissionPayload() async throws {
        mockTransport.handler = { request in
            let responseData = self.makeSuccessResponse(id: 1002)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let mockOCR = MockVisionOCRService()
        mockOCR.simulatedResult = OCRResult(rawText: "Ibuprofen 400mg", lines: [], averageConfidence: 0.88, status: .success)
        let vm = SymptomComposerViewModel(networkClient: networkClient, ocrService: mockOCR)

        // Attach image with no symptoms
        let testImage = createTestImage()
        await vm.attachImage(testImage)

        XCTAssertEqual(vm.targetRouting, .imageOnly)
        XCTAssertTrue(vm.canProceedToReview)
        vm.goToReview()

        await vm.submitAnalysis()

        XCTAssertFalse(vm.isSubmitting)
        if case .result(let result) = vm.currentStep {
            XCTAssertEqual(result.analysisId, 1002)
        } else {
            XCTFail("Expected .result step")
        }
    }

    // MARK: - Phase 8.2 Voice Recording & STT Tests

    @MainActor
    func testVoiceRecordingLifecycleSuccess() async throws {
        mockTransport.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/transcribe")
            let responseJson = """
            {
                "text": "Severe migraine and throbbing headache for three days",
                "language": "en",
                "duration_ms": 3200,
                "inference_ms": 140
            }
            """
            let responseData = responseJson.data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let mockAudio = MockAudioRecordingService()
        let vm = SymptomComposerViewModel(networkClient: networkClient, audioRecordingService: mockAudio)

        await vm.startVoiceRecording()
        XCTAssertTrue(vm.isRecordingVoice)
        XCTAssertNil(vm.voiceErrorMessage)

        await vm.stopVoiceRecordingAndTranscribe()
        XCTAssertFalse(vm.isRecordingVoice)
        XCTAssertFalse(vm.isTranscribingVoice)
        XCTAssertEqual(vm.activeTranscript, "Severe migraine and throbbing headache for three days")
        XCTAssertNil(vm.voiceErrorMessage)
    }

    @MainActor
    func testVoiceRecordingMicrophonePermissionDenied() async {
        let mockAudio = MockAudioRecordingService()
        mockAudio.simulatedPermission = .denied
        let vm = SymptomComposerViewModel(networkClient: networkClient, audioRecordingService: mockAudio)

        await vm.startVoiceRecording()
        XCTAssertFalse(vm.isRecordingVoice)
        XCTAssertNotNil(vm.voiceErrorMessage)
        XCTAssertTrue(vm.voiceErrorMessage!.contains("Microphone access has not been granted"))
    }

    @MainActor
    func testInsertTranscriptAppendAndReplace() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.symptomText = "Fever and chills"

        vm.activeTranscript = "mild headache and nausea"
        vm.insertTranscript(replace: false)

        XCTAssertTrue(vm.symptomText.contains("Fever and chills"))
        XCTAssertTrue(vm.symptomText.contains("mild headache and nausea"))
        XCTAssertNil(vm.activeTranscript)

        vm.activeTranscript = "Only headache"
        vm.insertTranscript(replace: true)

        XCTAssertEqual(vm.symptomText, "Only headache")
        XCTAssertNil(vm.activeTranscript)
    }

    @MainActor
    func testDiscardTranscript() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.activeTranscript = "Dizziness for one week"
        vm.discardTranscript()
        XCTAssertNil(vm.activeTranscript)
    }

    @MainActor
    func testEmergencyKeywordTriggeredByVoiceTranscript() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)
        XCTAssertFalse(vm.hasEmergencyKeywords)

        vm.activeTranscript = "sudden chest pain radiating to left arm"
        XCTAssertTrue(vm.hasEmergencyKeywords)
    }

    @MainActor
    func testAutoCommitActiveTranscriptOnSubmission() async throws {
        mockTransport.handler = { request in
            let responseData = self.makeSuccessResponse(id: 1003)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (responseData, response)
        }

        let vm = SymptomComposerViewModel(networkClient: networkClient)
        vm.activeTranscript = "High fever and persistent cough"

        XCTAssertEqual(vm.targetRouting, .symptomOnly)
        XCTAssertTrue(vm.hasMinimumInput)

        await vm.submitAnalysis()

        XCTAssertEqual(vm.symptomText, "High fever and persistent cough")
        XCTAssertNil(vm.activeTranscript)
        if case .result(let result) = vm.currentStep {
            XCTAssertEqual(result.analysisId, 1003)
        } else {
            XCTFail("Expected .result step")
        }
    }

    @MainActor
    func testEmergencyDetectionTypoTolerantSpokenTranscripts() {
        let vm = SymptomComposerViewModel(networkClient: networkClient)

        // Exact Scenario 8 spoken emergency sentence
        vm.activeTranscript = "Sudden severe chest pain radiating to left arm and breathlessness."
        XCTAssertTrue(vm.hasEmergencyKeywords)

        // Remains true after inserting transcript and advancing to Review
        vm.insertTranscript(replace: false)
        vm.goToReview()
        XCTAssertEqual(vm.currentStep, .review)
        XCTAssertTrue(vm.hasEmergencyKeywords)

        // Typo-tolerant spoken transcript variations
        let typoTranscripts = [
            "having chect pain since ten minutes",
            "i cant breath properly right now",
            "struggling to breath and dizzy",
            "sharp pain shooting down my arm",
            "noticed sudden facial droop on right side",
            "allergic reaction with swollen tongue"
        ]
        for spoken in typoTranscripts {
            let checkVM = SymptomComposerViewModel(networkClient: networkClient)
            checkVM.activeTranscript = spoken
            XCTAssertTrue(checkVM.hasEmergencyKeywords, "Expected emergency detection for typo-tolerant transcript: \(spoken)")
        }

        // Negative controls must not falsely trigger emergency banner
        let routineTranscripts = [
            "Persistent dry cough for three days.",
            "Also experiencing mild sore throat and body aches."
        ]
        for routine in routineTranscripts {
            let checkVM = SymptomComposerViewModel(networkClient: networkClient)
            checkVM.activeTranscript = routine
            XCTAssertFalse(checkVM.hasEmergencyKeywords, "Did not expect emergency detection for routine transcript: \(routine)")
        }
    }

    @MainActor
    func testExportContentModalitySpecificSymptomOnlyAndCombined() {
        // 1. SYMPTOM_ONLY (TEXT) export must contain symptom assessment and NO fabricated medicine sections
        let symptomStructured = StructuredAnalysisReport(
            possibleConditions: ["Upper respiratory tract irritation", "Viral pharyngitis"],
            safetyWarnings: ["Seek emergency care (dial 112) for chest pain or severe breathlessness."],
            suitabilityState: "SYMPTOM_ASSESSMENT",
            suitabilityExplanation: "Reported dry cough and mild sore throat evaluated against reference literature.",
            disclaimer: "Educational information only; consult a licensed physician."
        )
        let symptomCard = AnalysisSummaryCard(
            userText: "Persistent dry cough for three days. Mild sore throat.",
            ocrText: nil,
            llmOutput: "Symptom assessment summary",
            retrieved: nil,
            structuredReport: symptomStructured
        )
        let symptomExport = AnalysisReportExporter.generateTextReport(
            analysisId: 201,
            createdAt: Date(),
            modality: "TEXT",
            card: symptomCard,
            meta: AnalysisMetadata(modality: "text", analysisIntent: "symptom_only"),
            timings: ["total_duration_ms": .integer(1200)]
        )

        XCTAssertTrue(symptomExport.contains("PART 1 — USER-FACING CLINICAL SUMMARY"))
        XCTAssertTrue(symptomExport.contains("Analysis ID:       #201"))
        XCTAssertTrue(symptomExport.contains("Modality:          TEXT"))
        XCTAssertTrue(symptomExport.contains("1. REPORTED PATIENT SYMPTOMS"))
        XCTAssertTrue(symptomExport.contains("2. CLINICAL SYMPTOM ASSESSMENT"))
        XCTAssertTrue(symptomExport.contains("[SYMPTOM_ASSESSMENT]"))
        XCTAssertTrue(symptomExport.contains("Upper respiratory tract irritation"))
        XCTAssertFalse(symptomExport.contains("1. MEDICINE IDENTIFICATION"))
        XCTAssertFalse(symptomExport.contains("Unidentified Formulation"))
        XCTAssertFalse(symptomExport.contains("Active Ingredient:"))
        XCTAssertFalse(symptomExport.contains("4. MECHANISM OF ACTION"))

        let symptomResult = AnalysisResultResponse(
            card: symptomCard,
            meta: AnalysisMetadata(modality: "text", analysisIntent: "symptom_only"),
            analysisId: 201,
            structuredReport: symptomStructured,
            modality: "text",
            analysisIntent: "symptom_only"
        )
        XCTAssertTrue(AnalysisResultView(result: symptomResult, onDismiss: {}).isSymptomOnly)

        // 2. COMBINED multimodal export must contain medicine identification, suitability, and analysis ID
        let combinedStructured = StructuredAnalysisReport(
            medicineName: "Paracetamol Tablets IP 500 mg",
            activeIngredient: "Paracetamol",
            strength: "500 mg",
            dosageForm: "Tablets",
            identificationConfidence: "HIGH",
            generalUses: ["Fever reduction", "Mild to moderate pain relief"],
            mechanismOfAction: "Inhibits central prostaglandin synthesis.",
            safetyWarnings: ["Do not exceed maximum daily dose; avoid duplicate acetaminophen products."],
            suitabilityState: "SUITABLE_WITH_PRECAUTIONS",
            suitabilityExplanation: "Commonly used for mild fever and body aches when no contraindications apply.",
            disclaimer: "Educational information only; consult a licensed physician."
        )
        let combinedCard = AnalysisSummaryCard(
            userText: "Mild fever and body aches since morning.",
            ocrText: "PARACETAMOL TABLETS IP 500 MG",
            llmOutput: "Combined clinical report",
            retrieved: nil,
            structuredReport: combinedStructured
        )
        let combinedExport = AnalysisReportExporter.generateTextReport(
            analysisId: 202,
            createdAt: Date(),
            modality: "COMBINED",
            card: combinedCard,
            meta: AnalysisMetadata(ocrStatus: "SUCCESS", modality: "combined", analysisIntent: "combined"),
            timings: ["total_duration_ms": .integer(2400)]
        )

        XCTAssertTrue(combinedExport.contains("PART 1 — USER-FACING MEDICINE ANALYSIS"))
        XCTAssertTrue(combinedExport.contains("Analysis ID:       #202"))
        XCTAssertTrue(combinedExport.contains("Modality:          COMBINED"))
        XCTAssertTrue(combinedExport.contains("1. MEDICINE IDENTIFICATION"))
        XCTAssertTrue(combinedExport.contains("Paracetamol Tablets IP 500 mg"))
        XCTAssertTrue(combinedExport.contains("Active Ingredient: Paracetamol"))
        XCTAssertTrue(combinedExport.contains("2. PERSONAL CLINICAL SUITABILITY"))
        XCTAssertTrue(combinedExport.contains("[SUITABLE_WITH_PRECAUTIONS]"))
        XCTAssertTrue(combinedExport.contains("PART 2 — TECHNICAL ANALYSIS APPENDIX"))

        let combinedResult = AnalysisResultResponse(
            card: combinedCard,
            meta: AnalysisMetadata(ocrStatus: "SUCCESS", modality: "combined", analysisIntent: "combined"),
            analysisId: 202,
            structuredReport: combinedStructured,
            modality: "combined",
            analysisIntent: "combined"
        )
        XCTAssertFalse(AnalysisResultView(result: combinedResult, onDismiss: {}).isSymptomOnly)
    }
}
