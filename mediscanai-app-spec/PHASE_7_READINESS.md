# MediScanAI — Phase 7 Readiness & Technical Specification
## Image Capture & Multi-Modal Analysis Pipeline

**Status:** Specification Reconciled & Verified Against Backend Contract (Final Type-Safety & Evidence Pass)  
**Target Platform:** iOS 17.0+ (SwiftUI, Swift 5 / Concurrency)  
**Host Backend:** FastAPI + PaddleOCR + FAISS + Llama 3 / Medical KG  
**Date:** November 20, 2026  
**Implementation State:** **NOT STARTED** (This document establishes the architecture and readiness baseline prior to Phase 7 implementation).

---

## 1. Executive Summary & Boundaries

Phase 7 brings the core vision of MediScanAI to life on native iOS: allowing patients and clinicians to photograph or select medicine packaging, blister packs, bottles, or prescriptions, transmit the image securely to the local backend, and receive AI-generated health information and medicine-label analysis based on OCR text extraction and reference retrieval.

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
│   - Components: AppButton, AppCard, AppCapsule, NoticeBanner          │
├────────────────────────────────────────────────────────────────────────┤
│ Navigation & Coordinator (Phase 6 - NAV-01 to NAV-04)                 │
│   - AppCoordinator & AppTab                                           │
│   - HomeView & RecentAnalysisCard (triggers Phase 7 scan sheet)       │
├────────────────────────────────────────────────────────────────────────┤
│ Session & Connectivity (Phases 4 & 5)                                  │
│   - AuthManager & KeychainStorage (JWT Bearer Token Provider)         │
│   - ServerConnectionManager (Wi-Fi connectivity, health probe, latency)│
├────────────────────────────────────────────────────────────────────────┤
│ Typed Networking & Multipart Layer (Phase 3)                          │
│   - NetworkClient & URLSessionTransport                               │
│   - MultipartFormDataEncoder & AnalysisUploadPayload (RFC 7578)       │
│   - APIEndpoint.analyze (timeout: 120.0s)                             │
│   - AnalysisResultResponse & AnalysisSummaryCard                      │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Reconciled Backend API Contract (`POST /api/analyze`)

The existing FastAPI backend defines the complete image analysis contract in `backend/main.py`, `backend/core/upload_validator.py`, `backend/core/concurrency.py`, `backend/core/rate_limiter.py`, `app/core.py`, and `app/formatter.py`.

### 3.1 HTTP Request Specification

- **Path:** `/api/analyze`
- **HTTP Method:** `POST`
- **Authentication:** `Authorization: Bearer <access_token>` (Mandatory, verified via `get_current_active_user`)
- **Content-Type:** `multipart/form-data; boundary=...`
- **Rate Limit:** 10 requests per minute per authenticated user on this endpoint (`429 Too Many Requests`)
- **Host Concurrency:** Strict semaphore of 2 concurrent worker slots (`AnalysisSlotManager`) to protect M4 neural engine and unified memory bandwidth.
- **Client Timeout:** **120.0 seconds** (`APIEndpoint.analyze.timeoutInterval = 120.0`).

### 3.2 Multipart Form Fields

> [!WARNING]
> **Specification Reconciliation Note:**  
> The backend accepts three multi-modal inputs: `text`, `image`, and `audio`. The fields `symptoms`, `mode`, and `language` **do NOT exist** on the backend. Any patient symptoms or clinical questions must be passed in the `text` field.

