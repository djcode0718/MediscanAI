# MediScanAI — Phase 7 API Contract Audit & Specification Reconciliation

**Status:** Completed & Validated (Final Correction Pass)  
**Audit Date:** November 20, 2026  
**Audited Branch:** `feat/mediscanai-cicd-operations`  
**Target Specification:** `mediscanai-app-spec/PHASE_7_READINESS.md`  
**Source of Truth:** FastAPI Backend Source Code (`backend/`, `app/`) & Automated Tests (`tests/`)  
**Production Platform:** Apple MacBook Air M4 (macOS Sequoia 15.x, ₹0/month local architecture)

---

## 1. Executive Summary

Prior to initiating native iOS implementation for **Phase 7: Image Capture & Multi-Modal Analysis Pipeline**, an exhaustive technical audit and focused correction pass was conducted comparing the preliminary specification (`mediscanai-app-spec/PHASE_7_READINESS.md`) and existing iOS networking models against the actual FastAPI backend implementation and test suite.

The audit verified and resolved several critical contract alignment points:

1. **Exact Multipart Request Form Fields:** The backend strictly accepts `text` (optional string), `image` (optional binary file), and `audio` (optional repeated binary file). The parameters `symptoms`, `mode`, and `language` **do NOT exist** on the backend. At least one of `text`, `image`, or `audio` is required.
2. **Exact Response DTO & Timings:** The backend returns an un-enveloped JSON dictionary containing `analysis_id` (int), `card` (`AnalysisSummaryCard`), `meta` (`AnalysisMetadata`), and `timings` (`Dict[str, int]`). The backend pops internal `pipeline_timings` and merges its keys into `timings`. The Swift response model must decode `card`, `meta`, `analysis_id`, and `timings`.
3. **Exact Multi-Channel Retrieved Entities:** The field `card.retrieved` is a dictionary of channel keys (`diseases`, `drugs`, `drug_dict`, `drugs_from_ocr`, `graph_diseases`, `graph_drugs`), each containing an array of `RetrievedItem` (`key`, `score`, `preview`). It is **not** an array of chunks.
4. **Verified Casing of `ocr_status`:** Confirmed from `app/core.py` and `tests/integration/test_multimodal_emergency_remediation.py` that `meta.ocr_status` uses **strictly uppercase** strings: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`.
5. **Exact Audio Validation Constraints:** Extensions are strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a` (`.aac` and `.flac` are rejected). Max size is 25 MB per clip, min size is 4 bytes, max clips is 5. Magic byte verification is strictly enforced.
6. **Unified Client Timeout Recommendation:** A client timeout of **120.0 seconds** is required for `/api/analyze` (`APIEndpoint.analyze.timeoutInterval = 120.0`), distinguishing nominal latency (12–30s on M4 CPU) from timeout ceilings that account for concurrency, Whisper transcription, and upload durations. Standard CRUD endpoints require **15.0 seconds**.
7. **History DTO Compatibility:** Confirmed that existing iOS models (`AnalysisListItem`, `AnalysisListResponse`, `AnalysisDetailResponse`, `AnalysisDeleteResponse`) are 100% compatible with `GET /api/analyses`, `GET /api/analyses/{id}`, and `DELETE /api/analyses/{id}`.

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

### 2.2 Backend Tests & Fixtures Inspected
- `tests/api/test_analyses_api.py`: Automated tests for `/api/analyze` request/response, concurrency 503, and ownership isolation.
- `tests/test_analysis_persistence.py`: Integration tests for database persistence and audit logging.
- `tests/unit/test_security_and_bounds.py`: Magic byte inspection and boundary verification for images and audio.
- `tests/integration/test_multimodal_emergency_remediation.py`: Assertions on `ocr_status` (`"SUCCESS"`, `"EMPTY"`, `"FAILED"`).
- `tests/unit/test_concurrency_limiter.py`: Slot manager concurrency validation.
- `tests/unit/test_rate_limiter.py`: Sliding-window rate limit tests.

