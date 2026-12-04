import XCTest
import AVFoundation
import UIKit
@testable import MediScanAI

final class CameraServiceTests: XCTestCase {

    func testCameraAuthorizationStatusProperties() {
        XCTAssertTrue(CameraAuthorizationStatus.authorized.canCapture)
        XCTAssertFalse(CameraAuthorizationStatus.notDetermined.canCapture)
        XCTAssertFalse(CameraAuthorizationStatus.denied.canCapture)
        XCTAssertFalse(CameraAuthorizationStatus.restricted.canCapture)
        XCTAssertFalse(CameraAuthorizationStatus.unavailable.canCapture)
    }

    func testCameraFlashModeAVMapping() {
        XCTAssertEqual(CameraFlashMode.off.avFlashMode, .off)
        XCTAssertEqual(CameraFlashMode.on.avFlashMode, .on)
        XCTAssertEqual(CameraFlashMode.auto.avFlashMode, .auto)
    }

    func testCameraServiceErrors() {
        let unauth = CameraServiceError.unauthorized
        XCTAssertTrue(unauth.localizedDescription.contains("Settings"))

        let unavail = CameraServiceError.deviceUnavailable
        XCTAssertTrue(unavail.localizedDescription.contains("simulator"))

        let configFail = CameraServiceError.configurationFailed
        XCTAssertTrue(configFail.localizedDescription.contains("configure"))

        let captureFail = CameraServiceError.captureFailed("Lens covered")
        XCTAssertTrue(captureFail.localizedDescription.contains("Lens covered"))

        let torchUnavail = CameraServiceError.torchUnavailable
        XCTAssertTrue(torchUnavail.localizedDescription.contains("Flashlight"))
    }

    func testMockCameraServiceLifecycleAndCapture() async throws {
        let mock = MockCameraService(
            authorizationStatus: .authorized,
            isCameraAvailable: true
        )

        XCTAssertEqual(mock.checkAuthorization(), .authorized)
        XCTAssertFalse(mock.isRunning)

        await mock.startSession()
        XCTAssertTrue(mock.isRunning)

        let image = try await mock.capturePhoto()
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
        XCTAssertEqual(mock.captureCallCount, 1)

        await mock.stopSession()
        XCTAssertFalse(mock.isRunning)
    }

    func testMockCameraServiceAuthorizationRequest() async {
        let mock = MockCameraService(authorizationStatus: .notDetermined)
        XCTAssertEqual(mock.checkAuthorization(), .notDetermined)

        let granted = await mock.requestAuthorization()
        XCTAssertTrue(granted)
        XCTAssertEqual(mock.authorizationStatus, .authorized)
    }

    func testMockCameraServiceUnauthorizedThrows() async {
        let mock = MockCameraService(authorizationStatus: .denied)

        do {
            _ = try await mock.capturePhoto()
            XCTFail("Expected capturePhoto to throw unauthorized error")
        } catch let error as CameraServiceError {
            XCTAssertEqual(error, .unauthorized)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testMockCameraServiceUnavailableThrows() async {
        let mock = MockCameraService(
            authorizationStatus: .authorized,
            isCameraAvailable: false
        )

        do {
            _ = try await mock.capturePhoto()
            XCTFail("Expected capturePhoto to throw deviceUnavailable error")
        } catch let error as CameraServiceError {
            XCTAssertEqual(error, .deviceUnavailable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testMockCameraServiceTorchControl() throws {
        let mock = MockCameraService()
        XCTAssertFalse(mock.isTorchActive)

        try mock.setTorch(enabled: true)
        XCTAssertTrue(mock.isTorchActive)

        try mock.setTorch(enabled: false)
        XCTAssertFalse(mock.isTorchActive)

        let unavailMock = MockCameraService(isCameraAvailable: false)
        XCTAssertThrowsError(try unavailMock.setTorch(enabled: true)) { error in
            XCTAssertEqual(error as? CameraServiceError, .torchUnavailable)
        }
    }

    func testAVFoundationCameraServiceSimulatorHandling() {
        let service = AVFoundationCameraService()
        #if targetEnvironment(simulator)
        XCTAssertFalse(service.isCameraAvailable)
        XCTAssertEqual(service.checkAuthorization(), .unavailable)
        #endif
        XCTAssertEqual(service.flashMode, .auto)
        XCTAssertFalse(service.isTorchActive)
    }
}
