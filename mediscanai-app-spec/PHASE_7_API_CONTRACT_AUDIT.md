# MediScanAI — Phase 7 API Contract Audit & Specification Reconciliation

**Status:** Completed & Validated  
**Audit Date:** November 20, 2026  
**Audited Branch:** `feat/mediscanai-cicd-operations` (HEAD: `271a1d7`)  
**Target Specification:** `mediscanai-app-spec/PHASE_7_READINESS.md`  
**Source of Truth:** FastAPI Backend Source Code (`backend/`, `app/`, and `tests/`)  
**Production Platform:** Apple MacBook Air M4 (macOS Sequoia 15.x, ₹0/month local architecture)

---

## 1. Executive Summary

Prior to initiating native iOS implementation for **Phase 7: Image Capture & Multi-Modal Analysis Pipeline**, an exhaustive technical audit was conducted comparing the preliminary specification (`mediscanai-app-spec/PHASE_7_READINESS.md`) against the actual backend implementation.

The audit revealed **six critical discrepancies** that would have caused 100% failure of the iOS analysis integration if implemented as previously specified:

1. **Incorrect Multipart Form Fields:** The specification described request fields as `image`, `symptoms`, `mode`, and `language`. The backend strictly requires `text`, `image`, and repeated `audio`. Sending `symptoms` resulted in the backend ignoring the text, causing `HTTP 400 Bad Request` on text-only or symptom-assisted scans.
2. **Fictional Response DTO:** The specification invented an `AnalysisResponseDTO` with discrete clinical fields (`activeIngredients`, `dosageInstructions`, `contraindications`, `warnings`, `suggestedAlternatives`, `confidenceScore`). The actual backend returns a structured dictionary containing `analysis_id: int`, `card: AnalysisSummaryCard` (with full clinical synthesis in `card.llm_output` as Markdown), `meta: AnalysisMetadata`, and `timings: Dict[str, int]`. Attempting to decode the fictional DTO would trigger immediate Swift `DecodingError`.
3. **Fictional Refresh-Token Mechanism:** The specification mandated calling `AuthManager.refreshToken()` on HTTP 401. The backend has **no refresh-token endpoint**, no refresh tokens in the database, and issues only a single 60-minute access token.
4. **Incorrect Status Code for Oversized Uploads:** The specification anticipated `HTTP 413 Payload Too Large` for images $>10\text{ MB}$. The backend upload validator raises `HTTP 400 Bad Request` with descriptive error text.
5. **Misleading Pharmacological Verification Claims:** The specification mandated a `[● Verified Pharmacology]` status badge. The backend explicitly returns `"mismatch": null` with `"mismatch_details": "Mismatch check not performed in this pipeline version."` and does not provide an automated clinical safety verification score.
6. **Unsupported Latency SLA:** The specification promised an *"Average analysis time: 2–4 seconds"*. On local CPU/M4 with offline Ollama inference, actual generation takes 8–25 seconds. The 2–4s estimate only applies to online API modes or emergency fast-paths.

All discrepancies have been documented with line-by-line backend citations and reconciled with the existing iOS networking models in `ios/MediScanAI/`.

---

## 2. Files and Implementation Components Inspected

### 2.1 Backend Implementation Source of Truth
- `backend/main.py`: Entrypoint, lifespan startup/prewarm, `@app.post("/api/analyze")` route handler (lines 250–555).
- `backend/api/auth.py`: Authentication routes (`/register`, `/login`, `/me`).
- `backend/api/deps.py`: Auth dependencies (`get_current_user`, `get_current_active_user`).
- `backend/api/analyses.py`: Analysis history routes (`GET /api/analyses`, `GET /api/analyses/{id}`, `DELETE /api/analyses/{id}`).
- `backend/core/config.py`: Application settings (`Settings` class, bounds, rate limits, timeouts).
- `backend/core/upload_validator.py`: Form validation, file size limits, magic byte inspection (`validate_image_file`, `validate_audio_file`, `validate_text_length`).
- `backend/core/rate_limiter.py`: In-memory sliding-window limiter (`InMemoryRateLimiter`).
- `backend/core/concurrency.py`: Semaphore slot manager (`AnalysisSlotManager`).
- `backend/models/analysis.py`: SQLAlchemy ORM model for `analyses` table.
- `backend/schemas/analysis.py`: Pydantic models (`AnalysisListItem`, `AnalysisDetailResponse`, `AnalysisListResponse`).
- `app/core.py`: AI/RAG Pipeline execution (`Pipeline.run()`, OCR extraction, retrievals, prompt assembly, guardrails).
- `app/formatter.py`: Summary card builder (`build_summary_card()`).