| Field Name | Type | Required | Description | Constraints & Validation |
| :--- | :--- | :--- | :--- | :--- |
| `text` | String (Form field) | Optional* | Query, patient symptoms, context, or medicine name | UTF-8 text string. Max 4,000 characters (`backend/core/upload_validator.py:33`). |
| `image` | Binary File | Optional* | Image of medicine packaging, blister pack, or prescription | Max 10 MB ($10 \times 1024 \times 1024 = 10,485,760$ bytes). Extensions: strictly `.jpg`, `.jpeg`, `.png`, `.webp`. Verified binary magic bytes (`FF D8 FF`, `89 50 4E 47`, `RIFF...WEBP`). Min size 8 bytes. Max dimensions $10,000 \times 10,000$ px. |
| `audio` | Binary File (List) | Optional* | Voice audio recording(s) for transcription | Max 25 MB ($25 \times 1024 \times 1024 = 26,214,400$ bytes) per file. Max 5 clips. Extensions: strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a`. Verified binary magic bytes. Min size 4 bytes. |

*\*At least one of `text`, `image`, or `audio` must be provided. If all three are omitted, the backend returns `400 Bad Request` with `"At least symptom text, recorded audio, or a medicine image must be provided."`*

### 3.3 HTTP Status Codes & Error Handling

| Status Code | Reason | Cause / Detail | Client Handling Strategy |
| :--- | :--- | :--- | :--- |
| `200 OK` | Analysis completed | Pipeline finished successfully | Decode `AnalysisResultResponse` and transition to Result View. |
| `400 Bad Request` | Validation failure | Missing all inputs, file >10 MB, invalid extension, spoofed signature, or corrupted file | Display error alert with the specific backend message (e.g., *"Image file size exceeds maximum limit of 10MB"*). Note: file size rejection returns **400**, not 413. |
| `401 Unauthorized` | Auth token invalid or expired | Token missing, invalid signature, or expired (60 min default lifetime) | **No refresh token endpoint exists.** Client must clear stored tokens from Keychain via `KeychainStorage.delete(key:)` and redirect user to Login screen. |
| `422 Validation Error` | FastAPI schema rejection | Missing required multipart structure or corrupted multipart boundary | Log diagnostic error; verify `MultipartFormDataEncoder` boundary. |
| `429 Too Many Requests` | Rate limit exceeded | Exceeded 10 requests/min per user | Display countdown toast from `Retry-After` header: `"Rate limit exceeded. Please wait X seconds..."`. |
| `500 Internal Error` | Pipeline processing crash | Unhandled exception in OCR or LLM inference | Display non-fatal error card with retry option. |
| `503 Service Unavailable` | Concurrency saturated | Concurrency slots saturated (`MAX_CONCURRENT_ANALYSES = 2`) | Backend returns `{"detail": "MediScanAI is currently processing maximum concurrent clinical analyses..."}` with `Retry-After: 5`. Client displays "Server busy" indicator and retries after 5 seconds. |
| `503 Service Unavailable` | Backend unready | OCR or ML weights not prewarmed | Displays startup initialization message without `Retry-After`. |

---

## 4. Response Data Schema & Field-by-Field Mapping

**Source Files:** `backend/main.py:407-442`, `app/core.py:865-920`, `app/formatter.py:4-25`, `data/diseases_faiss_data.jsonl`, `ios/.../AnalysisModels.swift`

### 4.1 Response Architecture & Timing Pop Behavior
In `backend/main.py`, internal pipeline timings (`pipeline_timings`) are **popped** from the result dictionary and merged into `stage_timings`. The API response JSON returns a single top-level `timings` object (`Dict[str, Any]`). There is no separate `pipeline_timings` in the HTTP response.

### 4.2 Exact Swift DTO Models

The recommended models for Phase 7 implementation provide full type-safety for heterogeneous preview values and non-integer timing flags:

```swift
import Foundation

// MARK: - Heterogeneous Preview Value

public enum PreviewValue: Codable, Equatable {
    case string(String)
    case stringArray([String])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([String].self) {
            self = .stringArray(array)
        } else {
            throw DecodingError.typeMismatch(
                PreviewValue.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected String or [String] for PreviewValue"
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s):
            try container.encode(s)
        case .stringArray(let arr):
            try container.encode(arr)
        }
    }
}

// MARK: - Heterogeneous Timing Value

