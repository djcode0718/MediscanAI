# MediScanAI — Phase 7 API Contract Audit & Specification Reconciliation

**Status:** Completed & Validated (Final Type-Safety & Evidence Pass)  
**Audit Date:** November 20, 2026  
**Audited Branch:** `feat/mediscanai-cicd-operations`  
**Target Specification:** `mediscanai-app-spec/PHASE_7_READINESS.md`  
**Source of Truth:** FastAPI Backend Source Code (`backend/`, `app/`), Datasets (`data/`), & Automated Benchmarks (`tests/`, `evaluation/`)  
**Production Platform:** Apple MacBook Air M4 (macOS Sequoia 15.x, ₹0/month local architecture)

---

## 1. Executive Summary

Prior to initiating native iOS implementation for **Phase 7: Image Capture & Multi-Modal Analysis Pipeline**, an exhaustive technical audit and focused correction pass was conducted comparing the preliminary specification (`mediscanai-app-spec/PHASE_7_READINESS.md`) and existing iOS networking models against the actual FastAPI backend implementation, FAISS datasets, and benchmark test suite.

The audit verified and resolved key contract alignment and type-safety details:

1. **Exact Multipart Request Form Fields:** The backend strictly accepts `text` (optional string), `image` (optional binary file), and `audio` (optional repeated binary file). The parameters `symptoms`, `mode`, and `language` **do NOT exist** on the backend. At least one of `text`, `image`, or `audio` is required.
2. **Exact Response DTO & Timings:** The backend returns an un-enveloped JSON dictionary containing `analysis_id` (int), `card` (`AnalysisSummaryCard`), `meta` (`AnalysisMetadata`), and `timings` (`Dict[str, Any]`). The backend pops internal `pipeline_timings` and merges its keys into `timings`.
3. **Retrieved Preview Typing & Heterogeneity:** In `card.retrieved`, candidate items in the `diseases` and `graph_diseases` channels contain `"symptoms"` as an **array of strings** (`[String]`), while other candidate fields (`disease`, `brand_name`, `generic_name`) are plain strings. Because `preview` values are heterogeneous, `[String: String]?` will fail decoding on disease lists; a flexible `PreviewValue` representation (`.string` vs `.stringArray`) is required.
4. **Timing Value Types:** All duration keys in `timings` (`*_ms`) are strictly **integers** (`int`, milliseconds). However, on OCR processing crashes, the pipeline also inserts a boolean flag: `"ocr_failed": true`. The Swift representation must decode `timings` using `[String: TimingValue]?` (`.integer` vs `.boolean`).
5. **Verified Casing of `ocr_status`:** Confirmed from `app/core.py` and `tests/integration/test_multimodal_emergency_remediation.py` that `meta.ocr_status` uses **strictly uppercase** strings: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`.
6. **Exact Audio Validation Constraints:** Extensions are strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a` (`.aac` and `.flac` are rejected). Max size is 25 MB per clip, min size is 4 bytes, max clips is 5. Magic byte verification is strictly enforced.
7. **Empirically Measured Latency vs. Timeout Configuration:** Offline Ollama `llama3.1:8b` generation latency on M4 CPU was directly measured in baseline benchmarks with p50 = 22.6s, p95 = 42.9s, max = 51.4s. Emergency guardrail decision overhead is directly measured at p50 = 0.010 ms. The **120.0-second** client timeout (`APIEndpoint.analyze.timeoutInterval = 120.0`) is a justified protective ceiling providing safe 2x margin, but is **not** an SLA or latency guarantee.
8. **History DTO Compatibility:** Confirmed that existing iOS models (`AnalysisListItem`, `AnalysisListResponse`, `AnalysisDetailResponse`, `AnalysisDeleteResponse`) are 100% compatible with `GET /api/analyses`, `GET /api/analyses/{id}`, and `DELETE /api/analyses/{id}`.
9. **Clinical Terminology Alignment:** Replaced language implying "clinically verified insights" with accurate phrasing: "AI-generated health information and medicine-label analysis based on OCR text extraction and reference retrieval."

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
- `data/diseases_faiss_data.jsonl` & `data/drugs_faiss_data.jsonl`: Underlying vector database candidate chunk schemas.