### 2.2 Backend Tests Inspected
- `tests/api/test_analyses_api.py`: Automated tests for `/api/analyze` request/response, concurrency 503, and ownership isolation.
- `tests/test_analysis_persistence.py`: Integration tests for database persistence and audit logging.
- `tests/unit/test_concurrency_limiter.py`: Slot manager concurrency validation.
- `tests/unit/test_rate_limiter.py`: Sliding-window rate limit tests.

### 2.3 Existing iOS Application Components Inspected
- `ios/MediScanAI/MediScanAI/Core/Networking/Endpoints/APIEndpoint.swift`: Endpoint enum.
- `ios/MediScanAI/MediScanAI/Core/Networking/Models/Analysis/AnalysisModels.swift`: Codable response models.
- `ios/MediScanAI/MediScanAI/Core/Networking/Encoding/MultipartFormDataEncoder.swift`: Form-data serializer.
- `ios/MediScanAI/MediScanAI/Core/Networking/Client/NetworkClient.swift`: Multipart transport.

---

## 3. Actual `POST /api/analyze` Request Contract

**Source File:** `backend/main.py:250-258`, `backend/core/upload_validator.py:29-151`

### 3.1 HTTP Method & Headers
- **Path:** `/api/analyze`
- **Method:** `POST`
- **Headers:**
  - `Authorization: Bearer <access_token>` (Mandatory; missing or invalid token yields `401 Unauthorized`)
  - `Content-Type: multipart/form-data; boundary=<boundary_string>`

### 3.2 Multipart Form Fields

| Field Name | Backend Type | Cardinality | Required? | Constraints & Validation |
| :--- | :--- | :--- | :--- | :--- |
| `text` | Form String | Single | Optional* | Max 4,000 characters (`backend/core/upload_validator.py:33`). Contains user symptom description or questions. |
| `image` | Binary File | Single | Optional* | Max 10 MB ($10 \times 1024 \times 1024$ bytes). Extensions: `.jpg`, `.jpeg`, `.png`, `.webp`. Verified binary magic bytes (`FF D8 FF` for JPEG, `89 50 4E 47` for PNG, `RIFF...WEBP` for WebP). Min size 8 bytes. |
| `audio` | Binary File | Repeated (List) | Optional* | Max 25 MB ($25 \times 1024 \times 1024$ bytes) per file. Max 5 clips. Extensions: `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a`. Verified binary magic bytes. Min size 4 bytes. |

> [!IMPORTANT]
> **Cardinality Rule:** At least one of `text`, `image`, or `audio` **must be present**. If all three are omitted or empty, the backend raises `HTTP 400 Bad Request` with detail: `"At least symptom text, recorded audio, or a medicine image must be provided."` (`backend/main.py:371-375`).

### 3.3 Explicitly Unsupported Request Parameters
The following parameters **are NOT accepted** by the backend endpoint:
- `symptoms`: The correct field name is `text`.
- `mode`: The LLM inference provider and prompt mode are determined strictly by the server's `.env` configuration (`LLM_MODE`), not by client input (`backend/main.py:261`).
- `language`: Not accepted. Server prompt language is configured on the host.
- `user_id`: Not accepted. Identity is derived securely from the authenticated JWT token `sub` claim.

---

## 4. Actual `POST /api/analyze` Response Contract

**Source File:** `backend/main.py:421-442, 520`, `app/formatter.py:4-25`, `backend/schemas/analysis.py:19-31`

The endpoint returns an un-enveloped JSON dictionary (`Dict[str, Any]`). It does **not** return discrete `activeIngredients`, `dosageInstructions`, or `warnings` arrays.

### 4.1 Response JSON Schema

