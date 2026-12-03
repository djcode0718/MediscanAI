import XCTest
import UIKit
import SwiftUI
@testable import MediScanAI

final class ScanViewModelTests: XCTestCase {

    private func makeTestImage() -> UIImage {
        let size = CGSize(width: 400, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func makeSuccessResponse() -> AnalysisResultResponse {
        AnalysisResultResponse(
            card: AnalysisSummaryCard(
                userText: nil,
                ocrText: "PARACETAMOL 500MG",
                llmOutput: "AI-generated health information: Paracetamol analgesic.",
                retrieved: RetrievedEntities(diseases: [], drugs: [], drugDict: [])
            ),
            meta: AnalysisMetadata(
                mismatch: nil,
                mismatchDetails: "Normal packaging",
                ocrStatus: "SUCCESS",
                fastPath: false
            ),
            analysisId: 101,
            timings: ["ocr_total_ms": .integer(210)]
        )
    }

    @MainActor
    func testInitialViewModelState() {
        let mockCamera = MockCameraService()
        let mockOCR = MockVisionOCRService()
        let mockTransport = MockNetworkTransport()
        let networkClient = NetworkClient(transport: mockTransport)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        XCTAssertEqual(vm.currentStep, .camera)
        XCTAssertNil(vm.capturedImage)
        XCTAssertNil(vm.processedImage)
        XCTAssertEqual(vm.extractedText, "")
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isTorchOn)
        XCTAssertEqual(vm.flashMode, .auto)
    }

    @MainActor
    func testCapturePhotoTransitionsToReview() async {
        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()
        let mockTransport = MockNetworkTransport()
        let networkClient = NetworkClient(transport: mockTransport)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()

        XCTAssertEqual(vm.currentStep, .review)
        XCTAssertNotNil(vm.capturedImage)
        XCTAssertNotNil(vm.processedImage)
        XCTAssertFalse(vm.extractedText.isEmpty)
        XCTAssertTrue(vm.extractedText.contains("AMOXICILLIN"))
        XCTAssertGreaterThan(vm.ocrConfidence, 0.9)
    }

    @MainActor
    func testRetakeResetsToCamera() async {
        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()
        let mockTransport = MockNetworkTransport()
        let networkClient = NetworkClient(transport: mockTransport)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()
        XCTAssertEqual(vm.currentStep, .review)

        await vm.retake()
        XCTAssertEqual(vm.currentStep, .camera)
        XCTAssertNil(vm.capturedImage)
        XCTAssertNil(vm.processedImage)
        XCTAssertEqual(vm.extractedText, "")
        XCTAssertNil(vm.errorMessage)
    }

    @MainActor
    func testSubmitAnalysisSuccess() async throws {
        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()
        let expectedResponse = makeSuccessResponse()

        let authProvider = InMemoryAuthorizationHeaderProvider()
        authProvider.setToken("mock-test-bearer-token")

        let mockTransport = MockNetworkTransport()
        mockTransport.handler = { request in
            let encoder = JSONEncoder()
            let data = try! encoder.encode(expectedResponse)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        let networkClient = NetworkClient(transport: mockTransport, authProvider: authProvider)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()
        await vm.submitAnalysis()

        XCTAssertEqual(vm.currentStep, .result(expectedResponse))
        XCTAssertNil(vm.errorMessage)
    }

    @MainActor
    func testSubmitAnalysisUnauthorizedInterception() async throws {
        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()

        let mockTransport = MockNetworkTransport()
        mockTransport.handler = { request in
            let errorJson = "{\"detail\":\"Token expired\"}".data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (errorJson, response)
        }
        let networkClient = NetworkClient(transport: mockTransport)
        let authManager = AuthManager(networkClient: networkClient)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient,
            authManager: authManager
        )

        await vm.capturePhoto()
        await vm.submitAnalysis()

        if case .error(let msg) = vm.currentStep {
            XCTAssertTrue(msg.contains("session has expired") || msg.contains("log in"))
        } else {
            XCTFail("Expected .error step")
        }
    }

    @MainActor
    func testSubmitAnalysisRateLimited() async throws {
        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()

        let authProvider = InMemoryAuthorizationHeaderProvider()
        authProvider.setToken("mock-test-bearer-token")

        let mockTransport = MockNetworkTransport()
        mockTransport.handler = { request in
            let errorJson = "{\"detail\":\"Rate limit exceeded: 10 req/min\"}".data(using: .utf8)!
            let headers = ["Retry-After": "45"]
            let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: headers)!
            return (errorJson, response)
        }
        let networkClient = NetworkClient(transport: mockTransport, authProvider: authProvider)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()
        await vm.submitAnalysis()

        XCTAssertEqual(vm.retryCountdown, 45)
        if case .error(let msg) = vm.currentStep {
            XCTAssertTrue(msg.contains("Rate limit") || msg.contains("45"))
        } else {
            XCTFail("Expected .error step")
        }
    }

    @MainActor
    func testFlashAndTorchToggles() {
        let mockCamera = MockCameraService()
        let mockOCR = MockVisionOCRService()
        let mockTransport = MockNetworkTransport()
        let networkClient = NetworkClient(transport: mockTransport)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        XCTAssertEqual(vm.flashMode, .auto)
        vm.toggleFlash()
        XCTAssertEqual(vm.flashMode, .on)
        vm.toggleFlash()
        XCTAssertEqual(vm.flashMode, .off)
        vm.toggleFlash()
        XCTAssertEqual(vm.flashMode, .auto)

        XCTAssertFalse(vm.isTorchOn)
        vm.toggleTorch()
        XCTAssertTrue(vm.isTorchOn)
        vm.toggleTorch()
        XCTAssertFalse(vm.isTorchOn)
    }