public enum TimingValue: Codable, Equatable {
    case integer(Int)
    case boolean(Bool)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self = .integer(intVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .boolean(boolVal)
        } else {
            throw DecodingError.typeMismatch(
                TimingValue.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected Int or Bool for TimingValue"
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .integer(let i):
            try container.encode(i)
        case .boolean(let b):
            try container.encode(b)
        }
    }

    public var intValue: Int? {
        if case .integer(let i) = self { return i }
        return nil
    }

    public var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }
}

// MARK: - Retrieved Entity Item

public struct RetrievedItem: Codable, Equatable {
    public let key: String
    public let score: Double
    public let preview: [String: PreviewValue]?

    public init(key: String, score: Double, preview: [String: PreviewValue]? = nil) {
        self.key = key
        self.score = score
        self.preview = preview
    }
}

// MARK: - Retrieved Entities Container

public struct RetrievedEntities: Codable, Equatable {
    public let diseases: [RetrievedItem]?
    public let drugs: [RetrievedItem]?
    public let drugDict: [RetrievedItem]?
    public let drugsFromOcr: [RetrievedItem]?
    public let graphDiseases: [RetrievedItem]?
    public let graphDrugs: [RetrievedItem]?

    public init(
        diseases: [RetrievedItem]? = nil,
        drugs: [RetrievedItem]? = nil,
        drugDict: [RetrievedItem]? = nil,
        drugsFromOcr: [RetrievedItem]? = nil,
        graphDiseases: [RetrievedItem]? = nil,
        graphDrugs: [RetrievedItem]? = nil
    ) {
        self.diseases = diseases
        self.drugs = drugs
        self.drugDict = drugDict
        self.drugsFromOcr = drugsFromOcr
        self.graphDiseases = graphDiseases
        self.graphDrugs = graphDrugs
    }

    private enum CodingKeys: String, CodingKey {
        case diseases
        case drugs
        case drugDict = "drug_dict"
        case drugsFromOcr = "drugs_from_ocr"
        case graphDiseases = "graph_diseases"
        case graphDrugs = "graph_drugs"
    }
}

// MARK: - Analysis Summary Card

public struct AnalysisSummaryCard: Codable, Equatable {
    public let userText: String?
    public let ocrText: String?
    public let llmOutput: String?
    public let retrieved: RetrievedEntities?

    public init(
        userText: String? = nil,
        ocrText: String? = nil,
        llmOutput: String? = nil,
        retrieved: RetrievedEntities? = nil
    ) {
        self.userText = userText
        self.ocrText = ocrText
        self.llmOutput = llmOutput
        self.retrieved = retrieved
    }

    private enum CodingKeys: String, CodingKey {
        case userText = "user_text"
        case ocrText = "ocr_text"
        case llmOutput = "llm_output"
        case retrieved
    }
}

// MARK: - Analysis Metadata

public struct AnalysisMetadata: Codable, Equatable {
    public let mismatch: String?
    public let mismatchDetails: String?
    public let ocrStatus: String?
    public let fastPath: Bool?
    public let ocrErrorType: String?

    public init(
        mismatch: String? = nil,
        mismatchDetails: String? = nil,
        ocrStatus: String? = nil,
        fastPath: Bool? = nil,
        ocrErrorType: String? = nil
    ) {
        self.mismatch = mismatch
        self.mismatchDetails = mismatchDetails
        self.ocrStatus = ocrStatus
        self.fastPath = fastPath
        self.ocrErrorType = ocrErrorType
    }

    private enum CodingKeys: String, CodingKey {
        case mismatch
        case mismatchDetails = "mismatch_details"
        case ocrStatus = "ocr_status"
        case fastPath = "fast_path"
        case ocrErrorType = "ocr_error_type"
    }
}

// MARK: - Live Analysis Result Response (POST /api/analyze)

public struct AnalysisResultResponse: Codable, Equatable {
    public let card: AnalysisSummaryCard
    public let meta: AnalysisMetadata?
    public let analysisId: Int?
    public let timings: [String: TimingValue]?