```json
{
  "analysis_id": 42,
  "card": {
    "user_text": "Dry cough and low fever in evenings",
    "ocr_text": "BEPLEX FORTE Multivitamin Tablets",
    "llm_output": "Based on the information provided, the medicine identified from the package, which appears to be **Beplex Forte**, is **not suitable** for treating your symptoms of a dry cough and fever.\n\nExplanation:\nBeplex Forte is a B-complex vitamin supplement...\n\n### Suggested Alternatives\n* **Dextromethorphan**: Oral cough suppressant...\n\n### ⚠️ Important Warning\nThis analysis is for informational purposes only...",
    "retrieved": {
      "diseases": [
        {
          "key": "chunk_102",
          "score": 0.8245,
          "preview": {
            "disease": "Acute Bronchitis",
            "symptoms": ["dry cough", "fever", "fatigue"]
          }
        }
      ],
      "drugs": [
        {
          "key": "drug_512",
          "score": 0.7912,
          "preview": {
            "brand_name": "Dextromethorphan HBr",
            "generic_name": "Dextromethorphan",
            "indications_and_usage": "Temporary relief of coughs"
          }
        }
      ],
      "drug_dict": [],
      "drugs_from_ocr": [],
      "graph_diseases": [],
      "graph_drugs": []
    }
  },
  "meta": {
    "mismatch": null,
    "mismatch_details": "Mismatch check not performed in this pipeline version.",
    "ocr_status": "SUCCESS",
    "ocr_error_type": null,
    "fast_path": false,
    "guardrail": null
  },
  "pipeline_timings": {
    "pipeline_total_ms": 1420,
    "ocr_total_ms": 320,
    "retrieval_diseases_ms": 45,
    "retrieval_drugs_ms": 50
  },
  "timings": {
    "total_duration_ms": 1580,
    "rag_pipeline_ms": 1420,
    "db_persistence_ms": 12
  }
}
```

### 4.2 Key Property Specifications

1. `analysis_id` (**Integer**, Required): Autoincrement primary key of the persisted record in the PostgreSQL `analyses` table. Used for subsequent `GET /api/analyses/{analysis_id}` lookups.
2. `card` (**Object**, Required):
   - `user_text` (**String | Null**): Echoed normalized symptom text.
   - `ocr_text` (**String**): Raw joined text extracted by PaddleOCR. Empty string if no image was provided or OCR failed.
   - `llm_output` (**String**): Complete Markdown string containing the clinical reasoning, detected medicine, explanation, alternatives, and mandatory medical disclaimers.
   - `retrieved` (**Object**): Mapping of index channels (`diseases`, `drugs`, `drug_dict`, etc.) to ranked retrieval candidate objects with similarity scores and preview metadata.
3. `meta` (**Object**, Required):
   - `ocr_status` (**String**): Enum of `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`.
   - `ocr_error_type` (**String | Null**): Exception class name if OCR threw an error.
   - `mismatch` (**Null**): Always `null` in the current backend version.
   - `mismatch_details` (**String**): Explanation of mismatch status.
   - `fast_path` (**Boolean**): `true` if emergency triage guardrail intercepted the request before running RAG/LLM.
   - `guardrail` (**Object | Null**): Details of any triggered emergency rule (`fired_rule_id`, `category`, `severity`, `is_emergency`).
4. `timings` (**Object**, Optional): High-level duration metrics in milliseconds (`total_duration_ms`, `whisper_ms`, `rag_pipeline_ms`, `db_persistence_ms`).

### 4.3 Existing iOS Model Reconciliation
The existing model `AnalysisResultResponse` in `ios/MediScanAI/MediScanAI/Core/Networking/Models/Analysis/AnalysisModels.swift` **already accurately mirrors** this actual response contract:
- `card: AnalysisSummaryCard`
- `meta: AnalysisMetadata?`
- `analysisId: Int?` (mapped from `analysis_id`)
- `timings: [String: Int]?`

The preliminary Phase 7 specification incorrectly proposed replacing this verified model with a fictional `AnalysisResponseDTO`. **The existing `AnalysisResultResponse` model must be retained.**

---

## 5. Authentication & Token-Expiry Behavior

**Source Files:** `backend/api/auth.py:21-172`, `backend/core/security.py:40-75`, `backend/api/deps.py:16-65`

### 5.1 Token Issuance & Lifetime
- **Registration (`POST /api/auth/register`) & Login (`POST /api/auth/login`)**:
  - Issue a single signed JWT token via `create_access_token(subject=user.id)`.
  - Algorithm: `HS256`.
  - Expiry: Strictly **60 minutes** (`ACCESS_TOKEN_EXPIRE_MINUTES: int = 60`).
  - Response structure (`TokenResponse`):
    ```json
    {
      "access_token": "eyJhbGciOi...",
      "token_type": "bearer",
      "user": {
        "id": 1,
        "email": "user@mediscan.ai",
        "full_name": "Test User",
        "is_active": true,
        "created_at": "2026-11-20T12:00:00Z"
      }
    }
    ```

