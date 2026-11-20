import Foundation
@preconcurrency import AVFoundation
import UIKit

// MARK: - Camera Authorization Status

public enum CameraAuthorizationStatus: String, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case restricted
    case unavailable

    public var canCapture: Bool {
        self == .authorized
    }
}

// MARK: - Camera Flash Mode

public enum CameraFlashMode: String, Sendable, CaseIterable {
    case off
    case on
    case auto

    public var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .on: return .on
        case .auto: return .auto
        }
    }
}

// MARK: - Camera Errors

public enum CameraServiceError: LocalizedError, Equatable {
    case unauthorized
    case deviceUnavailable
    case configurationFailed
    case captureFailed(String)
    case torchUnavailable

    public var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Camera access has not been granted. Please enable camera access in Settings."
        case .deviceUnavailable:
            return "Camera hardware is not available on this device or simulator."
        case .configurationFailed:
            return "Failed to configure camera input or output."
        case .captureFailed(let reason):
            return "Failed to capture photo: \(reason)"
        case .torchUnavailable:
            return "Flashlight/Torch is not available on this device."
        }
    }
}

// MARK: - Camera Service Protocol

public protocol CameraServiceProtocol: AnyObject, Sendable {
    var authorizationStatus: CameraAuthorizationStatus { get }
    var isRunning: Bool { get }
    var isCameraAvailable: Bool { get }
    var flashMode: CameraFlashMode { get set }
    var isTorchActive: Bool { get }
    var captureSession: AVCaptureSession? { get }

    func checkAuthorization() -> CameraAuthorizationStatus
    func requestAuthorization() async -> Bool
    func startSession() async
    func stopSession() async
    func capturePhoto() async throws -> UIImage
    func setTorch(enabled: Bool) throws
}

// MARK: - Production AVFoundation Camera Service

public final class AVFoundationCameraService: NSObject, CameraServiceProtocol, @unchecked Sendable {
    public let captureSession: AVCaptureSession? = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "ai.mediscan.camera.session", qos: .userInitiated)

    private var activeDevice: AVCaptureDevice?
    private var activeInput: AVCaptureDeviceInput?
    private var isConfigured = false

    private var activeContinuation: CheckedContinuation<UIImage, Error>?
    private let lock = NSLock()

    public private(set) var isRunning: Bool = false
    public var flashMode: CameraFlashMode = .auto
    public private(set) var isTorchActive: Bool = false

    public override init() {
        super.init()
    }

    public var isCameraAvailable: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
        #endif
    }

    public var authorizationStatus: CameraAuthorizationStatus {
        checkAuthorization()
    }

    public func checkAuthorization() -> CameraAuthorizationStatus {
        guard isCameraAvailable else {
            return .unavailable
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    public func requestAuthorization() async -> Bool {
        guard isCameraAvailable else {
            return false
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized {
            return true
        }
        if status == .notDetermined {
            return await AVCaptureDevice.requestAccess(for: .video)
        }
        return false
    }

    public func startSession() async {
        guard isCameraAvailable, let session = captureSession else { return }

        await withCheckedContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self = self else {
                    continuation.resume()
                    return
                }

                if !self.isConfigured {
                    self.configureSession()
                }

                if !session.isRunning && self.isConfigured {
                    session.startRunning()
                    self.lock.lock()
                    self.isRunning = session.isRunning
                    self.lock.unlock()
                }
                continuation.resume()
            }
        }
    }

    public func stopSession() async {
        guard let session = captureSession else { return }

        await withCheckedContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self = self else {
                    continuation.resume()
                    return
                }
                if session.isRunning {
                    session.stopRunning()
                    self.lock.lock()
                    self.isRunning = false
                    self.lock.unlock()
                }
                continuation.resume()
            }
        }
    }

    private func configureSession() {
        guard let session = captureSession else { return }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            session.commitConfiguration()
            return
        }
        self.activeDevice = device

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                self.activeInput = input
            } else {
                session.commitConfiguration()
                return
            }

            if session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
                photoOutput.maxPhotoQualityPrioritization = .quality
            } else {
                session.commitConfiguration()
                return
            }

            session.commitConfiguration()
            self.isConfigured = true
        } catch {
            session.commitConfiguration()
            self.isConfigured = false
        }
    }

    public func capturePhoto() async throws -> UIImage {
        guard isCameraAvailable else {
            throw CameraServiceError.deviceUnavailable
        }
        guard checkAuthorization() == .authorized else {
            throw CameraServiceError.unauthorized
        }

        return try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self = self else {
                    continuation.resume(throwing: CameraServiceError.configurationFailed)
                    return
                }

                self.lock.lock()
                guard self.activeContinuation == nil else {
                    self.lock.unlock()
                    continuation.resume(throwing: CameraServiceError.captureFailed("Capture already in progress"))
                    return
                }
                self.activeContinuation = continuation
                self.lock.unlock()

                let photoSettings = AVCapturePhotoSettings()
                if self.photoOutput.supportedFlashModes.contains(self.flashMode.avFlashMode) {
                    photoSettings.flashMode = self.flashMode.avFlashMode
                } else {
                    photoSettings.flashMode = .off
                }
                photoSettings.photoQualityPrioritization = .quality

                self.photoOutput.capturePhoto(with: photoSettings, delegate: self)
            }
        }
    }

    public func setTorch(enabled: Bool) throws {
        guard let device = activeDevice, device.hasTorch, device.isTorchAvailable else {
            throw CameraServiceError.torchUnavailable
        }

        do {
            try device.lockForConfiguration()
            if enabled {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
                isTorchActive = true
            } else {
                device.torchMode = .off
                isTorchActive = false
            }
            device.unlockForConfiguration()
        } catch {
            throw CameraServiceError.torchUnavailable
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension AVFoundationCameraService: AVCapturePhotoCaptureDelegate {
    public func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        lock.lock()
        let continuation = self.activeContinuation
        self.activeContinuation = nil
        lock.unlock()

        guard let continuation = continuation else { return }

        if let error = error {
            continuation.resume(throwing: CameraServiceError.captureFailed(error.localizedDescription))
            return
        }

        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            continuation.resume(throwing: CameraServiceError.captureFailed("Corrupt image data returned by camera"))
            return
        }

        continuation.resume(returning: image)
    }
}