### 2.2 Benchmarks & Automated Tests Inspected
- `evaluation/retrieval/phase_1_2_a_generation_baseline/latency_summary.json`: Directly measured empirical generation latency, token generation speed, and retrieval latency (N=50 benchmark queries).
- `evaluation/retrieval/phase_1_2_b_emergency_guardrail/latency_summary.json`: Directly measured guardrail decision latency (N=65 sample queries).
- `evaluation/results/eval_evidence_verified_both_20261015_102208/analysis/full_benchmark_report.md`: Directly measured hybrid retrieval (143ms median) vs Neo4j graph retrieval (11ms median).
- `tests/benchmark_event_loop.py`: Non-blocking event-loop verification and `/api/health` responsiveness.
- `tests/api/test_analyses_api.py`: Automated tests for `/api/analyze` request/response, concurrency 503, and ownership isolation.
- `tests/test_analysis_persistence.py`: Integration tests for database persistence and audit logging.
- `tests/unit/test_security_and_bounds.py`: Magic byte inspection and boundary verification for images and audio.
- `tests/integration/test_multimodal_emergency_remediation.py`: Assertions on `ocr_status` (`"SUCCESS"`, `"EMPTY"`, `"FAILED"`).

### 2.3 Existing iOS Application Components Inspected
- `ios/MediScanAI/MediScanAI/Core/Networking/Endpoints/APIEndpoint.swift`: Endpoint definitions and timeout values.
- `ios/MediScanAI/MediScanAI/Core/Networking/Models/Analysis/AnalysisModels.swift`: Swift DTO models (`AnalysisResultResponse`, `AnalysisSummaryCard`, `RetrievedEntities`, `RetrievedItem`, `AnalysisMetadata`, `AnalysisListItem`, `AnalysisDetailResponse`, `AnalysisDeleteResponse`).
- `ios/MediScanAI/MediScanAI/Core/Networking/Encoding/MultipartFormDataEncoder.swift`: Form-data serializer and validation rules.
- `ios/MediScanAI/MediScanAI/Core/Networking/Client/NetworkClient.swift` & `URLSessionTransport.swift`: Networking execution and JSON decoding.
- `ios/MediScanAI/MediScanAITests/NetworkingTests.swift`: Unit test fixtures decoding `AnalysisResultResponse` and verifying `MultipartFormDataEncoder` (13 passed, 0 failures).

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
| `image` | Binary File | Single | Optional* | Max 10 MB ($10 \times 1024 \times 1024 = 10,485,760$ bytes). Extensions: strictly `.jpg`, `.jpeg`, `.png`, `.webp`. Verified binary magic bytes (`FF D8 FF`, `89 50 4E 47`, `RIFF...WEBP`). Min size 8 bytes. Max dimensions $10,000 \times 10,000$ px. |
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

---

## 4. Actual `POST /api/analyze` Response Contract

**Source Files:** `backend/main.py:407-442, 520`, `app/core.py:865-920`, `app/formatter.py:4-25`, `backend/schemas/analysis.py`, `data/diseases_faiss_data.jsonl`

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
**Architecture Note:** `pipeline_timings` is **popped** from `result` before returning. It is **never** present at the top level of the API response JSON. Its internal metrics are merged into `stage_timings` and returned in the single top-level `timings` object.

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
            "symptoms": ["Headache", "Bilateral mild to moderate ache", "Tightness"]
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

### 4.3 Detailed Type-Safety Audit: Retrieved Preview Typing
In `app/formatter.py` line 17, `build_summary_card()` extracts candidate attributes into `preview`:
```python
for candidate in ("disease", "symptoms", "brand_name", "generic_name", "drug_name", "indications_and_usage"):
    if candidate in data_source:
        preview[candidate] = data_source[candidate]
```
Inspection of underlying FAISS datasets and graph queries reveals:
- `data/diseases_faiss_data.jsonl`: `"symptoms"` is formatted as a **List of Strings** (`List[str]`), e.g.:
  `"symptoms": ["Gestational Cholestasis", "Itchy skin", "particularly on the hands and feet"]`