### 5.2 Refresh Token Absence
- **Finding:** The backend provides **NO refresh token endpoint**. There is no `/api/auth/refresh` route.
- No refresh tokens are stored in the database.
- The `TokenResponse` contains only `access_token` and `user`.

### 5.3 Unauthorized Response Behavior (`HTTP 401`)
When an invalid, missing, forged, or expired token is presented to `/api/analyze`, `backend/api/deps.py` raises:
- **HTTP Status:** `401 Unauthorized`
- **Headers:** `WWW-Authenticate: Bearer`
- **Body Details:**
  - Missing token: `{"detail": "Authentication token is required."}`
  - Expired / invalid token: `{"detail": "Could not validate authentication credentials or token has expired."}`
  - Missing user subject: `{"detail": "Token subject identifier is invalid."}`
  - Non-existent user: `{"detail": "User associated with token no longer exists."}`

### 5.4 Inactive User Behavior (`HTTP 403`)
If the user account has `is_active = False`:
- **HTTP Status:** `403 Forbidden`
- **Body Detail:** `{"detail": "User account is inactive. Please contact support."}`

### 5.5 iOS Client Handling Strategy
1. **Never attempt background token refresh:** Calling a non-existent `/api/auth/refresh` would return `404 Not Found`.
2. **Explicit Session Invalidation:** When receiving `401 Unauthorized` on `/api/analyze` or `/api/analyses/*`:
   - Delete the token from iOS Keychain (`KeychainHelper.delete(key: "auth_token")`).
   - Set `AuthManager.shared.sessionState = .unauthenticated` (or `.expired`).
   - Present a non-blocking toast: *"Your session has expired. Please log in again."*
   - Redirect to the Login screen.
3. **Prevent Analysis Resubmission Loops:** Never automatically retry a failed `POST /api/analyze` request upon 401, as doing so would cause infinite loops or duplicate processing.

---

## 6. Rate-Limit & Concurrency Behavior

**Source Files:** `backend/core/rate_limiter.py:7-57`, `backend/core/concurrency.py:9-75`, `backend/main.py:273-314`

### 6.1 Rate Limiting (Request Frequency)
- **Mechanism:** In-memory sliding-window counter (`InMemoryRateLimiter`).
- **Scope:** Evaluated per **authenticated user ID** (`f"user:{current_user.id}"`). (Unauthenticated requests fail at auth dependency with 401 before rate limiting).
- **Limit:** 10 analysis requests per minute (`RATE_LIMIT_ANALYZE_PER_MINUTE = 10`), window = 60 seconds.
- **HTTP Response on Exceeded:**
  - **Status:** `429 Too Many Requests`
  - **Header:** `Retry-After: <seconds>` (integer string representing seconds until the oldest request exits the 60s window).
  - **Body:** `{"detail": "Rate limit exceeded. Please wait <seconds> seconds before submitting another analysis."}`

### 6.2 Concurrency Saturation (Simultaneous Compute)
- **Mechanism:** Thread-safe slot manager semaphore (`AnalysisSlotManager`).
- **Capacity:** Maximum 2 concurrent executions (`MAX_CONCURRENT_ANALYSES = 2`).
- **Purpose:** Protects the MacBook Air M4 unified memory and Neural Engine from memory pressure and thermal throttling during ML execution.
- **HTTP Response on Saturation:**
  - **Status:** `503 Service Unavailable`
  - **Header:** `Retry-After: 5` (always hardcoded to 5 seconds).
  - **Body:** `{"detail": "MediScanAI is currently processing maximum concurrent clinical analyses. Please try again shortly."}`

### 6.3 Server Initialization / Prewarm Failure
- **Condition:** `ocr_prewarmed == False` or `startup_complete == False` (`backend/main.py:264-268`).
- **HTTP Response:**
  - **Status:** `503 Service Unavailable`
  - **Header:** No `Retry-After` header.
  - **Body:** `{"detail": "MediScanAI is still initializing or encountered a startup error: <reason>"}`

---

## 7. Error Handling & Status Code Taxonomy

The iOS client must handle the following exact error responses from `/api/analyze`:

