import XCTest
@testable import MediScanAI

@MainActor
final class AudioRecordingServiceTests: XCTestCase {

    var mockService: MockAudioRecordingService!

    override func setUp() async throws {
        try await super.setUp()
        mockService = MockAudioRecordingService()
    }

    override func tearDown() async throws {
        mockService = nil
        try await super.tearDown()
    }

    func testInitialStateIsIdle() {
        XCTAssertEqual(mockService.status, .idle)
        XCTAssertEqual(mockService.recordingDuration, 0.0)
        XCTAssertNil(mockService.currentRecordingURL)
    }

    func testPermissionStatusCanRecord() {
        mockService.simulatedPermission = .authorized
        XCTAssertTrue(mockService.simulatedPermission.canRecord)

        mockService.simulatedPermission = .denied
        XCTAssertFalse(mockService.simulatedPermission.canRecord)

        mockService.simulatedPermission = .notDetermined
        XCTAssertFalse(mockService.simulatedPermission.canRecord)
    }

    func testStartRecordingSuccess() throws {
        mockService.simulatedPermission = .authorized
        try mockService.startRecording()

        XCTAssertEqual(mockService.status, .recording)
        XCTAssertNotNil(mockService.currentRecordingURL)
    }

    func testStartRecordingPermissionDeniedThrows() {
        mockService.simulatedPermission = .denied
        XCTAssertThrowsError(try mockService.startRecording()) { error in
            XCTAssertEqual(error as? AudioRecordingError, .permissionDenied)
        }
    }

    func testPauseAndResumeRecording() throws {
        try mockService.startRecording()
        XCTAssertEqual(mockService.status, .recording)

        mockService.pauseRecording()
        XCTAssertEqual(mockService.status, .paused)

        try mockService.resumeRecording()
        XCTAssertEqual(mockService.status, .recording)
    }

    func testStopRecordingReturnsURL() throws {
        try mockService.startRecording()
        let url = mockService.stopRecording()

        XCTAssertEqual(mockService.status, .stopped)
        XCTAssertNotNil(url)
        XCTAssertEqual(url, mockService.currentRecordingURL)

        mockService.cleanupRecording(at: url)
        XCTAssertNil(mockService.currentRecordingURL)
    }

    func testCancelRecordingCleansUp() throws {
        try mockService.startRecording()
        let recordedURL = mockService.currentRecordingURL
        XCTAssertNotNil(recordedURL)

        mockService.cancelRecording()
        XCTAssertEqual(mockService.status, .idle)
        XCTAssertNil(mockService.currentRecordingURL)
    }
}
