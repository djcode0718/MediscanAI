import Foundation
@preconcurrency import AVFoundation
import UIKit
import os

// MARK: - Audio Recording Status

public enum AudioRecordingStatus: String, Sendable, Equatable {
    case idle
    case recording
    case paused
    case stopped
}

// MARK: - Microphone Permission Status

public enum MicrophonePermissionStatus: String, Sendable, Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted

    public var canRecord: Bool {
        self == .authorized
    }
}

// MARK: - Audio Recording Errors

public enum AudioRecordingError: LocalizedError, Equatable {
    case permissionDenied
    case recordingFailed(String)
    case activeRecordingNotFound
    case setupFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access has not been granted. Please enable microphone access in Settings."
        case .recordingFailed(let reason):
            return "Audio recording failed: \(reason)"
        case .activeRecordingNotFound:
            return "No active recording session was found."
        case .setupFailed(let reason):
            return "Could not initialize audio session: \(reason)"
        }
    }
}

// MARK: - Audio Recording Service Protocol

@MainActor
public protocol AudioRecordingServiceProtocol: AnyObject {
    var status: AudioRecordingStatus { get }
    var recordingDuration: TimeInterval { get }
    var maxRecordingDuration: TimeInterval { get }
    var currentRecordingURL: URL? { get }

    func checkPermission() -> MicrophonePermissionStatus
    func requestPermission() async -> Bool
    func startRecording() throws
    func pauseRecording()
    func resumeRecording() throws
    func stopRecording() -> URL?
    func cancelRecording()
    func cleanupRecording(at url: URL?)
}

// MARK: - Native Audio Recording Service Implementation

public final class AudioRecordingService: NSObject, AudioRecordingServiceProtocol, AVAudioRecorderDelegate {
    private let logger = Logger(subsystem: "ai.mediscan.ios", category: "AudioRecordingService")

    public private(set) var status: AudioRecordingStatus = .idle
    public private(set) var recordingDuration: TimeInterval = 0.0
    public let maxRecordingDuration: TimeInterval = 120.0 // Bounded 2 minutes maximum
    public private(set) var currentRecordingURL: URL?

    private var audioRecorder: AVAudioRecorder?
    private var timer: Timer?
    private var startTime: Date?
    private var accumulatedDuration: TimeInterval = 0.0