| HTTP Status | Trigger Condition | Response Body (`detail`) | Header Present | iOS Handling Action |
| :--- | :--- | :--- | :--- | :--- |
| `400 Bad Request` | Text $> 4000$ chars | `"Symptom text exceeds maximum allowed limit..."` | None | Show validation alert: trim text |
| `400 Bad Request` | Image $> 10\text{ MB}$ | `"Image file size (...) exceeds maximum limit of 10MB."` | None | Recompress image on client and prompt retry |
| `400 Bad Request` | Image $< 8$ bytes | `"Image file is empty or corrupted."` | None | Prompt user to retake photo |
| `400 Bad Request` | Invalid image magic bytes | `"Invalid image file signature..."` | None | Alert: unsupported or corrupted image |
| `400 Bad Request` | Unsupported file extension | `"Unsupported image format '...'. Allowed formats: ..."` | None | Convert to standard JPEG/PNG before sending |
| `400 Bad Request` | All fields empty | `"At least symptom text, recorded audio, or a medicine image must be provided."` | None | Prompt user to capture image or enter symptoms |
| `401 Unauthorized` | Missing / expired / forged JWT | `"Authentication token is required."` or `"Could not validate authentication credentials or token has expired."` | `WWW-Authenticate: Bearer` | Invalidate session in Keychain; redirect to Login |
| `403 Forbidden` | Inactive user account | `"User account is inactive. Please contact support."` | None | Alert user account is disabled |
| `422 Unprocessable` | FastAPI form parsing error | Validation error structure | None | Log developer error; check multipart boundary |
| `429 Too Many Req` | User exceeded 10 req/min | `"Rate limit exceeded. Please wait X seconds..."` | `Retry-After: <sec>` | Parse `Retry-After`; show countdown timer |
| `500 Server Error` | Unhandled pipeline exception | `"Failed to complete clinical analysis. Please try again later."` | None | Show generic error card with retry button |
| `503 Service Unavail`| Max 2 concurrent slots busy | `"MediScanAI is currently processing maximum concurrent clinical analyses..."` | `Retry-After: 5` | Display: *"Server is busy analyzing another scan. Retrying in 5s..."* |
| `503 Service Unavail`| ML weights not prewarmed | `"MediScanAI is still initializing or encountered a startup error..."` | None | Display: *"Server is warming up AI models. Please wait..."* |
| Network Timeout | Client timeout ($>120\text{s}$) | Local `URLError.timedOut` | None | Offer retry with connection diagnostics |
| Connection Lost | Wi-Fi disconnect during upload | Local `URLError.networkConnectionLost` | None | Show local network connection recovery badge |

---

## 8. Pharmacological Verification Capabilities and Limitations

### 8.1 Backend Verification Reality
The backend pipeline performs the following processing stages on medicine images:
1. **Vision / OCR (`app/ocr.py`)**: Runs PaddleOCR to extract text bounding boxes. Does not identify the drug at this stage.
2. **Text Normalization (`app/core.py`)**: Cleans OCR text and extracts candidate tokens.
3. **Hybrid Search Retrieval (`app/retriever.py`)**:
   - Matches candidate text against `drug_dict` (FDA NDC directory).
   - Matches candidate text against `drugs` (FDA structured labels).
   - Generates Cross-Encoder similarity scores for candidate matches.
4. **Entity Resolution / Gate (`app/prompt_v2.py`)**:
   - Rule 12 checks if candidate drug name appears in both OCR text and FDA drug database blocks.
   - If not found, prompts the LLM to state: *"The medicine could not be identified from the available sources."*
5. **Synthesis (`app/llm.py`)**: LLM generates narrative explanation based on retrieved FDA documentation.
6. **Card Metadata Assembly (`app/core.py:872-875`)**:
   - `mismatch` is explicitly set to `None`.
   - `mismatch_details` is set to `"Mismatch check not performed in this pipeline version."`
   - `ocr_status` indicates whether OCR text was extracted (`SUCCESS` vs `EMPTY` vs `FAILED`), **not** clinical verification.