    public init(
        card: AnalysisSummaryCard,
        meta: AnalysisMetadata? = nil,
        analysisId: Int? = nil,
        timings: [String: TimingValue]? = nil
    ) {
        self.card = card
        self.meta = meta
        self.analysisId = analysisId
        self.timings = timings
    }

    private enum CodingKeys: String, CodingKey {
        case card
        case meta
        case analysisId = "analysis_id"
        case timings
    }
}
```

### 4.3 Type-Safety Notes for Phase 7 Implementation
1. **Retrieved Preview Heterogeneity:**  
   In `data/diseases_faiss_data.jsonl` and `app/core.py:585`, the `"symptoms"` candidate attribute is an **array of strings** (`[String]`), while `"disease"`, `"brand_name"`, and `"generic_name"` are strings. Decoding strictly with `[String: String]?` will throw `DecodingError.typeMismatch` when disease chunk symptoms are returned. The recommended `PreviewValue` enum handles both cases safely.
2. **Timing Value Types:**  
   All elapsed duration metrics ending in `_ms` in `timings` are strictly **integers** (`Int`, represented as `TimingValue.integer(Int)`). In the event of an unhandled OCR extraction error, the pipeline also inserts a boolean flag (`"ocr_failed": true`, represented as `TimingValue.boolean(Bool)`). The `[String: TimingValue]` map avoids `typeMismatch` in all execution paths.

### 4.4 Field-by-Field Backend-to-Swift Mapping Table

| Backend JSON Path | JSON Type | Nullable? | Swift Struct | Swift Property | CodingKey | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `analysis_id` | Integer | No (in 200 OK) | `AnalysisResultResponse` | `analysisId: Int?` | `analysis_id` | Autoincrement ID in PostgreSQL `analyses` table |
| `card` | Object | No | `AnalysisResultResponse` | `card: AnalysisSummaryCard` | `card` | Summary card container |
| `card.user_text` | String | Yes | `AnalysisSummaryCard` | `userText: String?` | `user_text` | User's query/symptom text |
| `card.ocr_text` | String | Yes | `AnalysisSummaryCard` | `ocrText: String?` | `ocr_text` | Joined OCR text (empty string if no image) |
| `card.llm_output` | String | Yes | `AnalysisSummaryCard` | `llmOutput: String?` | `llm_output` | AI-generated Markdown analysis |
| `card.retrieved` | Object | Yes | `AnalysisSummaryCard` | `retrieved: RetrievedEntities?` | `retrieved` | Multi-channel retrieval candidates container |
| `card.retrieved.diseases` | Array | Yes | `RetrievedEntities` | `diseases: [RetrievedItem]?` | `diseases` | Ranked disease candidates from symptom query |
| `card.retrieved.drugs` | Array | Yes | `RetrievedEntities` | `drugs: [RetrievedItem]?` | `drugs` | Ranked drug candidates from symptom query |
| `card.retrieved.drug_dict` | Array | Yes | `RetrievedEntities` | `drugDict: [RetrievedItem]?` | `drug_dict` | Drug candidates from OCR against NDC dictionary |
| `card.retrieved.drugs_from_ocr`| Array | Yes | `RetrievedEntities` | `drugsFromOcr: [RetrievedItem]?` | `drugs_from_ocr`| Drug candidates from OCR against FDA label index |
| `card.retrieved.graph_diseases`| Array | Yes | `RetrievedEntities` | `graphDiseases: [RetrievedItem]?` | `graph_diseases`| Neo4j disease neighborhood candidates (if enabled) |
| `card.retrieved.graph_drugs` | Array | Yes | `RetrievedEntities` | `graphDrugs: [RetrievedItem]?` | `graph_drugs` | Neo4j drug interaction candidates (if enabled) |
| `card.retrieved.*[i].key` | String | No | `RetrievedItem` | `key: String` | `key` | Chunk or entity identifier |
| `card.retrieved.*[i].score` | Float | No | `RetrievedItem` | `score: Double` | `score` | Cross-encoder similarity score |
| `card.retrieved.*[i].preview` | Object | Yes | `RetrievedItem` | `preview: [String: PreviewValue]?`| `preview` | Heterogeneous dictionary (`String` or `[String]`) |
| `meta` | Object | Yes | `AnalysisResultResponse` | `meta: AnalysisMetadata?` | `meta` | Pipeline metadata container |
| `meta.ocr_status` | String | No | `AnalysisMetadata` | `ocrStatus: String?` | `ocr_status` | Strict enum: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"` |
| `meta.ocr_error_type` | String | Yes | `AnalysisMetadata` | `ocrErrorType: String?` | `ocr_error_type` | Exception class name if OCR threw error |
| `meta.mismatch` | String | Yes (always null) | `AnalysisMetadata` | `mismatch: String?` | `mismatch` | Reserved for label mismatch verification |
| `meta.mismatch_details` | String | Yes | `AnalysisMetadata` | `mismatchDetails: String?` | `mismatch_details` | Context note regarding verification status |
| `meta.fast_path` | Boolean | Yes | `AnalysisMetadata` | `fastPath: Bool?` | `fast_path` | `true` if emergency fast-path engaged |
| `timings` | Object | Yes | `AnalysisResultResponse` | `timings: [String: TimingValue]?` | `timings` | Milliseconds duration map (integers & boolean flags) |