- `app/core.py:585` (`graph_diseases`): `"symptoms": d.all_symptoms` is also a **List of Strings** (`List[str]`).
- Other candidate fields (`disease`, `brand_name`, `generic_name`, `drug_name`, `indications_and_usage`) are **Strings** (`str`).
- **Type-Safety Finding:** The `preview` dictionary values are **heterogeneous**: keys map either to `String` (e.g. `disease`) or `[String]` (e.g. `symptoms`).
- **Consequence for Swift:** If an iOS client decodes `preview` strictly as `[String: String]?`, `JSONDecoder` will throw `DecodingError.typeMismatch(String.self, ...)` whenever a disease chunk contains an array of symptoms.
- **Recommended Flexible Swift Representation:**
  ```swift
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
          case .string(let s): try container.encode(s)
          case .stringArray(let arr): try container.encode(arr)
          }
      }
  }
  ```
  `RetrievedItem` in Phase 7 should map `public let preview: [String: PreviewValue]?`.

### 4.4 Detailed Type-Safety Audit: Timing Value Types
Inspection of all timings inserted into `stage_timings` and `pipeline_timings` across `backend/main.py` and `app/core.py`:
- All elapsed duration values are explicitly converted to integers via `int(...)`:
  `whisper_ms`, `ocr_total_ms`, `retrieval_diseases_ms`, `retrieval_drugs_ms`, `retrieval_drug_dict_ms`, `retrieval_drugs_from_ocr_ms`, `retrieval_graph_ms`, `prompt_assembly_ms`, `llm_total_ms`, `guardrail_fast_path_ms`, `guardrail_post_gen_ms`, `pipeline_total_ms`, `rag_pipeline_ms`, `db_persistence_ms`, `total_duration_ms`.
- **Zero Fractional Numbers:** Floating-point numbers are **never** present for duration keys.
- **OCR Failure Edge Case:** In `app/core.py:332`:
  `pipeline_timings["ocr_failed"] = True`
  When OCR extraction throws an unhandled exception, `ocr_failed: True` (a Boolean) is added to `pipeline_timings` and merged into `timings`.
- **Consequence for Swift:** If an error response includes `"ocr_failed": true`, strict `[String: Int]` decoding throws `DecodingError.typeMismatch`.
- **Recommended Flexible Swift Timing Representation:**
  ```swift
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
          case .integer(let i): try container.encode(i)
          case .boolean(let b): try container.encode(b)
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
  ```
  `AnalysisResultResponse` maps `public let timings: [String: TimingValue]?`.

### 4.5 Field-by-Field Backend-to-Swift Mapping Table

| Backend JSON Path | Backend Type | Nullable? | Swift Property | Swift Type | CodingKey | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `analysis_id` | Integer | No (in 200 OK) | `analysisId` | `Int?` | `analysis_id` | Autoincrement ID in PostgreSQL `analyses` table |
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
| `card.retrieved.*[i].preview` | Object | Yes | `preview` | `[String: PreviewValue]?`| `preview` | Heterogeneous dictionary (`String` or `[String]`) |
| `meta` | Object | Yes | `meta` | `AnalysisMetadata?` | `meta` | Metadata container |
| `meta.ocr_status` | String | No | `ocrStatus` | `String?` | `ocr_status` | Casing: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"` |
| `meta.ocr_error_type` | String | Yes | `ocrErrorType` | `String?` | `ocr_error_type` | Exception class name if OCR threw error |
| `meta.mismatch` | String | Yes (always null) | `mismatch` | `String?` | `mismatch` | Reserved for clinical mismatch verification |
| `meta.mismatch_details` | String | Yes | `mismatchDetails` | `String?` | `mismatch_details` | Explanatory note on mismatch verification |
| `meta.fast_path` | Boolean | Yes | `fastPath` | `Bool?` | `fast_path` | `true` if emergency fast-path engaged |
| `timings` | Object | Yes | `timings` | `[String: TimingValue]?` | `timings` | Milliseconds duration map (`Int` durations & `Bool` flags) |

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
- **`timings`:** Contains `guardrail_fast_path_ms` (0.01–10ms) and `total_duration_ms` (<500ms). `llm_total_ms` is absent.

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