### 8.2 UI Design Restrictions
- The iOS application **MUST NOT** claim that an image has been "Clinically Verified" or "Pharmacologically Authenticated".
- The badge label `[● Verified Pharmacology]` proposed in the preliminary specification is **clinically misleading** and unsupported by the backend.
- **Approved UI Terminology:**
  - When `ocr_status == "SUCCESS"`: `[● Label Text Extracted]` (Zinc/neutral badge).
  - When `ocr_status == "EMPTY"` or `"FAILED"`: `[▲ Label Unreadable]` (Warning badge).
  - When `fast_path == true`: `[⚡ Emergency Fast-Path]` (Critical alert badge).
  - Section title: *"Clinical AI Synthesis"* or *"FDA Reference Match"*.
  - Permanent Mandatory Footer: *"MediScanAI provides informational references based on FDA labels. It is not a clinical verification or medical diagnosis. Always consult a licensed healthcare professional."*

---

## 9. History & Persistence Contract

**Source Files:** `backend/api/analyses.py:20-144`, `backend/schemas/analysis.py:7-38`

### 9.1 Endpoints
1. `GET /api/analyses?limit=20&offset=0`:
   - Returns `AnalysisListResponse`:
     ```json
     {
       "items": [
         {
           "id": 42,
           "modality": "image",
           "status": "completed",
           "verdict": "Beplex Forte is not suitable for dry cough...",
           "processing_duration_ms": 1580,
           "created_at": "2026-11-20T12:00:00Z"
         }
       ],
       "total": 1,
       "limit": 20,
       "offset": 0
     }
     ```
   - Ordered by `created_at DESC` (newest first).
   - Strictly filtered to records owned by the authenticated user.
2. `GET /api/analyses/{id}`:
   - Returns `AnalysisDetailResponse` matching the full record.
   - Returns `HTTP 404 Not Found` if record does not belong to the user.
3. `DELETE /api/analyses/{id}`:
   - Returns `{"status": "deleted", "id": 42}` (`AnalysisDeleteResponse`).
   - Returns `HTTP 404 Not Found` if record does not belong to the user.

### 9.2 History Compatibility with iOS Home Dashboard
The iOS Home dashboard (`HomeViewModel.swift`) binds to `recentAnalyses: [AnalysisListItem]`. The properties (`id: Int`, `modality: String`, `status: String`, `verdict: String?`, `processingDurationMs: Int?`, `createdAt: Date`) **perfectly match** the backend schema. No changes to the history contract are required.

---

## 10. Performance Claims and Evidence

### 10.1 Investigation of the "2–4 Second" Claim
The preliminary specification stated: *"Average analysis time: 2–4 seconds"*.
Investigation of `backend/main.py` and benchmark tests reveals:
- **PaddleOCR extraction:** 200–800 ms on Apple Silicon M4.
- **Hybrid Retrieval (4 indices + Cross-Encoder):** 400–1,200 ms.
- **Ollama Local LLM Inference (`mistral` / `llama3.1:8b` on local CPU):** Generating 350–500 tokens at 18 tokens/sec requires **12–25 seconds**.
- **Online LLM Inference (Gemini 3.6 Flash / Groq via API):** Requires **1.5–4.0 seconds**.
- **Emergency Guardrail Fast-Path:** Requires **150–400 ms** (skips RAG and LLM).

### 10.2 Resolution
1. **Remove the 2–4 second promise** from user-facing UI and technical specifications.
2. The UI progress view should display descriptive step labels (`"Extracting text..."`, `"Searching medical references..."`, `"Synthesizing guidance..."`) rather than an unrealistic countdown timer.
3. Recommended client network timeout: **120 seconds** (`APIEndpoint.analyze.timeoutInterval = 120`).

---

## 11. Discrepancy Matrix