    // MARK: - OCR Engine Toggle & Preference Persistence Tests

    func testOCREngineManagerUserDefaultsPersistence() {
        let defaults = UserDefaults.standard
        let originalValue = defaults.string(forKey: OCREngineManager.userDefaultsKey)

        defer {
            if let orig = originalValue {
                defaults.set(orig, forKey: OCREngineManager.userDefaultsKey)
            } else {
                defaults.removeObject(forKey: OCREngineManager.userDefaultsKey)
            }
        }

        // Test Default
        defaults.removeObject(forKey: OCREngineManager.userDefaultsKey)
        XCTAssertEqual(OCREngineManager.shared.selectedEngine, .appleVision)

        // Set to PaddleOCR
        OCREngineManager.shared.selectedEngine = .paddleOCR
        XCTAssertEqual(defaults.string(forKey: OCREngineManager.userDefaultsKey), "paddleocr")
        XCTAssertEqual(OCREngineManager.shared.selectedEngine, .paddleOCR)

        // Set back to Apple Vision
        OCREngineManager.shared.selectedEngine = .appleVision
        XCTAssertEqual(defaults.string(forKey: OCREngineManager.userDefaultsKey), "apple_vision")
        XCTAssertEqual(OCREngineManager.shared.selectedEngine, .appleVision)
    }

    @MainActor
    func testExtractTextSkipsVisionWhenPaddleOCRSelected() async {
        let originalValue = UserDefaults.standard.string(forKey: OCREngineManager.userDefaultsKey)
        defer {
            if let orig = originalValue {
                UserDefaults.standard.set(orig, forKey: OCREngineManager.userDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: OCREngineManager.userDefaultsKey)
            }
        }

        OCREngineManager.shared.selectedEngine = .paddleOCR

        let mockCamera = MockCameraService()
        let mockOCR = MockVisionOCRService()
        let mockTransport = MockNetworkTransport()
        let networkClient = NetworkClient(transport: mockTransport)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        let testImage = makeTestImage()
        await vm.extractText(from: testImage)

        // Verify Apple Vision was skipped
        XCTAssertEqual(vm.extractedText, "")
        XCTAssertNil(vm.ocrDurationMs)
        XCTAssertEqual(vm.ocrConfidence, 0.0)
        XCTAssertEqual(vm.currentStep, .review)
    }

    @MainActor
    func testSubmitAnalysisPayloadWithPaddleOCREngine() async throws {
        let originalValue = UserDefaults.standard.string(forKey: OCREngineManager.userDefaultsKey)
        defer {
            if let orig = originalValue {
                UserDefaults.standard.set(orig, forKey: OCREngineManager.userDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: OCREngineManager.userDefaultsKey)
            }
        }

        OCREngineManager.shared.selectedEngine = .paddleOCR

        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()
        let expectedResponse = makeSuccessResponse()

        var capturedRequest: URLRequest?

        let mockTransport = MockNetworkTransport()
        mockTransport.handler = { request in
            capturedRequest = request
            let encoder = JSONEncoder()
            let data = try! encoder.encode(expectedResponse)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        let authProvider = InMemoryAuthorizationHeaderProvider()
        authProvider.setToken("mock-test-bearer-token")
        let networkClient = NetworkClient(transport: mockTransport, authProvider: authProvider)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()
        await vm.submitAnalysis()

        XCTAssertNotNil(capturedRequest)
        if let body = capturedRequest?.httpBody, let bodyString = String(data: body, encoding: .utf8) {
            XCTAssertTrue(bodyString.contains("name=\"ocr_engine\"\r\n\r\npaddleocr"))
            XCTAssertFalse(bodyString.contains("name=\"client_ocr_text\""))
        }
    }

    @MainActor
    func testSubmitAnalysisPayloadWithAppleVisionEngine() async throws {
        let originalValue = UserDefaults.standard.string(forKey: OCREngineManager.userDefaultsKey)
        defer {
            if let orig = originalValue {
                UserDefaults.standard.set(orig, forKey: OCREngineManager.userDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: OCREngineManager.userDefaultsKey)
            }
        }

        OCREngineManager.shared.selectedEngine = .appleVision

        let testImage = makeTestImage()
        let mockCamera = MockCameraService(simulatedImage: testImage)
        let mockOCR = MockVisionOCRService()
        let expectedResponse = makeSuccessResponse()

        var capturedRequest: URLRequest?

        let mockTransport = MockNetworkTransport()
        mockTransport.handler = { request in
            capturedRequest = request
            let encoder = JSONEncoder()
            let data = try! encoder.encode(expectedResponse)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        let authProvider = InMemoryAuthorizationHeaderProvider()
        authProvider.setToken("mock-test-bearer-token")
        let networkClient = NetworkClient(transport: mockTransport, authProvider: authProvider)

        let vm = ScanViewModel(
            cameraService: mockCamera,
            ocrService: mockOCR,
            networkClient: networkClient
        )

        await vm.capturePhoto()
        await vm.submitAnalysis()

        XCTAssertNotNil(capturedRequest)
        if let body = capturedRequest?.httpBody, let bodyString = String(data: body, encoding: .utf8) {
            XCTAssertTrue(bodyString.contains("name=\"ocr_engine\"\r\n\r\napple_vision"))
            XCTAssertTrue(bodyString.contains("name=\"client_ocr_text\""))
            XCTAssertTrue(bodyString.contains("name=\"ocr_duration_ms\""))
        }
    }
}