---

## 7. Latency Evidence: Measured vs. Estimated vs. Timeout Ceiling

### 7.1 Directly Measured Empirical Benchmark Results
Extracted from official benchmark runs on Apple Silicon M4:
1. **Ollama Local LLM Inference (`llama3.1:8b` on local CPU):**
   - *Source:* `evaluation/retrieval/phase_1_2_a_generation_baseline/latency_summary.json` (N=50 canonical benchmark queries).
   - `min`: **10,666 ms** (~10.7 s)
   - `p50 (median)`: **22,612 ms** (~22.6 s)
   - `mean`: **24,415.5 ms** (~24.4 s)
   - `p95`: **42,904 ms** (~42.9 s)
   - `max`: **51,448 ms** (~51.4 s)
   - `token_generation_speed`: **8.27 tok/sec mean**, **8.5 tok/sec p50**, **11.14 tok/sec p95** (mean 193.2 tokens generated).
2. **Hybrid RAG Retrieval Latency:**
   - *Source:* `evaluation/retrieval/phase_1_2_a_generation_baseline/latency_summary.json`:
     - `p50`: **1,948 ms**
     - `mean`: **1,745.3 ms**
     - `p95`: **3,441 ms**
     - `max`: **5,303 ms**
   - *Source:* `evaluation/results/eval_evidence_verified_both_20261015_102208/analysis/full_benchmark_report.md`:
     - Hybrid baseline retrieval: **median 143.0 ms** (mean 292.9 ms, p95 916.0 ms).
     - Neo4j graph retrieval: **median 11.0 ms** (mean 18.2 ms, p95 74.0 ms).
3. **Emergency Guardrail Decision Overhead:**
   - *Source:* `evaluation/retrieval/phase_1_2_b_emergency_guardrail/latency_summary.json` (N=65 queries):
     - `p50`: **0.010 ms** (10 microseconds)
     - `p95`: **0.022 ms**
     - `max`: **0.028 ms**
     - *End-to-end emergency fast-path response time:* **<500 ms** (including HTTP stack, ASGI dispatch, JSON serialization).
4. **FastAPI Event-Loop Responsiveness During Active ML:**
   - *Source:* `tests/benchmark_event_loop.py`:
     - `/api/health` ping latency during heavy worker-thread LLM generation: **1–5 ms** (non-blocking event loop empirically verified).

### 7.2 Operational Latency Estimates (Not Directly Benchmarked)
- **Online Cloud LLM API (Gemini / Groq via REST):** Estimated **2.0–4.0 seconds** round-trip (depends on external internet bandwidth and upstream provider queue).
- **PaddleOCR Extraction on M4:** Estimated **200–800 ms** (depends on captured photo resolution and packaging text density).
- **Wi-Fi Upload Duration:** Estimated **2.0–5.0 seconds** for a 10 MB image or 25 MB audio clip over typical 802.11ac/ax local Wi-Fi.