### 4.5 Clinical Presentation Strategy (Markdown-Driven UI)

> [!IMPORTANT]
> **No Discrete Clinical JSON Fields:**  
> The backend does **not** return separate fields for `activeIngredients`, `dosageInstructions`, `contraindications`, etc. Instead, the backend LLM generates a structured, formatted narrative summary within `card.llmOutput` in **Markdown** format (containing headings, bullet points, and warning callouts).
>
> The native iOS client must render `card.llmOutput` using SwiftUI's native Markdown rendering support (`Text(LocalizedStringKey(markdown))`) or a dedicated Markdown parser component within an OLED-styled container card, rather than attempting to bind to nonexistent discrete JSON keys.

---

## 5. UI / UX Design Specifications (OLED Monochromatic)

Following the OLED Monochromatic Design System (Phase 2):

1. **Viewfinder Screen (`CameraScanView`):**
   - Background: Pure Black (`#000000`).
   - Guide Frame: Rounded rectangular bounding box with Zinc `#71717A` corner brackets indicating optimal packaging alignment.
   - Hint: Centered subheadline: *"Align medicine packaging or label within frame"*.
   - Shutter Button: Outer ring `#FFFFFF` (72pt), inner circle `#FFFFFF` with haptic feedback (`HapticFeedback.medium()`).
   - Secondary Controls: Flash toggle (top-right), Photo library button (bottom-left), Dismiss button (top-left).
2. **Preview Screen (`ImagePreviewView`):**
   - Shows captured image centered with rounded corners.
   - Optional text field: *"Add symptoms or questions (optional)"* (maps to the `text` multipart field).
   - Dual actions: Secondary button *"Retake"* (`AppButton(style: .secondary)`), Primary button *"Analyze Medicine"* (`AppButton(style: .primary)`).
3. **Uploading & Processing Screen (`AnalysisProgressView`):**
   - Deterministic upload bar: *"Uploading image... 45%"*.
   - Processing phase: Monochromatic pulsating HUD: *"Extracting text & analyzing medicine information..."*.
   - Stage awareness: Displays current step (`"Running OCR extraction..."`, `"Searching medical indices..."`, `"Synthesizing health guidance..."`).
   - Latency Profile:
     - **Directly Measured Generation (M4 CPU):** p50 = 22.6s, p95 = 42.9s, max = 51.4s (at 8.3–11.1 tok/sec).
     - **Directly Measured Emergency Fast-Path:** <500ms end-to-end (guardrail decision 0.01ms).
     - **Operational Estimates:** Online API 2–4s; PaddleOCR 200–800ms; Wi-Fi upload 2–5s.
     - **Client Timeout Ceiling:** **120.0 seconds** (`APIEndpoint.analyze.timeoutInterval = 120.0`), providing a 2x failure boundary over peak duration under concurrency.