// MARK: - Mock Camera Service for Previews & Unit Tests

public final class MockCameraService: CameraServiceProtocol, @unchecked Sendable {
    public var authorizationStatus: CameraAuthorizationStatus
    public var isRunning: Bool = false
    public var isCameraAvailable: Bool
    public var flashMode: CameraFlashMode = .auto
    public var isTorchActive: Bool = false
    public var captureSession: AVCaptureSession? = nil

    public var simulatedImageToCapture: UIImage?
    public var captureError: CameraServiceError?
    public var captureCallCount = 0

    public init(
        authorizationStatus: CameraAuthorizationStatus = .authorized,
        isCameraAvailable: Bool = true,
        simulatedImage: UIImage? = nil
    ) {
        self.authorizationStatus = authorizationStatus
        self.isCameraAvailable = isCameraAvailable
        self.simulatedImageToCapture = simulatedImage
    }

    public func checkAuthorization() -> CameraAuthorizationStatus {
        authorizationStatus
    }

    public func requestAuthorization() async -> Bool {
        if authorizationStatus == .notDetermined {
            authorizationStatus = .authorized
            return true
        }
        return authorizationStatus == .authorized
    }

    public func startSession() async {
        if isCameraAvailable && authorizationStatus == .authorized {
            isRunning = true
        }
    }

    public func stopSession() async {
        isRunning = false
    }

    public func capturePhoto() async throws -> UIImage {
        captureCallCount += 1
        if let error = captureError {
            throw error
        }
        guard isCameraAvailable else {
            throw CameraServiceError.deviceUnavailable
        }
        guard authorizationStatus == .authorized else {
            throw CameraServiceError.unauthorized
        }

        if let image = simulatedImageToCapture {
            return image
        }

        // Generate synthetic image fixture for tests
        let size = CGSize(width: 800, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    public func setTorch(enabled: Bool) throws {
        guard isCameraAvailable else {
            throw CameraServiceError.torchUnavailable
        }
        isTorchActive = enabled
    }
}
