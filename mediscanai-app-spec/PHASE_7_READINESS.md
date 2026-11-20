# MediScanAI — Phase 7 Readiness & Technical Specification
## Image Capture & Multi-Modal Analysis Pipeline

**Status:** Specification Reconciled & Verified Against Backend Contract  
**Target Platform:** iOS 17.0+ (SwiftUI, Swift 5 / Concurrency)  
**Host Backend:** FastAPI + PaddleOCR + FAISS + Llama 3 / Medical KG  
**Date:** November 20, 2026  
**Implementation State:** **NOT STARTED** (This document establishes the architecture and readiness baseline prior to Phase 7 implementation).

---

## 1. Executive Summary & Boundaries

Phase 7 brings the core vision of MediScanAI to life on native iOS: allowing patients and clinicians to photograph or select medicine packaging, blister packs, bottles, or prescriptions, transmit the image securely to the local backend, and receive verified clinical insights with full active-ingredient, indication, dosage, and interaction analysis.

> [!IMPORTANT]
> **Strict Phase Boundary:**  
> Zero lines of Phase 7 feature code (camera capture, photo picker, image compression, analysis view models, or new UI screens) have been written during Phase 6.5. This specification guarantees complete alignment before coding begins.

---

## 2. Existing iOS Architecture & Reusable Foundations (Phases 1–6)