### 2.3 Existing iOS Application Components Inspected
- `ios/MediScanAI/MediScanAI/Core/Networking/Endpoints/APIEndpoint.swift`: Endpoint definitions and timeout values.
- `ios/MediScanAI/MediScanAI/Core/Networking/Models/Analysis/AnalysisModels.swift`: Swift DTO models (`AnalysisResultResponse`, `AnalysisSummaryCard`, `RetrievedEntities`, `RetrievedItem`, `AnalysisMetadata`, `AnalysisListItem`, `AnalysisDetailResponse`, `AnalysisDeleteResponse`).
- `ios/MediScanAI/MediScanAI/Core/Networking/Encoding/MultipartFormDataEncoder.swift`: Form-data serializer and validation rules.
- `ios/MediScanAI/MediScanAI/Core/Networking/Client/NetworkClient.swift` & `URLSessionTransport.swift`: Networking execution and JSON decoding.
- `ios/MediScanAI/MediScanAITests/NetworkingTests.swift`: Unit test fixtures decoding `AnalysisResultResponse` and verifying `MultipartFormDataEncoder`.

---

## 3. Actual `POST /api/analyze` Request Contract

**Source Files:** `backend/main.py:250-258`, `backend/core/upload_validator.py:29-151`, `backend/core/config.py:43-48`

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
| `image` | Binary File | Single | Optional* | Max 10 MB ($10 \times 1024 \times 1024 = 10,485,760$ bytes). Extensions: strictly `.jpg`, `.jpeg`, `.png`, `.webp`. Verified binary magic bytes (`FF D8 FF` for JPEG, `89 50 4E 47` for PNG, `RIFF...WEBP` for WebP). Min size 8 bytes. Max dimensions $10,000 \times 10,000$ px. |
| `audio` | Binary File | Repeated (List) | Optional* | Max 25 MB ($25 \times 1024 \times 1024 = 26,214,400$ bytes) per file. Max 5 clips. Extensions: strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a`. Verified binary magic bytes. Min size 4 bytes. |

> [!IMPORTANT]
> **Cardinality Rule:** At least one of `text`, `image`, or `audio` **must be present**. If all three are omitted or empty, the backend raises `HTTP 400 Bad Request` with detail: `"At least symptom text, recorded audio, or a medicine image must be provided."` (`backend/main.py:371-375`).

### 3.3 Audio Validation Constraints (Detailed)
Inspected from `backend/core/upload_validator.py:95-151`, `backend/core/config.py:48`, and `tests/unit/test_security_and_bounds.py:58-76`:
- **Allowed Extensions (`ALLOWED_AUDIO_EXTENSIONS`):** Strictly `[".wav", ".mp3", ".webm", ".ogg", ".m4a"]`. (Notice: `.aac` and `.flac` are **not** supported).
- **Accepted MIME Types:** `audio/wav`, `audio/x-wav`, `audio/mpeg`, `audio/mp3`, `audio/webm`, `audio/ogg`, `audio/m4a`, `audio/mp4`, `audio/x-m4a`.
- **Magic Byte Verification:**
  - WAV: `header[:4] == b"RIFF" and header[8:12] == b"WAVE"`
  - MP3: `header.startswith(b"ID3")` or MPEG frame sync header (`b"\xff\xfb"`, `b"\xff\xf3"`, `b"\xff\xf2"`, `b"\xff\xfa"`)
  - WebM: `header.startswith(b"\x1a\x45\xdf\xa3")`
  - OGG: `header.startswith(b"OggS")`
  - M4A: `len(header) >= 8 and header[4:8] == b"ftyp"`
- **Minimum File Size:** 4 bytes. Rejects files $< 4$ bytes with `HTTP 400 Bad Request` (`"Audio file is empty or corrupted."`).
- **Maximum File Size:** 25 MB per clip (`MAX_AUDIO_SIZE_BYTES = 26,214,400`). Rejects with `HTTP 400 Bad Request` (`"Audio file size (...) exceeds maximum limit of 25MB."`).
- **Maximum Number of Clips:** 5 clips (`MAX_AUDIO_CLIPS_COUNT = 5`).
- **Error Status:** `HTTP 400 Bad Request` for all validation failures.

### 3.4 Explicitly Unsupported Request Parameters
The following parameters **are NOT accepted** by the backend endpoint:
- `symptoms`: The correct field name is `text`.
- `mode`: The LLM inference provider and prompt mode are determined strictly by the server's `.env` configuration (`LLM_MODE`), not by client input.
- `language`: Not accepted. Server prompt language is configured on the host.
- `user_id`: Not accepted. Identity is derived securely from the authenticated JWT token `sub` claim.

---

## 4. Actual `POST /api/analyze` Response Contract

**Source Files:** `backend/main.py:407-442, 520`, `app/core.py:865-920`, `app/formatter.py:4-25`, `backend/schemas/analysis.py`

### 4.1 Response Construction & Timing Pop Behavior
In `backend/main.py` lines 407–441:
```python
result = await asyncio.to_thread(pipeline.run, user_text=combined_symptoms, image_path=temp_image_path, llm_mode=llm_mode)
stage_timings["rag_pipeline_ms"] = int((time.perf_counter() - t_rag_start) * 1000)