    public override init() {
        super.init()
        setupNotificationObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        timer?.invalidate()
        if let url = currentRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Permissions

    public func checkPermission() -> MicrophonePermissionStatus {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                return .authorized
            case .denied:
                return .denied
            case .undetermined:
                return .notDetermined
            @unknown default:
                return .notDetermined
            }
        } else {
            let session = AVAudioSession.sharedInstance()
            switch session.recordPermission {
            case .granted:
                return .authorized
            case .denied:
                return .denied
            case .undetermined:
                return .notDetermined
            @unknown default:
                return .notDetermined
            }
        }
    }

    public func requestPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            let session = AVAudioSession.sharedInstance()
            if session.recordPermission == .granted {
                return true
            }

            return await withCheckedContinuation { continuation in
                session.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    // MARK: - Recording Control

    public func startRecording() throws {
        guard checkPermission() == .authorized else {
            logger.warning("Attempted to start recording without microphone authorization.")
            throw AudioRecordingError.permissionDenied
        }

        // 1. Reset any existing recorder and state
        audioRecorder?.stop()
        audioRecorder = nil
        cleanupCurrentSession()

        // 2. Configure audio session with spokenAudio and defaultToSpeaker
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try? audioSession.setActive(false)
            try audioSession.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            logger.warning("Could not set playAndRecord with spokenAudio: \(error.localizedDescription). Trying record category.")
            do {
                try audioSession.setCategory(.record, mode: .spokenAudio)
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                logger.error("Failed to activate audio session: \(error.localizedDescription)")
                throw AudioRecordingError.setupFailed(error.localizedDescription)
            }
        }

        // 3. Setup file path in Caches directory (reliable sandboxed local storage)
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let fileName = "voice_symptom_\(UUID().uuidString).m4a"
        let fileURL = cacheDir.appendingPathComponent(fileName)
        self.currentRecordingURL = fileURL

        // Standard Apple AAC encoder settings for iOS hardware
        let aacSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        var activeRecorder: AVAudioRecorder?
        do {
            let candidate = try AVAudioRecorder(url: fileURL, settings: aacSettings)
            candidate.delegate = self
            candidate.isMeteringEnabled = true
            let prepared = candidate.prepareToRecord()
            if prepared && candidate.record() {
                activeRecorder = candidate
            } else {
                logger.warning("AAC recorder prepareToRecord (\(prepared)) or record() returned false. Attempting Linear PCM fallback.")
                candidate.stop()
            }
        } catch {
            logger.warning("AAC recorder initialization failed: \(error.localizedDescription). Attempting Linear PCM fallback.")
        }

        // Resilient Fallback: If AAC encoder fails on hardware, fallback to Linear PCM (.wav)
        if activeRecorder == nil {
            cleanupCurrentSession()
            let wavFileName = "voice_symptom_\(UUID().uuidString).wav"
            let wavFileURL = cacheDir.appendingPathComponent(wavFileName)
            self.currentRecordingURL = wavFileURL

            let pcmSettings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 16000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]

            do {
                let candidate = try AVAudioRecorder(url: wavFileURL, settings: pcmSettings)
                candidate.delegate = self
                candidate.isMeteringEnabled = true
                guard candidate.prepareToRecord() else {
                    throw AudioRecordingError.recordingFailed("AVAudioRecorder prepareToRecord() failed.")
                }
                guard candidate.record() else {
                    throw AudioRecordingError.recordingFailed("AVAudioRecorder record() call returned false.")
                }
                activeRecorder = candidate
            } catch let audioErr as AudioRecordingError {
                cleanupCurrentSession()
                throw audioErr
            } catch {
                logger.error("PCM fallback recorder also failed: \(error.localizedDescription)")
                cleanupCurrentSession()
                throw AudioRecordingError.recordingFailed(error.localizedDescription)
            }
        }

        guard let readyRecorder = activeRecorder else {
            cleanupCurrentSession()
            throw AudioRecordingError.recordingFailed("Could not start audio recorder.")
        }

        self.audioRecorder = readyRecorder
        self.status = .recording
        self.startTime = Date()
        self.accumulatedDuration = 0.0
        self.recordingDuration = 0.0

        startTimer()
        logger.info("Started voice recording to: \(self.currentRecordingURL?.lastPathComponent ?? "unknown")")
    }

    public func pauseRecording() {
        guard status == .recording, let recorder = audioRecorder else { return }
        recorder.pause()
        if let start = startTime {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        startTime = nil
        stopTimer()
        status = .paused
        logger.info("Paused voice recording. Duration: \(self.recordingDuration)s")
    }

    public func resumeRecording() throws {
        guard status == .paused, let recorder = audioRecorder else {
            throw AudioRecordingError.activeRecordingNotFound
        }

        guard recorder.record() else {
            throw AudioRecordingError.recordingFailed("Failed to resume AVAudioRecorder.")
        }

        status = .recording
        startTime = Date()
        startTimer()
        logger.info("Resumed voice recording.")
    }

    public func stopRecording() -> URL? {
        guard status == .recording || status == .paused else {
            return currentRecordingURL
        }

        stopTimer()
        if let start = startTime {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        recordingDuration = accumulatedDuration

        audioRecorder?.stop()
        audioRecorder = nil
        status = .stopped

        deactivateAudioSession()
        logger.info("Stopped voice recording. Final duration: \(self.recordingDuration)s, file: \(self.currentRecordingURL?.lastPathComponent ?? "nil")")
        return currentRecordingURL
    }

    public func cancelRecording() {
        logger.info("Cancelling active voice recording.")
        stopTimer()
        audioRecorder?.stop()
        audioRecorder = nil
        status = .idle
        cleanupCurrentSession()
        deactivateAudioSession()
    }

    public func cleanupRecording(at url: URL?) {
        guard let url = url ?? currentRecordingURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
                logger.info("Cleaned up temporary audio recording: \(url.lastPathComponent)")
            } catch {
                logger.warning("Failed to remove temporary audio recording \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if url == currentRecordingURL {
            currentRecordingURL = nil
        }
    }

    // MARK: - Timer & Duration

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.updateDuration()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateDuration() {
        guard status == .recording else { return }
        let currentElapsed = startTime.map { Date().timeIntervalSince($0) } ?? 0.0
        recordingDuration = accumulatedDuration + currentElapsed

        if recordingDuration >= maxRecordingDuration {
            logger.info("Maximum voice recording limit reached (\(self.maxRecordingDuration)s). Auto-stopping.")
            _ = stopRecording()
        }
    }

    // MARK: - Lifecycle & Interruption Handling

    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioSessionInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
    }

    @objc private func handleAudioSessionInterruption(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        Task { @MainActor in
            switch type {
            case .began:
                self.logger.warning("Audio session interrupted (e.g. phone call). Pausing recording.")
                self.pauseRecording()
            case .ended:
                self.logger.info("Audio session interruption ended.")
            @unknown default:
                break
            }
        }
    }

    @objc private func handleAppWillResignActive() {
        Task { @MainActor in
            if self.status == .recording {
                self.logger.info("App resigning active while recording. Pausing session.")
                self.pauseRecording()
            }
        }
    }

    private func cleanupCurrentSession() {
        if let url = currentRecordingURL {
            cleanupRecording(at: url)
        }
        recordingDuration = 0.0
        accumulatedDuration = 0.0
        startTime = nil
    }

    private func deactivateAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.warning("Could not deactivate AVAudioSession: \(error.localizedDescription)")
        }
    }

    // MARK: - AVAudioRecorderDelegate

    public nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            self.logger.info("AVAudioRecorder finished recording. Successfully: \(flag)")
        }
    }

    public nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in
            self.logger.error("AVAudioRecorder encode error occurred: \(error?.localizedDescription ?? "unknown")")
            self.status = .idle
            self.stopTimer()
        }
    }
}

