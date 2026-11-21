import Foundation

// MARK: - OCR Engine Selection (Phase 7 Engineering Enhancement)

public enum OCREngine: String, CaseIterable, Identifiable, Codable {
    case appleVision = "apple_vision"
    case paddleOCR = "paddleocr"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleVision:
            return "Apple Vision"
        case .paddleOCR:
            return "PaddleOCR"
        }
    }

    public var locationLabel: String {
        switch self {
        case .appleVision:
            return "On-device (Framework-managed inference)"
        case .paddleOCR:
            return "Backend Server (CPU)"
        }
    }

    public var fullDescription: String {
        switch self {
        case .appleVision:
            return "Apple Vision executes on-device via framework-managed inference (~1.1s). Delivers lower error rate and preserves brand names without sending raw image bytes for OCR inference."
        case .paddleOCR:
            return "PaddleOCR executes on the MediScanAI backend server via CPU (~14.3s with downscaled 1024px buffer safeguard)."
        }
    }
}

// MARK: - OCR Engine Settings Manager (UserDefaults-backed)

public final class OCREngineManager: @unchecked Sendable {
    public static let shared = OCREngineManager()

    public static let userDefaultsKey = "ai.mediscan.settings.ocr_engine"

    public var selectedEngine: OCREngine {
        get {
            if let saved = UserDefaults.standard.string(forKey: Self.userDefaultsKey),
               let engine = OCREngine(rawValue: saved) {
                return engine
            }
            return .appleVision // Fast, on-device default
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.userDefaultsKey)
        }
    }

    private init() {}
}