# Merge fine-grained pipeline timings from core.py
pipeline_inner = result.pop("pipeline_timings", {})
stage_timings.update(pipeline_inner)
...
result["analysis_id"] = analysis.id
result["timings"] = stage_timings
return result
```
**Critical Architecture Fact:** `pipeline_timings` is **popped** from `result` before returning! It is **never** present at the top level of the API response JSON. Its internal metrics are merged into `stage_timings` and returned in the single top-level `timings` object.

### 4.2 Verified Response JSON Fixture (Standard Multimodal Execution)
From `ios/MediScanAI/MediScanAITests/NetworkingTests.swift:312-349` and `tests/api/test_analyses_api.py:14-25`:

```json
{
  "analysis_id": 42,
  "timings": {
    "whisper_ms": 140,
    "ocr_total_ms": 320,
    "retrieval_diseases_ms": 45,
    "retrieval_drugs_ms": 50,
    "retrieval_drug_dict_ms": 65,
    "retrieval_drugs_from_ocr_ms": 40,
    "prompt_assembly_ms": 15,
    "llm_total_ms": 11200,
    "rag_pipeline_ms": 11800,
    "total_duration_ms": 12150,
    "db_persistence_ms": 12
  },
  "meta": {
    "mismatch": null,
    "mismatch_details": "Mismatch check not performed in this pipeline version.",
    "ocr_status": "SUCCESS",
    "ocr_error_type": null,
    "fast_path": false,
    "guardrail": null
  },
  "card": {
    "user_text": "Severe headache and low fever",
    "ocr_text": "PARACETAMOL 500MG TABLETS",
    "llm_output": "### Clinical Assessment\nParacetamol is indicated for tension headaches and fever reduction.\n\n### Dosage\n500mg - 1000mg every 4-6 hours as needed. Do not exceed 4000mg in 24 hours.\n\n### ⚠️ Important Warning\nConsult a physician if symptoms persist.",
    "retrieved": {
      "diseases": [
        {
          "key": "chunk_102",
          "score": 0.892,
          "preview": {
            "disease": "Tension Headache",
            "symptoms": "Bilateral mild to moderate ache"
          }
        }
      ],
      "drugs": [
        {
          "key": "drug_512",
          "score": 0.945,
          "preview": {
            "brand_name": "Tylenol",
            "generic_name": "Acetaminophen",
            "indications_and_usage": "Temporary relief of mild headaches and fever"
          }
        }
      ],
      "drug_dict": [],
      "drugs_from_ocr": [],
      "graph_diseases": [],
      "graph_drugs": []
    }
  }
}
```

### 4.3 Field-by-Field Backend-to-Swift DTO Mapping

| Backend JSON Path | Backend Type | Nullable? | Swift Property | Swift Type | CodingKey | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `analysis_id` | Integer | No (in 200 OK) | `analysisId` | `Int?` | `analysis_id` | Autoincrement primary key in PostgreSQL `analyses` table |
| `card` | Object | No | `card` | `AnalysisSummaryCard` | `card` | Summary card container |
| `card.user_text` | String | Yes | `userText` | `String?` | `user_text` | User symptom text |
| `card.ocr_text` | String | Yes | `ocrText` | `String?` | `ocr_text` | Joined OCR text (empty string if no image) |
| `card.llm_output` | String | Yes | `llmOutput` | `String?` | `llm_output` | Complete Markdown clinical assessment |
| `card.retrieved` | Object | Yes | `retrieved` | `RetrievedEntities?` | `retrieved` | Multi-channel retrieval candidates container |
| `card.retrieved.diseases` | Array | Yes | `diseases` | `[RetrievedItem]?` | `diseases` | Ranked disease candidates from symptom query |
| `card.retrieved.drugs` | Array | Yes | `drugs` | `[RetrievedItem]?` | `drugs` | Ranked drug candidates from symptom query |
| `card.retrieved.drug_dict` | Array | Yes | `drugDict` | `[RetrievedItem]?` | `drug_dict` | Drug candidates from OCR against NDC dictionary |
| `card.retrieved.drugs_from_ocr`| Array | Yes | `drugsFromOcr` | `[RetrievedItem]?` | `drugs_from_ocr`| Drug candidates from OCR against FDA label index |
| `card.retrieved.graph_diseases`| Array | Yes | `graphDiseases` | `[RetrievedItem]?` | `graph_diseases`| Neo4j disease neighborhood candidates (if enabled) |
| `card.retrieved.graph_drugs` | Array | Yes | `graphDrugs` | `[RetrievedItem]?` | `graph_drugs` | Neo4j drug interaction candidates (if enabled) |
| `card.retrieved.*[i].key` | String | No | `key` | `String` | `key` | Chunk or entity identifier |
| `card.retrieved.*[i].score` | Float | No | `score` | `Double` | `score` | Cross-encoder similarity score |
| `card.retrieved.*[i].preview` | Object | Yes | `preview` | `[String: String]?`| `preview` | Key-value preview map (`disease`, `generic_name`, etc.) |
| `meta` | Object | Yes | `meta` | `AnalysisMetadata?` | `meta` | Metadata container |
| `meta.ocr_status` | String | No | `ocrStatus` | `String?` | `ocr_status` | Casing: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"` |
| `meta.ocr_error_type` | String | Yes | `ocrErrorType` | `String?` | `ocr_error_type` | Python exception class name if OCR threw error |
| `meta.mismatch` | String | Yes (always null) | `mismatch` | `String?` | `mismatch` | Reserved for clinical mismatch score |
| `meta.mismatch_details` | String | Yes | `mismatchDetails` | `String?` | `mismatch_details` | Explanatory note on mismatch verification |
| `meta.fast_path` | Boolean | Yes | `fastPath` | `Bool?` | `fast_path` | `true` if emergency fast-path engaged |
| `timings` | Object | Yes | `timings` | `[String: Int]?` | `timings` | Milliseconds duration map for all pipeline stages |