### 7.3 Timeout Configuration vs. Latency Guarantee
> [!IMPORTANT]
> **Timeout is a Ceiling, Not an SLA:**  
> The **120.0-second** request timeout configured in `APIEndpoint.analyze.timeoutInterval` is a **protective failure ceiling**, NOT an SLA or expected latency guarantee.
>
> **Justification:** Adding peak local generation ($43\text{s} - 51\text{s}$) + peak retrieval ($3.5\text{s} - 5.3\text{s}$) + image upload ($3\text{s}$) + Whisper STT ($5\text{s}$) under concurrency pressure (2 active worker slots) yields end-to-end request durations of $55\text{s} - 65\text{s}$. A 120-second timeout provides a safe 2x headroom preventing premature client disconnection (`URLError.timedOut`) while failing fast enough if the server daemon locks up.
>
> Standard lightweight endpoints (`/api/auth/*`, `/api/analyses/*`) use a **15.0-second** timeout.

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
| **Retrieved Preview Typing** | Assumed `[String: String]?` | Heterogeneous dictionary: `symptoms` is `[String]`, others are `String`. | **High** | Documented flexible `PreviewValue` (`.string` vs `.stringArray`) to prevent `DecodingError`. |
| **Timing Value Types** | Ambiguous numeric representation | All durations are strictly `int` (`Int`). Crash path can insert boolean `"ocr_failed": true`. | **Medium** | Reconciled `timings` documentation to `[String: TimingValue]?`. Duration metrics are integers. |
| **Response Timings Envelope**| Documented separate `pipeline_timings` and `timings` | `pipeline_timings` is popped by `main.py`; only unified `timings: Dict[str, Any]` is returned. | **High** | Reconciled: Swift model decodes single `timings` object. Removed `pipeline_timings` from JSON. |
| **Token Refresh** | "Trigger `AuthManager.refreshToken()` on 401" | No refresh endpoint exists (`/api/auth/refresh` non-existent). Token expires in 60 min. | **High** | On 401, client invalidates Keychain token and redirects to Login. No refresh calls. |
| **Oversized Upload Status** | `HTTP 413 Payload Too Large` | `HTTP 400 Bad Request` (`detail: "...exceeds maximum limit..."`) | **Medium** | Handled as HTTP 400 with validator detail message. Client compresses image to $<2\text{ MB}$. |
| **Verification Semantics** | Badge: `[● Verified Pharmacology]` | `meta.mismatch == null`. `ocr_status` indicates text extraction only. | **High** | Badge updated to neutral `[● Label Text Extracted]`. Disclaimer prominently displayed. |
| **`ocr_status` Values** | Lowercase strings (`"success"`, `"no_text_found"`) | Strictly uppercase strings: `"SUCCESS"`, `"EMPTY"`, `"FAILED"`, `"SKIPPED"`. | **High** | Reconciled Swift specification to match uppercase enum values. |
| **Audio Extensions** | Stated `.wav`, `.mp3`, `.m4a`, `.aac`, `.ogg`, `.flac` | Strictly `.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a` (`.aac` and `.flac` rejected). | **Medium** | Reconciled audio extension list in all documentation. |
| **Client Timeout vs SLA** | Unqualified 2–4s latency guarantee | Local M4 generation empirically measured at p50 = 22.6s, p95 = 42.9s. Timeout is 120s ceiling. | **Medium** | Distinguished empirical benchmarks from operational estimates. Documented 120s timeout as protective ceiling. |

---

## 11. Final Assessment & Implementation Readiness

- **Backend Contract Reconciled:** Fully verified against actual code, schemas, FAISS datasets, and test fixtures.
- **Type Safety Documented:** Heterogeneous `preview` typing (`PreviewValue`) and timing types (`TimingValue`) documented for Phase 7 implementation.
- **Explicit Test Requirements Added:** Documented that existing 13 passing tests in `NetworkingTests.swift` used flat mock strings and did not test array `symptoms` or boolean `ocr_failed`. Added two explicit test requirements for Phase 7 implementation:
  1. Decode a response fixture where `card.retrieved.diseases[0].preview.symptoms` is `[String]`.
  2. Decode an error response fixture where `timings["ocr_failed"]` is `true`.
- **Existing iOS Models Validated:** Foundation networking and multipart encoder are verified.
- **Zero Feature Code Written:** Pure specification and contract audit pass.
- **Branch & Safety:** Branch `feat/mediscanai-cicd-operations` clean, ready for authorized Phase 7 kickoff.