// MARK: - Mock Audio Recording Service for Previews & Unit Tests

public final class MockAudioRecordingService: AudioRecordingServiceProtocol, @unchecked Sendable {
    public var status: AudioRecordingStatus = .idle
    public var recordingDuration: TimeInterval = 0.0
    public var maxRecordingDuration: TimeInterval = 120.0
    public var currentRecordingURL: URL?
    public var simulatedPermission: MicrophonePermissionStatus = .authorized
    public var shouldFailRecording: Bool = false

    public init() {}

    public func checkPermission() -> MicrophonePermissionStatus {
        simulatedPermission
    }

    public func requestPermission() async -> Bool {
        simulatedPermission == .authorized
    }

    public func startRecording() throws {
        guard simulatedPermission == .authorized else {
            throw AudioRecordingError.permissionDenied
        }
        if shouldFailRecording {
            throw AudioRecordingError.recordingFailed("Simulated recording failure")
        }
        status = .recording
        recordingDuration = 1.0
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("mock_recording.m4a")
        FileManager.default.createFile(atPath: tempURL.path, contents: Data("MOCK_AUDIO".utf8), attributes: nil)
        currentRecordingURL = tempURL
    }

    public func pauseRecording() {
        status = .paused
    }

    public func resumeRecording() throws {
        status = .recording
    }

    public func stopRecording() -> URL? {
        status = .stopped
        return currentRecordingURL
    }

    public func cancelRecording() {
        status = .idle
        cleanupRecording(at: currentRecordingURL)
    }

    public func cleanupRecording(at url: URL?) {
        guard let url = url ?? currentRecordingURL else { return }
        try? FileManager.default.removeItem(at: url)
        if url == currentRecordingURL {
            currentRecordingURL = nil
        }
    }
}