---

## 5. Execution Paths & Response Shape Variations

The backend executes one of three distinct paths based on input modality and clinical urgency:

### 5.1 Path 1: Standard Multimodal Analysis (Normal RAG + LLM)
- **Condition:** Standard query with text, image, and/or audio that does not trigger emergency rules.
- **`card.retrieved`:** Populated with channel candidates (`diseases`, `drugs`, `drug_dict`).
- **`meta.ocr_status`:** `"SUCCESS"` if text extracted, `"EMPTY"` if 0 chars detected, `"FAILED"` if OCR crashed, `"SKIPPED"` if no image.
- **`meta.fast_path`:** `false`.
- **`timings`:** Contains `rag_pipeline_ms`, `llm_total_ms`, `total_duration_ms`, etc.

### 5.2 Path 2: Emergency Guardrail Fast-Path (<500ms)
- **Source:** `app/core.py:352-414`
- **Condition:** Query contains acute medical emergencies (e.g., anaphylaxis, severe chest pain, unresponsiveness).
- **`card.retrieved`:** `{}` (empty object; RAG retrieval bypassed).
- **`card.llm_output`:** Pre-formatted emergency first-aid advice with urgent call directive (**112** in India, **911** in US).
- **`meta.fast_path`:** `true`.
- **`meta.mismatch_details`:** `"Immediate emergency fast-path engaged."`
- **`meta.guardrail`:** Contains emergency decision metadata (`fired_rule_id`, `category`, `severity`).
- **`timings`:** Contains `guardrail_fast_path_ms` (1–10ms) and `total_duration_ms` (<500ms). `llm_total_ms` is absent.

### 5.3 Path 3: Image-Only Unreadable / Empty Fallback
- **Source:** `app/core.py:418-473`
- **Condition:** Image provided without user text, and OCR either fails or extracts zero characters.
- **`card.retrieved`:** `{}` (empty object).
- **`card.ocr_text`:** `""`.
- **`card.llm_output`:** Formatted guidance on lighting and camera focus (`"### 📷 Image Could Not Be Interpreted..."` or `"### 📷 No Text Detected in Image..."`).
- **`meta.ocr_status`:** `"FAILED"` or `"EMPTY"`.
- **`meta.ocr_error_type`:** Python exception class name if `ocr_status == "FAILED"`.
- **`meta.fast_path`:** `false`.