The implementation of Phase 7 directly builds upon the foundations established across Phases 1 through 6:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        MediScanAI App (iOS 17+)                        │
├────────────────────────────────────────────────────────────────────────┤
│ UI Layer: Monochromatic OLED Design System (Phase 2)                   │
│   - Color: Onyx (#000), Surface (#121212), Zinc Text (#FFF/#A1A1AA)   │
│   - Typography: San Francisco Display / Text                          │
│   - Components: OLEDButton, OLEDCard, StatusBadge, ToastOverlay       │
├────────────────────────────────────────────────────────────────────────┤
│ Navigation & Coordinator (Phase 6 - NAV-01 to NAV-04)                 │
│   - AppCoordinator & NavigationState                                  │
│   - MainDashboardView (Quick Scan Card -> triggers Phase 7 flow)       │
├────────────────────────────────────────────────────────────────────────┤
│ Session & Connectivity (Phases 4 & 5)                                  │
│   - AuthManager & KeychainHelper (JWT Bearer Token Provider)          │
│   - ServerConnectionManager (Wi-Fi connectivity, health probe, latency)│
├────────────────────────────────────────────────────────────────────────┤
│ Typed Networking & Multipart Layer (Phase 3)                          │
│   - NetworkClient & URLSessionTransport                               │
│   - MultipartFormDataEncoder (RFC 7578 compliant)                      │
│   - APIEndpoint abstraction (`APIEndpoint.analyze(formData:)`)         │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Reconciled Backend API Contract (`POST /api/analyze`)

The existing FastAPI backend defines the complete image analysis contract in `backend/main.py`, `backend/core/upload_validator.py`, `backend/core/concurrency.py`, `backend/core/rate_limiter.py`, and `app/core.py`.

### 3.1 HTTP Request Specification

- **Path:** `/api/analyze`
- **HTTP Method:** `POST`
- **Authentication:** `Authorization: Bearer <access_token>` (Mandatory, verified via `get_current_active_user`)
- **Content-Type:** `multipart/form-data; boundary=...`
- **Rate Limit:** 10 requests per minute per IP on this endpoint (`429 Too Many Requests`)
- **Host Concurrency:** Strict semaphore of 2 concurrent worker slots (`ConcurrencyLimiter`) to protect M4 neural engine and memory bandwidth.

### 3.2 Multipart Form Fields

> [!WARNING]
> **Specification Reconciliation Note:**  
> The backend accepts three multi-modal inputs: `text`, `image`, and `audio`. The fields `symptoms`, `mode`, and `language` **do NOT exist** on the backend. Any patient symptoms or clinical questions must be passed in the `text` field.

| Field Name | Type | Required | Description | Constraints & Validation |
| :--- | :--- | :--- | :--- | :--- |
| `text` | String (Form field) | Optional* | Query, patient symptoms, context, or medicine name | UTF-8 text string. |
| `image` | Binary File | Optional* | Image of medicine packaging, blister pack, or prescription | Max 10 MB (10,485,760 bytes). Supported MIME types: `image/jpeg`, `image/png`, `image/webp`. Validated with magic byte inspection (PIL). Max dimensions: 10,000 × 10,000 px. |
| `audio` | Binary File (List) | Optional* | Audio recording(s) for transcription | Max 25 MB per file, max 5 files. Supported: `.wav`, `.mp3`, `.m4a`, `.aac`, `.ogg`, `.flac`. |

*\*At least one of `text`, `image`, or `audio` must be provided. If all three are omitted, the backend returns `400 Bad Request` with `"At least one input (text, image, audio) is required"`.*

### 3.3 HTTP Status Codes & Error Handling

| Status Code | Reason | Cause / Detail | Client Handling Strategy |
| :--- | :--- | :--- | :--- |
| `200 OK` | Analysis completed | Pipeline finished successfully | Decode `AnalysisResultResponse` and transition to Result View. |
| `400 Bad Request` | Validation failure | Missing all inputs, file >10 MB, invalid MIME type, spoofed image, or decompression bomb | Display error toast/alert with the specific backend message (e.g., *"Image file size exceeds maximum limit of 10MB"*). Note: file size rejection returns **400**, not 413. |
| `401 Unauthorized` | Auth token invalid or expired | Token missing, invalid signature, or expired (60 min default lifetime) | **No refresh token endpoint exists.** Client must clear stored tokens from Keychain via `AuthManager.logout()` and redirect user to Login screen. |
| `422 Validation Error` | FastAPI schema rejection | Missing required multipart structure or corrupted multipart boundary | Log diagnostic error; retry request creation. |
| `429 Too Many Requests` | Rate limit exceeded | Exceeded 10 requests/min per IP | Display countdown toast from `Retry-After` header (or parse detail string: `"Rate limit exceeded. Try again in X seconds."`). |
| `500 Internal Error` | Pipeline processing crash | Unhandled exception in OCR or LLM inference | Display non-fatal error card with retry option and request ID. |
| `503 Service Unavailable` | Concurrency saturated | Concurrency limiter acquisition timeout (default timeout 0.0s) | Backend returns `{"detail": "Server is busy processing other requests. Please try again shortly."}` with `Retry-After: 5`. Client should display "Server busy" indicator and retry after 5 seconds. |

### 3.4 Response Data Schema (`AnalysisResultResponse`)

The backend returns a unified `AnalysisResultResponse` object containing the clinical card, metadata, and pipeline stage timings:

```swift
// MARK: - Reconciled Analysis Response Models

public struct AnalysisResultResponse: Decodable, Sendable {
    public let analysisId: Int?
    public let card: AnalysisSummaryCard
    public let meta: AnalysisMetadata
    public let timings: [String: Int]?
    
    enum CodingKeys: String, CodingKey {
        case analysisId = "analysis_id"
        case card
        case meta
        case timings
    }
}

public struct AnalysisSummaryCard: Decodable, Sendable {
    public let userText: String?
    public let ocrText: String?
    public let llmOutput: String          // Clinical narrative in Markdown format
    public let retrieved: [RetrievedChunk]?
    
    enum CodingKeys: String, CodingKey {
        case userText = "user_text"
        case ocrText = "ocr_text"
        case llmOutput = "llm_output"
        case retrieved
    }
}

public struct RetrievedChunk: Decodable, Sendable {
    public let doc: String?
    public let score: Double?
    public let source: String?
}

public struct AnalysisMetadata: Decodable, Sendable {
    public let model: String?
    public let ragUsed: Bool?
    public let chunksRetrieved: Int?
    public let ocrStatus: String?        // "success", "no_text_found", "ocr_error", "ocr_disabled"
    public let ocrConfidence: Double?
    public let mismatch: String?         // Always null in current backend pipeline
    public let emergencyFastPath: Bool?
    
    enum CodingKeys: String, CodingKey {
        case model
        case ragUsed = "rag_used"
        case chunksRetrieved = "chunks_retrieved"
        case ocrStatus = "ocr_status"
        case ocrConfidence = "ocr_confidence"
        case mismatch
        case emergencyFastPath = "emergency_fast_path"
    }
}
```

### 3.5 Clinical Presentation Strategy (Markdown-Driven UI)

> [!IMPORTANT]
> **No Discrete Clinical JSON Fields:**  
> The backend does **not** return separate fields for `activeIngredients`, `dosageInstructions`, `contraindications`, etc. Instead, the backend LLM generates a structured, formatted clinical summary within `card.llmOutput` in **Markdown** format (containing headings, bullet points, and warning callouts).
>
> The native iOS client must render `card.llmOutput` using SwiftUI's native Markdown rendering support (`Text(LocalizedStringKey(markdown))`) or a dedicated Markdown parser component within an OLED-styled container card, rather than attempting to bind to nonexistent discrete JSON keys.

---

## 4. Native iOS Implementation Architecture

### 4.1 System Permissions (`Info.plist`)

The following privacy permission keys must be declared with clear user-facing rationale:

```xml
<key>NSCameraUsageDescription</key>
<string>MediScanAI requires access to your camera to scan medicine packaging, blister packs, and prescriptions.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>MediScanAI requires access to your photo library to select medicine images for analysis.</string>
```

### 4.2 Capture Pipeline (`AVFoundation` & `PhotosUI`)

1. **`CameraService` (`AVFoundation`):**
   - Configures `AVCaptureSession` with `.photo` preset.
   - Manages back wide-angle camera (`AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)`).
   - Video orientation locked to portrait; continuous autofocus (`.continuousAutoFocus`) and auto-exposure.
   - Emits live frames to SwiftUI preview layer via `AVCaptureVideoPreviewLayer`.
   - Captures high-resolution still image via `AVCapturePhotoOutput`.
2. **`PhotoPicker` (`PhotosUI`):**
   - Wraps modern `PHPickerViewController` for out-of-process secure image selection.
   - Filters to images only (`PHPickerFilter.images`), single selection mode.
3. **Client-Side Image Optimization:**
   - Pre-flight resize: Max dimension 2048px (maintains text sharpness for PaddleOCR while reducing payload).
   - Recompression: Compress to JPEG format with `compressionQuality = 0.85` (typical output: 800 KB – 1.5 MB, well below the 10 MB ceiling).

### 4.3 Analysis State Machine (`AnalysisViewModel`)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> SelectingSource: Tap "Scan Medicine"
    SelectingSource --> Viewfinder: Choose Camera
    SelectingSource --> PhotoPicker: Choose Library
    Viewfinder --> Previewing: Photo Captured
    PhotoPicker --> Previewing: Image Selected
    Previewing --> Viewfinder: Tap Retake
    Previewing --> Uploading: Tap "Analyze Medicine"
    Uploading --> Processing: Upload Complete (100%)
    Processing --> Completed: 200 OK Received
    Processing --> Failed: Error / Timeout / 4xx / 5xx
    Uploading --> Failed: Network Drop
    Failed --> Previewing: Tap Retry
    Completed --> Idle: Tap "Done" / Save
```

---

## 5. UI / UX Design Specifications (OLED Monochromatic)

Following the OLED Monochromatic Design System (Phase 2):

1. **Viewfinder Screen (`CameraScanView`):**
   - Background: Pure Black (`#000000`).
   - Guide Frame: Rounded rectangular bounding box with Zinc `#71717A` corner brackets indicating optimal packaging alignment.
   - Hint: Centered subheadline: *"Align medicine packaging or label within frame"*.
   - Shutter Button: Outer ring `#FFFFFF` (72pt), inner circle `#FFFFFF` with haptic feedback (`UIImpactFeedbackGenerator(.medium)`).
   - Secondary Controls: Flash toggle (top-right), Photo library button (bottom-left), Dismiss button (top-left).
2. **Preview Screen (`ImagePreviewView`):**
   - Shows captured image centered with rounded corners.
   - Optional text field: *"Add symptoms or questions (optional)"* (maps to the `text` multipart field).
   - Dual actions: Secondary button *"Retake"* (OLED outlined), Primary button *"Analyze Medicine"* (OLED solid white).
3. **Uploading & Processing Screen (`AnalysisProgressView`):**
   - Deterministic upload bar: *"Uploading image... 45%"*.
   - Processing phase: Monochromatic pulsating HUD: *"Extracting text & analyzing clinical data..."*.
   - Latency expectation: Indeterminate progress indicator with stage awareness (e.g. *"Running OCR & neural analysis..."*).
     > [!NOTE]
     > The claim of *"Average analysis time: 2–4 seconds"* is removed. When running local Llama 3 on M4 CPU/Neural Engine, processing time is typically 10–25 seconds. Cloud API inference runs in 2–4 seconds. Emergency queries complete in <500ms via fast-path. The UI must accommodate this range gracefully without premature timeouts (URLSession timeout recommended: 60s).
4. **Analysis Result Screen (`AnalysisResultView`):**
   - Top Header: Analysis Summary title, formatted timestamp.
   - Status Badge: Monochromatic badge indicating OCR status rather than verified pharmacology:
     - `[● Label Text Extracted]` when `meta.ocrStatus == "success"`.
     - `[▲ Text Detection Low / Absent]` when `meta.ocrStatus == "no_text_found"`.
     - `[● Direct Query]` when analyzed from text only.
     *(Note: `meta.mismatch` is null; the backend pipeline does not perform automated clinical mismatch verification.)*
   - Main Content: Expandable OLED Card rendering `card.llmOutput` as formatted Markdown (sections, therapeutic uses, dosage, and warnings).
   - Extracted OCR Text Drawer: Optional collapsible card displaying raw `card.ocrText` for clinical transparency.
   - Knowledge Base Context: Collapsible card listing `card.retrieved` sources if RAG was utilized (`meta.ragUsed == true`).
   - Mandatory Medical Disclaimer footer permanently rendered at bottom.
5. **Error & Recovery States:**
   - Network timeout: Shows Wi-Fi recovery card with direct link to Settings.
   - Server busy (503): Shows "Server is busy processing other requests" with a 5-second retry countdown (`Retry-After: 5`).
   - Rate limit (429): Shows cooldown countdown timer from `Retry-After`.
   - Unreadable / oversized image (400): Displays clear guidance on glare reduction, focus, and framing, or re-compression failure.
   - Session expired (401): Alerts user that session expired and navigates to Login.

---

## 6. Implementation Roadmap & Commit Plan

Phase 7 implementation will follow strict Conventional Commits in logical order:

| Step | Scope | Commit Message | Description |
| :--- | :--- | :--- | :--- |
| **P7-01** | `feat(ios)` | `feat(ios): add camera and photo library usage descriptions to Info.plist` | Declare privacy descriptions |
| **P7-02** | `feat(ios)` | `feat(ios): implement CameraService and PhotosUI image picker` | AVFoundation capture & PHPicker |
| **P7-03** | `feat(ios)` | `feat(ios): add multipart image compression and analysis API endpoint` | Image optimization & `POST /api/analyze` |
| **P7-04** | `feat(ios)` | `feat(ios): implement AnalysisViewModel with upload progress and state machine` | State management & networking binding |
| **P7-05** | `feat(ios)` | `feat(ios): build capture viewfinder, image preview, and results UI screens` | Monochromatic OLED SwiftUI views |
| **P7-06** | `test(ios)` | `test(ios): add unit tests for image compression, API models, and view model` | Comprehensive XCTest suite |
| **P7-07** | `docs(spec)`| `docs(spec): document Phase 7 image capture architecture and verification` | Spec updates and checklist completion |

---

## 7. Sign-Off & Readiness Confirmation

- [x] Host and CI/CD operations baseline fully validated (Phase 6.5).
- [x] Backend endpoint contract and schemas audited against actual FastAPI implementation (`backend/main.py`, `backend/core/upload_validator.py`, `backend/core/concurrency.py`).
- [x] Multipart form fields reconciled: `text`, `image`, `audio` (removed `symptoms`, `mode`, `language`).
- [x] Response DTO aligned with `AnalysisResultResponse` / `AnalysisSummaryCard` / `AnalysisMetadata`.
- [x] Error codes corrected: 400 for file size, 503 for concurrency saturation, 401 session expiry without refresh token.
- [x] Pharmacological verification semantics reconciled: neutral label extraction badge, mismatch null documented.
- [x] Realistic latency profile documented (10–25s local Ollama / 2–4s cloud / <500ms emergency).
- [x] Markdown-driven rendering strategy for `llm_output` established.
- [x] Zero Phase 7 feature code written in this turn.
- [x] Repository ready for Phase 7 kickoff upon user authorization.