4. **Analysis Result Screen (`AnalysisResultView`):**
   - Top Header: Analysis Summary title, formatted timestamp.
   - Status Badge: Monochromatic badge indicating OCR label status:
     - `[● Label Text Extracted]` when `meta.ocrStatus == "SUCCESS"`.
     - `[▲ Text Detection Low / Absent]` when `meta.ocrStatus == "EMPTY"`.
     - `[⚠️ OCR Processing Failed]` when `meta.ocrStatus == "FAILED"`.
     - `[● Direct Query]` when `meta.ocrStatus == "SKIPPED"`.
     - `[⚡ Emergency Fast-Path]` when `meta.fastPath == true`.
     *(Note: `meta.mismatch` is null; the backend pipeline does not perform automated clinical mismatch verification.)*
   - Main Content: Expandable OLED Card (`AppCard`) rendering `card.llmOutput` as formatted Markdown (sections, therapeutic uses, dosage, and warnings).
   - Extracted OCR Text Drawer: Optional collapsible card displaying raw `card.ocrText` for transparency.
   - Reference Sources Drawer: Collapsible card listing retrieved candidates from `card.retrieved`.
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
| **P7-06** | `test(ios)` | `test(ios): add unit tests for image compression, API models, and view model` | Comprehensive XCTest suite (see below) |
| **P7-07** | `docs(spec)`| `docs(spec): document Phase 7 image capture architecture and verification` | Spec updates and checklist completion |

### Explicit Test Requirements for Step P7-06:
The existing 13 passing tests in `NetworkingTests.swift` validated single string mocks. Step **P7-06** must add two mandatory XCTest cases:
1. **`testAnalysisResultResponseDecoding_withArraySymptoms`:** Validates decoding of a response fixture where `card.retrieved.diseases[0].preview.symptoms` is `[String]`.
2. **`testAnalysisResultResponseDecoding_withOcrFailedTimingFlag`:** Validates decoding of an error/fallback response fixture where `timings["ocr_failed"]` is `true`.

---

## 7. Sign-Off & Readiness Confirmation

- [x] Host and CI/CD operations baseline fully validated (Phase 6.5).
- [x] Backend endpoint contract and schemas audited against actual FastAPI implementation (`backend/main.py`, `backend/core/upload_validator.py`, `backend/core/concurrency.py`, `app/core.py`, `app/formatter.py`).
- [x] Multipart form fields reconciled: `text`, `image`, `audio` (removed `symptoms`, `mode`, `language`).
- [x] Response DTO aligned with `AnalysisResultResponse` / `AnalysisSummaryCard` / `RetrievedEntities` / `RetrievedItem` / `AnalysisMetadata`.
- [x] Field-by-field mapping table complete with types, nullability, and CodingKeys.
- [x] Type safety for `preview` (`PreviewValue`) and `timings` (`TimingValue`) fully specified.
- [x] Explicit Phase 7 XCTest requirements for heterogeneous previews and boolean timing flags added.
- [x] Clinical wording corrected: claims of "verified clinical insights" replaced with "AI-generated health information and medicine-label analysis".
- [x] `meta.ocr_status` values verified as strictly uppercase: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`.
- [x] Audio validation constraints verified: `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a`, 25MB max, 4 bytes min, 5 clips max.
- [x] Latency evidence categorized into directly measured benchmarks vs operational estimates; 120.0s client timeout documented as protective ceiling.
- [x] History DTO compatibility verified for `GET /api/analyses`, `GET /api/analyses/{id}`, and `DELETE /api/analyses/{id}`.
- [x] Error codes corrected: 400 for file size, 503 for concurrency saturation with `Retry-After: 5`, 401 session expiry without refresh token.
- [x] Zero Phase 7 feature code written in this turn.
- [x] Repository ready for Phase 7 kickoff upon user authorization.