---

## 6. Verification of `meta.ocr_status` Values

Determined from `app/core.py:375-382, 877-884` and `tests/integration/test_multimodal_emergency_remediation.py:85, 186, 204, 217`:

| Status Value | Casing | Nullable? | Trigger Condition | Companion Fields |
| :--- | :--- | :--- | :--- | :--- |
| `"SUCCESS"` | UPPERCASE | No | Image provided, PaddleOCR succeeded, and extracted text (`len(ocr_text) > 0`). | `ocr_text` contains extracted label characters. |
| `"EMPTY"` | UPPERCASE | No | Image provided, PaddleOCR ran without error, but extracted 0 characters. | `ocr_text` is `""`. |
| `"FAILED"` | UPPERCASE | No | Image provided, PaddleOCR or OpenCV threw an unhandled exception. | `meta.ocr_error_type` contains exception class name (e.g. `"RuntimeError"`). |
| `"SKIPPED"` | UPPERCASE | No | No image provided (request was text and/or audio only). | `ocr_text` is `""`. `ocr_error_type` is absent/null. |

> [!WARNING]
> Lowercase variants (such as `"success"`, `"no_text_found"`, `"ocr_error"`) **do not exist** in the backend. The Swift client must match these exact uppercase strings.

---

## 7. Client Timeout Recommendation & Latency Profile

### 7.1 Measured Latency vs. Timeout Ceiling
- **Emergency Guardrail Fast-Path:** 150–400 ms.
- **PaddleOCR Extraction:** 200–800 ms on Apple Silicon M4.
- **Hybrid Retrieval (4 indices + Cross-Encoder):** 400–1,200 ms.
- **Whisper Speech-to-Text:** 2–8 seconds (depending on audio clip count).
- **Local LLM Inference (Llama 3 / Mistral on M4 CPU):** 10–25 seconds nominal. Under concurrency saturation (2 slots active) or memory pressure, generation can take 30–45 seconds.
- **Online LLM Inference (Cloud API):** 2–4 seconds.

### 7.2 Justified Client Timeout Recommendation
- **For `/api/analyze`:** **120.0 seconds** (`APIEndpoint.analyze.timeoutInterval = 120.0`).
  - **Justification:** Accounts for Wi-Fi upload of 10 MB image (2–5s), multiple audio clip transcriptions (5–10s), peak local inference under concurrency (30–45s), and safe 2x network headroom. Prevents premature `URLError.timedOut` on client devices while still failing fast if the host locks up.
- **For standard lightweight endpoints (`/api/auth/*`, `/api/analyses/*`):** **15.0 seconds** (`APIEndpoint.timeoutInterval = 15.0`).

---

## 8. Authentication & Session Management

**Source Files:** `backend/api/auth.py`, `backend/core/security.py`, `backend/api/deps.py`

- **Token Lifetime:** Single signed JWT access token (`HS256`), valid for **60 minutes** (`ACCESS_TOKEN_EXPIRE_MINUTES = 60`).
- **No Refresh Tokens:** The backend has **no refresh token endpoint** (`/api/auth/refresh` does not exist).
- **Client Handling on HTTP 401:** Client must clear Keychain storage (`KeychainHelper.delete(key: "auth_token")`), transition to unauthenticated state, and present the login screen. Never attempt background refresh loops.

---

## 9. History DTO Compatibility Verification

**Source Files:** `backend/api/analyses.py`, `backend/schemas/analysis.py`, `tests/api/test_analyses_api.py`, `tests/test_analysis_persistence.py`

### 9.1 `GET /api/analyses` (Paginated List)
- **Backend Schema:** `AnalysisListResponse` (`items: List[AnalysisListItem]`, `total: int`, `limit: int`, `offset: int`).
- **Swift Model:** `AnalysisListResponse` and `AnalysisListItem` in `AnalysisModels.swift`.
- **Compatibility:** **100% Match**. Properties `id`, `modality`, `status`, `verdict`, `processingDurationMs` (`processing_duration_ms`), and `createdAt` (`created_at` ISO 8601) match exactly.