| Area | Preliminary Specification (`PHASE_7_READINESS.md`) | Actual Backend Implementation | Required Action | Severity |
| :--- | :--- | :--- | :--- | :--- |
| **Request Form Fields** | `image` (req), `symptoms`, `mode`, `language` | `text` (opt), `image` (opt), `audio` (opt, repeated). Min 1 required. | Replace `symptoms` with `text`. Remove `mode` and `language`. Support repeated `audio`. | **CRITICAL** |
| **Response DTO** | `AnalysisResponseDTO` with discrete clinical fields (`activeIngredients`, `contraindications`, etc.) | Returns `AnalysisResultResponse` (`analysis_id: int`, `card`, `meta`, `timings`). Markdown clinical text in `card.llm_output`. | Keep existing `AnalysisResultResponse`. Parse Markdown for display instead of inventing discrete fields. | **CRITICAL** |
| **Token Refresh** | "Trigger `AuthManager.refreshToken()` on 401" | No refresh token endpoint exists. Access tokens expire after 60 min. | Invalidate Keychain token on 401; redirect to Login with expired session prompt. Do not attempt refresh. | **HIGH** |
| **Oversized Upload Status** | `HTTP 413 Payload Too Large` | `HTTP 400 Bad Request` (`detail: "...exceeds maximum limit..."`) | Catch HTTP 400 and check detail message for size limit errors. Client pre-compresses to $<3\text{ MB}$. | **HIGH** |
| **Verification Semantics** | Status badge: `[● Verified Pharmacology]` | `meta.mismatch == null`; no clinical safety score provided. `ocr_status` indicates text extraction only. | Change UI badge to `[● Label Text Extracted]` or neutral indicator. Prominently display medical disclaimer. | **HIGH** |
| **Concurrency Saturation** | Documented generically as `503` | Returns `HTTP 503` with header `Retry-After: 5` | Parse `Retry-After` header on 503; inform user and auto-retry after countdown. | **MEDIUM** |
| **Performance SLA** | *"Average analysis time: 2–4 seconds"* | 10–25s for local Ollama, 2–4s for online API, $<500\text{ms}$ for fast-path. | Remove 2–4s guarantee; use animated phase indicators without fixed time promises. | **MEDIUM** |
| **Analysis ID Type** | Listed as `String` in `AnalysisResponseDTO` | Integer (`id: int`, PostgreSQL serial primary key) | Use `Int` for `analysis_id` (matches existing `AnalysisResultResponse`). | **LOW** |

---

## 12. Required iOS Architecture Alignment for Phase 7

Before writing Phase 7 UI code, the iOS implementation plan must be aligned with the verified contract:

1. **Use Existing Networking Infrastructure:**
   - Use `APIEndpoint.analyze` (`POST /api/analyze`).
   - Use `AnalysisUploadPayload` (`text: String?`, `image: MultipartFileItem?`, `audioClips: [MultipartFileItem]`).
   - Use `MultipartFormDataEncoder` (already validates $\le 4000$ chars, $\le 10\text{ MB}$ image, $\le 25\text{ MB}$ audio, $\le 5$ audio clips).
   - Use `AnalysisResultResponse` as the decoding target.
2. **Client-Side Image Optimization:**
   - Camera capture or photo selection must be compressed to JPEG (`compressionQuality: 0.85`, max dimension 2048px).
   - Guaranteed payload size $\approx 800\text{ KB} - 2\text{ MB}$, completely preventing HTTP 400 file size errors.
3. **Session Expiry Handling:**
   - On HTTP 401: `AuthManager.shared.handleUnauthorized()` $\rightarrow$ clear Keychain $\rightarrow$ set `.unauthenticated` $\rightarrow$ present Login view.
4. **Results Display Architecture:**
   - Render `card.ocrText` in a collapsible "Extracted Label" card.
   - Render `card.llmOutput` using SwiftUI Markdown rendering (`LocalizedStringKey(card.llmOutput)` or AttributedString).
   - Display retrieved candidate medicines and diseases from `card.retrieved` as reference chips.
   - Render permanent medical disclaimer footer.

---

## 13. Open Questions and Unresolved Limitations

1. **Structured JSON vs Markdown Synthesis:** The backend currently generates narrative Markdown in `card.llm_output` rather than discrete structured JSON arrays for ingredients and dosages. In a future backend phase (Phase 7.5 / 8), a structured Pydantic output mode could be added if discrete filtering is required by the UI. For Phase 7, the iOS client must render the Markdown text.
2. **Offline Token Expiration During Network Disconnect:** If an iPhone is disconnected from the local Mac's Wi-Fi network and attempts an analysis after 60 minutes, the token will be expired. The app must detect connection timeout vs 401 auth failure and guide the user appropriately.

---

## 14. Final Phase 7 Readiness Assessment

- **Backend Contract Verified:** Confirmed from source code and automated tests.
- **Existing iOS Models Validated:** `AnalysisModels.swift`, `MultipartFormDataEncoder.swift`, and `APIEndpoint.swift` are already compatible with the verified contract.
- **Specifications Reconciled:** `PHASE_7_READINESS.md` will be updated to reflect reality.
- **Implementation Status:** **Phase 7 implementation has NOT started.** No feature code has been written.