### 9.2 `GET /api/analyses/{id}` (Detail)
- **Backend Schema:** `AnalysisDetailResponse` (`id: int`, `user_id: int`, `modality: str`, `status: str`, `verdict: Optional[str]`, `summary_card: Dict[str, Any]`, `processing_duration_ms: Optional[int]`, `created_at: datetime`).
- **Swift Model:** `AnalysisDetailResponse` in `AnalysisModels.swift`.
- **Compatibility:** **100% Match**. `summary_card` maps directly to `AnalysisSummaryCard`.
- **Access Control:** Returns `HTTP 404 Not Found` if the requested record does not belong to `current_user.id`.

### 9.3 `DELETE /api/analyses/{id}` (Deletion)
- **Backend Response:** `{"status": "deleted", "id": <analysis_id>}`.
- **Swift Model:** `AnalysisDeleteResponse` (`status: String`, `id: Int`).
- **Compatibility:** **100% Match**. Returns `HTTP 404 Not Found` if record does not belong to user.

---

## 10. Reconciled Discrepancy Matrix

| Area | Preliminary Spec (`PHASE_7_READINESS.md` pre-audit) | Actual Backend Implementation | Severity | Resolution in Reconciled Specification |
| :--- | :--- | :--- | :--- | :--- |
| **Request Fields** | `image` (req), `symptoms`, `mode`, `language` | `text` (opt), `image` (opt), `audio` (opt, repeated). Min 1 required. | **Critical** | Removed `symptoms`, `mode`, `language`. Patient symptoms passed in `text`. Repeated `audio` supported. |
| **Response Schema** | `AnalysisResponseDTO` with discrete fields (`activeIngredients`, `dosageInstructions`, etc.) | `AnalysisResultResponse` (`analysis_id`, `card`, `meta`, `timings`). Markdown in `card.llm_output`. | **Critical** | Swift models decode `card`, `meta`, `analysis_id`, `timings`. UI renders Markdown in `card.llmOutput`. |
| **Retrieved Entities** | Described as `[RetrievedChunk]` array | Dictionary of channel arrays (`diseases`, `drugs`, `drug_dict`, etc.) with `RetrievedItem` | **Critical** | Reconciled Swift `RetrievedEntities` with channel arrays and `RetrievedItem`. |
| **Response Timings** | Documented separate `pipeline_timings` and `timings` | `pipeline_timings` is popped by `main.py`; only unified `timings: Dict[str, int]` is returned. | **High** | Reconciled: Swift model decodes single `timings: [String: Int]?`. Removed `pipeline_timings` from JSON. |
| **Token Refresh** | "Trigger `AuthManager.refreshToken()` on 401" | No refresh endpoint exists (`/api/auth/refresh` non-existent). Token expires in 60 min. | **High** | On 401, client invalidates Keychain token and redirects to Login. No refresh calls. |
| **Oversized Upload Status** | `HTTP 413 Payload Too Large` | `HTTP 400 Bad Request` (`detail: "...exceeds maximum limit..."`) | **Medium** | Handled as HTTP 400 with validator detail message. Client compresses image to $<2\text{ MB}$. |
| **Verification Semantics** | Badge: `[● Verified Pharmacology]` | `meta.mismatch == null`. `ocr_status` indicates text extraction only. | **High** | Badge updated to neutral `[● Label Text Extracted]`. Disclaimer prominently displayed. |
| **`ocr_status` Values** | Lowercase strings (`"success"`, `"no_text_found"`) | Strictly uppercase strings: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`. | **High** | Reconciled Swift specification to match uppercase enum values. |
| **Audio Extensions** | Stated `.wav`, `.mp3`, `.m4a`, `.aac`, `.ogg`, `.flac` | Strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a` (`.aac` and `.flac` rejected). | **Medium** | Reconciled audio extension list in all documentation. |
| **Client Timeout** | Conflicting 60s vs 120s recommendations | Measured latency 12–30s on M4 CPU; timeout ceiling is 120s in `APIEndpoint.swift`. | **Medium** | Unified recommendation: 120s for `/api/analyze`, 15s for lightweight requests. |

---

## 11. Final Assessment & Implementation Readiness

- **Backend Contract Reconciled:** Fully verified against actual code, schemas, and test fixtures.
- **Existing iOS Models Validated:** `AnalysisModels.swift`, `MultipartFormDataEncoder.swift`, and `APIEndpoint.swift` are verified to be 100% compatible.
- **Zero Feature Code Written:** Pure specification and contract audit pass.
- **Branch & Safety:** Branch `feat/mediscanai-cicd-operations` clean, ready for authorized Phase 7 kickoff.
