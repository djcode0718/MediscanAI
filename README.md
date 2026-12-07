<div align="center">

# MediScanAI

### A Safety-First, Multimodal, Evidence-Grounded Health Copilot — Web & Native iOS

*Describe symptoms by text or voice, photograph a medicine strip, and get a structured, source-grounded verdict on whether the medicine fits the symptoms — powered by a shared FastAPI & Hybrid-RAG backend serving both a React 19 Web application and a native SwiftUI iOS application, with a deterministic emergency guardrail that never leaves life-or-death triage to an LLM.*

[![Python](https://img.shields.io/badge/Python-3.10-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![FastAPI](https://img.shields.io/badge/API-FastAPI-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com/)
[![React](https://img.shields.io/badge/Web-React%2019%20%2B%20Vite%208-61DAFB?logo=react&logoColor=black)](#web-frontend-react-19)
[![Tailwind](https://img.shields.io/badge/Style-Tailwind%204-06B6D4?logo=tailwindcss&logoColor=white)](#web-frontend-react-19)
[![Swift](https://img.shields.io/badge/iOS-Swift%205%20%2B%20SwiftUI%20%28iOS%2017%2B%29-F05138?logo=swift&logoColor=white)](#native-ios-application-swiftui)
[![PostgreSQL](https://img.shields.io/badge/DB-PostgreSQL%2015-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Neo4j](https://img.shields.io/badge/Graph-Neo4j%205.26%20%28optional%29-008CC1?logo=neo4j&logoColor=white)](#neo4j-knowledge-graph-optional)
[![FAISS](https://img.shields.io/badge/Dense-FAISS-00A67E)](https://github.com/facebookresearch/faiss)
[![BM25](https://img.shields.io/badge/Sparse-BM25-orange)](#hybrid-retrieval-engine)
[![Ollama](https://img.shields.io/badge/LLM-Ollama%20%28offline%29-000000)](#dual-mode-llm-layer)
[![Cloud LLM](https://img.shields.io/badge/LLM-Gemini%20%E2%86%92%20Groq%20%28optional%29-4285F4)](#dual-mode-llm-layer)
[![Tests](https://img.shields.io/badge/Tests-524%20Backend%20%7C%20154%20iOS-success)](#testing)
[![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](#docker-deployment)

</div>

> [!WARNING]
> **MediScanAI is a research and educational project, not a medical device.** It does not diagnose, prescribe, or replace a doctor or pharmacist. OCR can misread medicine packaging and retrieved evidence may be incomplete. Production deployment is gated on clinical expert sign-off (see [Known Limitations and Honest Caveats](#known-limitations-and-honest-caveats)). In an emergency, call **112** (India), **911** (US), or your local emergency number.

---

## Table of Contents

1. [What is MediScanAI?](#what-is-mediscanai)
2. [Product Overview: Web vs. Native iOS](#product-overview-web-vs-native-ios)
3. [Screenshots and Demonstrations](#screenshots-and-demonstrations)
4. [Highlights](#highlights)
5. [What's New Since the First README](#whats-new-since-the-first-readme)
6. [System Architecture](#system-architecture)
7. [Request Lifecycle](#request-lifecycle)
8. [The AI Pipeline in Depth](#the-ai-pipeline-in-depth)
   - [Input processing (OCR, speech, normalization)](#1-input-processing)
   - [Hybrid retrieval engine](#hybrid-retrieval-engine)
   - [Neo4j knowledge graph (optional)](#neo4j-knowledge-graph-optional)
   - [Dual-mode LLM layer](#dual-mode-llm-layer)
   - [Prompt contract and injection defense](#prompt-contract-and-prompt-injection-defense)
9. [Emergency Triage Guardrail](#emergency-triage-guardrail)
10. [Data Engineering and Entity Resolution](#data-engineering-and-entity-resolution)
11. [Backend Platform](#backend-platform)
12. [Web Frontend (React 19)](#web-frontend-react-19)
13. [Native iOS Application (SwiftUI)](#native-ios-application-swiftui)
    - [iOS Architecture & MVVM Module Map](#ios-architecture-and-mvvm-module-map)
    - [iOS Multimodal, Dual-Path OCR & Decoupled Voice Workflows](#ios-multimodal-dual-path-ocr-and-decoupled-voice-workflows)
    - [iOS Authentication, Keychain & Local-Network Server Connection](#ios-authentication-keychain-and-local-network-server-connection)
    - [iOS Engineering Details, Screens & Design System](#ios-engineering-details-screens-and-design-system)
14. [Evaluation Program and Results](#evaluation-program-and-results)
15. [Tech Stack](#tech-stack)
16. [Repository Layout](#repository-layout)
17. [Configuration Reference](#configuration-reference)
18. [Getting Started (Backend, Web, and Native iOS)](#getting-started-backend-web-and-native-ios)
19. [Docker Deployment](#docker-deployment)
20. [API Reference](#api-reference)
21. [Testing](#testing)
22. [Security and Privacy Model](#security-and-privacy-model)
23. [Known Limitations and Honest Caveats](#known-limitations-and-honest-caveats)
24. [Roadmap](#roadmap)
25. [Disclaimer](#disclaimer)
26. [License, Contribution, and Author](#license-contribution-and-author)

---

## What is MediScanAI?

MediScanAI answers one practical question:

> **"Is the medicine I'm holding actually right for what I'm feeling?"**

A user can combine any of three inputs in a single request across **two client applications** — the **React 19 Web app** and the **Native SwiftUI iOS app** — backed by one shared FastAPI server:

| Input | How it is processed |
|---|---|
| **Symptom text** | Spell-corrected (`SymSpell`), normalized, then searched against disease and drug corpora (with optional structured duration/severity chips on iOS) |
| **Voice notes** (WAV / MP3 / WebM / OGG / M4A) | Transcribed locally on the backend by Faster-Whisper (`base`, CPU, `int8`); on Web merged directly during `/api/analyze`, and on iOS decoupled via `POST /api/transcribe` for user review and editing before submission |
| **Photo of a medicine strip/box** | Read **on-device** by Apple Vision (`VNRecognizeTextRequest`, default on iOS) or **server-side** by PaddleOCR (Web default and selectable option on iOS), then resolved against a drug dictionary and the FDA-derived drug catalog |

The system retrieves evidence with a **4-stage hybrid retriever** (dense FAISS + sparse BM25 + Reciprocal Rank Fusion + cross-encoder reranking), optionally enriches it with a **Neo4j knowledge graph**, extracts structured medicine metadata (`app/medicine_extractor.py`, `app/structured_report.py`), and asks an LLM to write a verdict constrained to retrieved evidence. A **deterministic, regex-based emergency guardrail** runs before and after the LLM so that red-flag symptoms (chest pain, stroke signs, anaphylaxis…) are escalated instantly, in microseconds, regardless of what the model would have said.

---

## Product Overview: Web vs. Native iOS

MediScanAI provides **two tailored client implementations** over the same FastAPI API and PostgreSQL store. They share authentication, analysis persistence, and the AI pipeline, while adapting capture, OCR, voice UX, and export to each platform:

| Capability | Web Application (`frontend/`) | Native iOS Application (`ios/MediScanAI/`) |
|---|---|---|
| **Interface** | React 19 + Vite 8 + Tailwind CSS 4 SPA (light/dark theme) | Native SwiftUI (Swift 5, iOS 17.0+, iPhone & iPad, MVVM with `@Observable`) |
| **Camera input** | No integrated live camera UI (uses browser file upload / drag-and-drop) | Native live camera via `AVFoundation` (`AVFoundationCameraService`, auto/on/off flash & torch) |
| **Image selection** | Drag-and-drop or file picker (`image/*`, PNG/JPG/WebP up to 10 MB) | Native `PhotosPicker` (`PhotosUI`) + live camera capture with `ImageProcessor` (orientation fix, <=2048px, adaptive JPEG <=10 MB) |
| **OCR processing** | Backend `PaddleOCR` (CPU) | **On-device Apple Vision** (`VNRecognizeTextRequest`, `.accurate`, default) or user-selectable backend **PaddleOCR** |
| **Symptom-only analysis** | Supported (typed text and/or audio clips via `POST /api/analyze`) | Supported (Symptom Composer with quick chips, duration/severity context, review step, `SYMPTOM_ONLY` routing) |
| **Medicine image analysis** | Supported (packaging image upload via `POST /api/analyze`) | Supported (`ScanView` capture/selection, editable `OCRReviewView`, `IMAGE_ONLY` routing, structured packaging report) |
| **Combined analysis** | Supported (text + voice + image in a single multipart request) | Supported (attach medicine image + on-device OCR inside unified Symptom Composer, `COMBINED` routing) |
| **Voice input** | Browser `MediaRecorder` (WebM) & multi-clip audio file upload (up to 5 clips), sent directly to `POST /api/analyze` | Native `AVAudioRecorder` (AAC `.m4a` with Linear PCM `.wav` fallback, max 120s) -> dedicated `POST /api/transcribe` (Faster-Whisper) -> editable transcript preview (append/replace/discard) before analysis |
| **Emergency detection** | Backend deterministic guardrail (`app/guardrail.py`) | Client-side typo-tolerant emergency warning banner in `SymptomComposerViewModel` + backend deterministic guardrail |
| **Results UI** | Verdict-colored Markdown cards (suitable / caution / unsuitable), collapsible sections, staged progress indicator | Modality-aware native SwiftUI cards (`AnalysisResultView`) with expandable OCR diagnostics and stage timings |
| **History** | Backend-backed history drawer (latest 30 via `GET /api/analyses?limit=30`), inspect detail, delete record | Backend-backed Recent Activity on Home tab (latest 3 via `GET /api/analyses?limit=3&offset=0`) with detail sheet; dedicated full paginated History tab planned for Phase 10 |
| **Export / Share** | Not implemented | Modality-aware plain-text clinical report (`AnalysisReportExporter`: Part 1 user summary + Part 2 technical appendix) shared via native `UIActivityViewController` (`SharePresenter`) |
| **Auth & Server config** | JWT stored in `localStorage`; backend URL via `VITE_API_BASE_URL` | JWT stored in encrypted iOS Keychain (`Security` framework); runtime backend URL via in-app `ServerConfigSheet` + live `ServerConnectionBadge` |

---

## Screenshots and Demonstrations

### Web Application Screenshots

> **Pending:** Web application screenshots have not yet been committed to the repository.

<!-- TODO: Add verified Web UI screenshots under docs/screenshots/web/ and link with relative paths:
- Web LandingAuth (register/login)
- Web Dashboard multimodal composer (text, voice clips, medicine strip preview)
- Web verdict-colored Markdown result card & history drawer (light/dark themes)
-->

### Native iOS Application Screenshots

Verified iOS evidence assets currently tracked in the repository (`mediscanai-app-spec/evidence/`):

| Foundation Launch Screen | Monochromatic Design System Preview |
| :---: | :---: |
| <img src="mediscanai-app-spec/evidence/phase2_foundation_launch_screen.png" alt="MediScanAI iOS Launch Screen" width="280" /> | <img src="mediscanai-app-spec/evidence/phase2_design_system_preview.png" alt="MediScanAI iOS Design System Preview" width="280" /> |

> **Pending physical-device iOS workflow screenshots:** Live captures of the `AVFoundation` scanner, `OCRReviewView`, unified voice + symptom composer, structured `AnalysisResultView`, and native `UIActivityViewController` share sheet will be added after manual physical-device acceptance testing.

<!-- TODO: Capture and commit physical-device iOS workflow screenshots under mediscanai-app-spec/evidence/:
- Login & in-app ServerConfigSheet
- ScanView (AVFoundation viewfinder) & OCRReviewView
- SymptomComposerView with Faster-Whisper transcript review & emergency warning banner
- AnalysisResultView (IMAGE_ONLY / SYMPTOM_ONLY / COMBINED) & native ShareSheet
-->

---

## Highlights

| Capability | Why it matters |
|---|---|
| **Dual-client platform (Web + Native iOS)** | One FastAPI + Hybrid-RAG backend powers both a React 19 browser SPA and a zero-dependency native SwiftUI iOS 17+ app |
| **Dual-path OCR (Apple Vision + PaddleOCR)** | iOS defaults to fast, private on-device Apple Vision OCR (`VNRecognizeTextRequest`), while both Web and iOS support server-side CPU PaddleOCR |
| **Decoupled Faster-Whisper voice transcription** | Dedicated `POST /api/transcribe` lets iOS users record, transcribe, review, and edit spoken symptoms before triggering RAG/LLM compute; Web supports multi-clip `MediaRecorder` capture |
| **Hybrid RAG (FAISS + BM25 + RRF + Cross-Encoder)** | Dense search catches meaning, BM25 catches exact drug names and typos, the cross-encoder reranks jointly with modality-specific context budgets (`IMAGE_ONLY`, `SYMPTOM_ONLY`, `COMBINED`) |
| **Deterministic emergency guardrail (feature-flagged, fail-safe)** | 10/10 emergency recall, 0/13 false positives on the safety regression suite; fast-path answers in ~0.05 ms, paired with a client-side typo-tolerant warning banner on iOS |
| **Dual-mode LLM (offline Ollama or online Gemini -> Groq)** | Private by default; cloud mode is an explicit, server-side opt-in that never silently crosses back to offline |
| **Optional Neo4j graph retrieval with graceful degradation** | Adds brand <-> generic <-> ingredient and disease <-> symptom relationships; timeouts or outages never block a request |
| **Entity-resolution toolchain (FDA <-> DailyMed <-> ClinicalTrials)** | Precision-first normalization of drug names, strengths, formulations, and combinations |
| **Rigorous evaluation program (50-case benchmark, Ragas, ~20 audited phases)** | Backed by frozen config hashes, integrity reports, and independent audits |
| **Production-minded backend & CI/CD** | JWT + bcrypt, per-user rate limiting, bounded concurrency slots, magic-byte upload validation, data-minimized audit logs, Docker Compose, GitHub Actions, and `launchd` maintenance scripts |

---

## What's New Since the First README

The original README described a simple *local FastAPI + React + Ollama* app. The project has grown substantially. Everything below is **new or materially changed** and is documented in this file.

| Area | Change |
|---|---|
| **Native iOS application** | New native Swift 5 + SwiftUI client under `ios/MediScanAI/` (67 Swift files / ~11,954 LOC, iOS 17+, zero third-party packages): MVVM with `@Observable`, Keychain JWT auth, `AVFoundation` camera & M4A/WAV audio recording, `PhotosPicker`, on-device Apple Vision OCR + selectable PaddleOCR, unified multimodal composer, structured results, plain-text report exporter, native share sheet, in-app server configuration, 137 XCTest unit tests, and 17 XCUITest UI tests. |
| **Decoupled transcription API** | New `POST /api/transcribe` endpoint using process-wide Faster-Whisper singleton with dedicated rate limiting, cancellation-safe concurrency slot management, streaming temp writes, and strict STT-only boundary (no RAG, LLM, or DB write). |
| **Modality-aware pipeline & reports** | Added explicit `IMAGE_ONLY`, `SYMPTOM_ONLY`, and `COMBINED` routing, scenario-specific RAG context budgets, `app/medicine_extractor.py`, and `app/structured_report.py` with OCR engine diagnostics (`apple_vision` vs. `paddleocr`) and clear `NOT_ASSESSED` suitability handling for packaging-only scans. |
| **LLM layer** | Added **online mode** (`LLM_MODE=online`): Gemini x2 -> Groq x2 fallback chain in `app/llm_providers.py`. Mode is chosen **server-side**, never by the client. Offline Ollama remains the default. |
| **Emergency safety** | New `app/guardrail.py` + `app/guardrail_config.json`: 5 rule families, negation, history and contextual-exception handling, pre-generation **fast path**, post-generation enforcement, and a static fail-safe fallback. Paired with typo-tolerant client-side emergency detection on iOS. |
| **Knowledge graph** | New `app/graph/` package (driver + retriever) and `scripts/neo4j/` (schema, import, validation). Neo4j service added to `docker-compose.yml`. Fully optional via `NEO4J_ENABLED`. |
| **Data pipeline** | New `entity_resolution/` toolchain (v3.4) for normalizing and linking FDA, DailyMed, and ClinicalTrials data, plus a "Final RAG V2" corpus builder with disk-backed dedup. |
| **Evaluation** | New `evaluation/` tree (50-case benchmark, Ragas harness, retrieval D-series, safety 1.x, grounding F-series) plus `tests/rag_evaluation/` hardened safety evaluator and context-budget benchmarks. |
| **Backend hardening & CI/CD** | Mandatory startup pre-warming (PaddleOCR -> Faster-Whisper -> RAG), rate limiter, concurrency slot managers, upload validator with magic bytes, correlation IDs, sanitized `error_id`s, data-minimized audit events, `/api/ready` probe, Alembic migrations `0001`–`0003`, `.github/workflows/` CI/CD pipelines, and `deployment/` operational scripts. |
| **Web Frontend** | Voice recorder (multi-clip `MediaRecorder` + file upload), drag-and-drop image preview, analysis history drawer (latest 30 + delete), verdict-aware card styling (suitable / unsuitable / caution), collapsible sections, staged loading indicator, light/dark theme. |
| **Testing** | **524 backend pytest tests** + **137 iOS XCTest unit tests** + **17 iOS XCUITest UI tests** + **19 Docker maintenance safety tests** (verified at commit `edbad6940085f30fb1b5a3da128914724e0fafdd`). |

---

## System Architecture

```mermaid
flowchart TB
    subgraph WEB["Web Client — React 19 + Vite 8 + Tailwind 4 (frontend/)"]
        W1["Symptom text"]
        W2["Voice recorder<br/>(MediaRecorder, multi-clip)"]
        W3["Medicine photo upload<br/>(drag & drop / file picker)"]
        W4["History drawer (latest 30)"]
        W5["Light / dark theme"]
    end

    subgraph IOS["Native iOS Client — Swift 5 + SwiftUI · iOS 17+ (ios/MediScanAI/)"]
        I1["Unified Symptom Composer<br/>(text, chips, duration, severity,<br/>client emergency banner)"]
        I2["AVFoundation Audio Recorder<br/>(AAC .m4a / PCM .wav fallback)"]
        I3["AVFoundation Camera + PhotosPicker<br/>+ On-Device Apple Vision OCR"]
        I4["Home Recent Activity +<br/>Structured Result & Native Share"]
        I5["Keychain Auth + ServerConfigSheet<br/>+ NWPathMonitor Badge"]
    end

    subgraph API["Shared FastAPI Backend (backend/)"]
        MW["Correlation-ID middleware<br/>Global error handler (error_id)"]
        AUTH["JWT auth + bcrypt<br/>/api/auth/*"]
        STT_API["Dedicated Transcribe API<br/>POST /api/transcribe<br/>(STT only · no RAG/LLM/DB)"]
        GATE["Rate limiter -> Input bounds -><br/>Concurrency slots (POST /api/analyze)"]
        UPV["Upload validator<br/>(magic bytes, size, MIME)"]
        HIST["History API<br/>/api/analyses/*"]
        AUD["Audit logger<br/>(data-minimized)"]
    end

    subgraph AI["AI Pipeline (app/)"]
        STT["Faster-Whisper<br/>(base, CPU, int8)"]
        OCR["PaddleOCR<br/>(en, orientation-aware, CPU)"]
        NORM["SymSpell normalizer +<br/>Medicine extractor"]
        G1["Guardrail fast path"]
        RET["Hybrid retriever<br/>FAISS + BM25 + RRF + Cross-Encoder"]
        GR["Graph retriever<br/>(optional)"]
        PR["Defensive prompt builder<br/>(IMAGE_ONLY / SYMPTOM_ONLY / COMBINED)"]
        LLM["LLM router"]
        G2["Guardrail post-gen enforcement"]
        FMT["Structured report &<br/>summary-card formatter"]
    end

    subgraph LLMS["Generators"]
        OLL["Ollama (default offline)"]
        ONL["Gemini x2 -> Groq x2<br/>(optional online)"]
    end

    subgraph DATA["Storage"]
        PG[("PostgreSQL 15<br/>users, analyses, audit_logs")]
        IDX[("FAISS indexes + JSONL corpora<br/>diseases / drugs / drug_dict")]
        N4J[("Neo4j graph<br/>(optional)")]
    end

    W1 & W2 & W3 --> MW
    I1 & I3 & I5 --> MW
    I2 --> STT_API
    MW --> AUTH --> GATE --> UPV
    MW --> STT_API --> STT
    UPV --> STT & OCR
    UPV -- "iOS Apple Vision client_ocr_text" --> NORM
    STT & OCR --> NORM --> G1
    G1 -- "no emergency" --> RET
    G1 -- "CRITICAL" --> FMT
    RET <--> IDX
    RET --> GR
    GR <--> N4J
    GR --> PR --> LLM
    LLM --> OLL & ONL
    LLM --> G2 --> FMT
    FMT --> HIST
    HIST <--> PG
    GATE -.-> AUD
    STT_API -.-> AUD
    AUD -.-> PG
    W4 & I4 --> HIST
```

**Design principles**

1. **Safety before generation.** Emergencies are detected deterministically and short-circuit the LLM (reinforced on iOS by an immediate client-side red-flag banner).
2. **Grounding before fluency.** The LLM sees only retrieved evidence and is told to ignore any instructions found in user or OCR text.
3. **Single-engine OCR clarity.** On iOS, on-device Apple Vision runs locally (`ocr_engine=apple_vision`) or server-side PaddleOCR runs exclusively (`ocr_engine=paddleocr`), never mixing outputs ambiguously.
4. **Degrade, never crash.** OCR, Neo4j, guardrail config, AAC audio encoding, and LLM providers all have explicit fallback paths.
5. **Minimize data.** Raw images, audio, and user text are not persisted; temp files are deleted in `finally` blocks; audit logs strip sensitive keys.
6. **Measure everything.** Each stage reports millisecond timings; each design change was evaluated against a frozen benchmark.

---

## Request Lifecycle

What happens across **Web** and **Native iOS** on `POST /api/transcribe` (iOS voice review) and `POST /api/analyze`:

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant CL as Client (React Web or SwiftUI iOS)
    participant API as FastAPI
    participant RL as Rate limiter + Slots
    participant W as Whisper
    participant P as Pipeline (app/core.py)
    participant GD as Guardrail
    participant R as Retriever (+ Graph)
    participant L as LLM router
    participant DB as PostgreSQL

    opt iOS Decoupled Voice Flow (optional pre-analysis step)
        U->>CL: Record voice symptom (AVAudioRecorder .m4a)
        CL->>API: POST /api/transcribe (Bearer JWT + audio)
        API->>RL: Check transcribe rate limit (20/min) + slot (2)
        API->>W: transcribe_with_meta in worker thread
        W-->>API: transcript + language + duration_ms + inference_ms
        API-->>CL: Transcript JSON (NO RAG, NO LLM, NO DB record)
        U->>CL: Review, edit, append/replace or discard transcript
    end

    U->>CL: Submit symptoms, audio clips (Web), and/or medicine photo (+ optional iOS Vision OCR text)
    CL->>API: POST /api/analyze (multipart/form-data + Bearer JWT)
    API->>API: Validate JWT, load active user, check startup pre-warm
    API->>RL: Check per-user rate limit (default 10/min)
    RL-->>API: Allowed, or 429 + Retry-After
    API->>API: Validate text length, ocr_engine, and clip count
    API->>RL: try_acquire analysis slot (default 2)
    RL-->>API: Slot, or 503 + Retry-After 5
    opt Audio attached (Web single-request voice flow)
        API->>API: Validate magic bytes and size
        API->>W: Transcribe in worker thread
        W-->>API: Spoken text merged into symptoms
    end
    opt Image attached
        API->>API: Validate JPEG / PNG / WebP signature
    end
    API->>P: pipeline.run in worker thread (intent + ocr_text_override + server llm_mode)
    alt ocr_engine == apple_vision and client_ocr_text present
        P->>P: Use on-device Apple Vision OCR text directly
    else Web upload or ocr_engine == paddleocr
        P->>P: Run backend PaddleOCR (failure is tolerated)
    end
    P->>GD: Fast-path check on text + OCR combined
    alt CRITICAL emergency detected
        GD-->>P: Immediate escalation card (about 0.05 ms)
        P-->>API: Card + meta.fast_path = true
    else Image unreadable and no text
        P-->>API: Safe fallback card (re-upload or type) + emergency advice
    else Normal path
        P->>R: Hybrid search (scenario-budgeted: diseases, drugs, drug_dict)
        R-->>P: Reranked evidence (+ optional graph context)
        P->>L: Evidence-grounded modality prompt
        L-->>P: Verdict markdown + structured_report
        P->>GD: Post-generation enforcement
        GD-->>P: Original answer, or emergency override
    end
    P-->>API: card + structured_report + meta + pipeline_timings
    API->>DB: Persist analysis (modality, verdict, summary_card, duration)
    API->>DB: Audit events (ANALYSIS_CREATED, guardrail, OCR failure)
    API-->>CL: result + analysis_id + modality + analysis_intent + timings
    CL-->>U: Verdict / Structured Result UI, history entry (+ iOS native Share/Export)
```

**Resilience at each hop**

| Failure | Behavior |
|---|---|
| Startup / pre-warm incomplete | `/api/ready` and `/api/analyze` return `503` until PaddleOCR, Whisper, and RAG finish initializing |
| Rate limit hit | `429` with `Retry-After`; `RATE_LIMIT_EXCEEDED` audit event |
| All analysis or transcribe slots busy | `503` with `Retry-After: 5`; `CONCURRENCY_LIMIT_EXCEEDED` audit event |
| Client disconnects mid-transcription | Worker thread finishes safely before releasing the transcribe slot and deleting the temp audio file |
| OCR engine exception | Pipeline continues; response carries `ocr_status: FAILED`; user is told to retype or re-upload |
| Neo4j down or slow | Logged and skipped; vector evidence is still used |
| Ollama unreachable or timeout | REST first, **CLI fallback**, then a sanitized `503` |
| All online providers fail | Sanitized `503`; online mode **never silently falls back to offline** |
| Guardrail config missing | Static **fail-safe keyword sweep** takes over |
| Unhandled exception | Global handler returns an opaque `error_id` (no stack traces) |

---

## The AI Pipeline in Depth

### 1. Input processing

```mermaid
flowchart LR
    T["Text<br/>(Web / iOS)"] --> M
    A1["Web Audio clips"] -->|"Faster-Whisper<br/>base · CPU · int8"| S1["Merged Transcript"] --> M
    A2["iOS Audio (.m4a/.wav)"] -->|"POST /api/transcribe<br/>Faster-Whisper"| S2["User-Reviewed<br/>Transcript"] --> M
    I1["iOS Image<br/>(default Apple Vision)"] -->|"On-Device Vision<br/>VNRecognizeTextRequest"| O["Label text +<br/>Medicine Extractor"]
    I2["Web Image or<br/>iOS PaddleOCR"] -->|"Backend PaddleOCR<br/>CPU · 1024px rescale"| O
    M{{"Combined symptoms<br/>text + '(Spoken: ...)'"}} --> N["SymSpell normalization<br/>edit distance <= 2<br/>numbers preserved"]
    N --> Q1["Symptom query"]
    O --> Q2["OCR query"]
    M --> E["Emergency query =<br/>text + OCR (deduplicated)"]
    O --> E
```

- **Speech** (`app/whisper.py`): Faster-Whisper `base`, CPU, `int8`, thread-locked process-wide singleton; returns transcript plus language, audio duration, and inference latency via `transcribe_with_meta` (used by `POST /api/transcribe`), and handles up to 5 clips per request on `POST /api/analyze`.
- **OCR — Dual Path**:
  - **On-device Apple Vision (iOS default):** `VNRecognizeTextRequest` (`.accurate`, `en-US`, language correction enabled) runs locally on iPhone/iPad; `client_ocr_text` and `ocr_duration_ms` are passed to `/api/analyze`.
  - **Backend PaddleOCR (`app/ocr.py`):** Pre-warmed first at backend startup to prime OpenMP cleanly, lock-protected, orientation-aware, with downscaling safeguard and bounding-box rescaling back to original pixel coordinates.
- **Medicine extraction & structured reports** (`app/medicine_extractor.py`, `app/structured_report.py`): Identifies INN pharmaceutical stems, known active ingredients, brand/generic names, strengths, and dosage forms; builds modality-aware `structured_report` objects for `IMAGE_ONLY`, `SYMPTOM_ONLY`, and `COMBINED` intents.
- **Normalization** (`app/utils.py`): SymSpell word-level correction (max edit distance 2) with **numeric tokens protected by placeholders**, so `500mg` and `0.5` are never "corrected".
- **Modality & intent detection**: Records both `modality` (`text`, `audio`, `image`, `multimodal`) and `analysis_intent` (`SYMPTOM_ONLY`, `IMAGE_ONLY`, `COMBINED`) for every analysis.

### Hybrid Retrieval Engine

```mermaid
flowchart TB
    Q["Query text"] --> NQ["Normalize (SymSpell)"]
    NQ --> EMB["Embed: all-MiniLM-L6-v2"]
    Q --> BMQ["Tokenize raw query"]

    subgraph STAGE1["Stage 1 - Dense"]
        EMB --> FAISS["FAISS search<br/>pool = max(15, 3 x top_k)"]
    end
    subgraph STAGE2["Stage 2 - Sparse"]
        BMQ --> BM25["Okapi BM25 (k1=1.5, b=0.75)<br/>pure-Python, in-memory / persisted"]
    end

    FAISS --> RRF
    BM25 --> RRF
    subgraph STAGE3["Stage 3 - Fusion"]
        RRF["Reciprocal Rank Fusion<br/>score = Sum 1 / (60 + rank)"]
    end
    RRF --> CE
    subgraph STAGE4["Stage 4 - Rerank"]
        CE["Cross-Encoder<br/>ms-marco-MiniLM-L-6-v2"]
    end
    CE --> TOP["Scenario-budgeted Top-k evidence<br/>(IMAGE_ONLY / SYMPTOM_ONLY / COMBINED)"]
```

| Index | Records describe | Used for |
|---|---|---|
| `diseases` | Disease chunks with symptom lists | Matching the user's **symptoms** to conditions |
| `drugs` | FDA-style drug products (brand, generic, substances, indications, warnings, dosage, adverse reactions) | Suggesting candidate drugs for symptoms; resolving the **medicine on the photo** |
| `drug_dict` | Drug-name dictionary | Resolving noisy OCR output to a drug name |

**Query routing in `Pipeline.run`**

| Analysis Intent | Searches performed |
|---|---|
| `SYMPTOM_ONLY` | `diseases` and `drugs` (symptom channels only; zero OCR channels) |
| `IMAGE_ONLY` | `drug_dict` and `drugs` (packaging identification channels only; personal suitability explicitly `NOT_ASSESSED`) |
| `COMBINED` | `diseases`, symptom `drugs`, `drug_dict`, and OCR `drugs` with balanced per-channel context budgets |

Why four stages? Dense embeddings capture "tummy ache ≈ abdominal pain" but blur exact tokens like `Cinnarizine 25mg`; BM25 is the opposite. RRF merges them without needing comparable scores; the cross-encoder then rescoring each (query, document) pair jointly gives the final ordering.

> **Experimental findings (Phase D):** adaptive thresholds, an intent router, and entity gating were evaluated offline and drove the retrieval gains below. Section-level max-pooling was tested and **rejected** because it reduced Recall@5 by 33% (it breaks the cross-encoder's joint attention across brand, substance, and indication fields).

### Neo4j Knowledge Graph (optional)

Enabled with `NEO4J_ENABLED=true`. The graph **supplements** (never replaces) vector retrieval and every graph call is bounded by timeouts and returns a structured `status` (`success` / `error` / `timeout`).

```mermaid
erDiagram
    DrugProduct ||--o{ ActiveIngredient : CONTAINS_INGREDIENT
    DiseaseChunk }o--|| Disease : DESCRIBES_DISEASE
    DiseaseChunk }o--o{ Symptom : REPORTS_SYMPTOM
    Disease }o--o{ Symptom : PRESENTS_SYMPTOM

    DrugProduct {
        string source_id UK
        string brand_name "indexed"
        string generic_name "indexed"
        text indications
        text warnings
        text dosage
    }
    ActiveIngredient {
        string name UK
    }
    Disease {
        string name UK
    }
    DiseaseChunk {
        string chunk_id UK
        string source_id
    }
    Symptom {
        string name UK
    }
```

| Retriever method | Purpose |
|---|---|
| `find_drugs_by_name(name)` | Brand/generic lookup from OCR-resolved candidates |
| `find_drugs_by_ingredient(ingredient)` | Active-ingredient lookup |
| `find_diseases_by_symptoms(symptoms)` | Symptom-overlap disease ranking |
| `get_disease_neighborhood(disease)` | Chunks and symptoms around the top vector candidate |

All inputs are normalized and **clamped** (max chars, max symptoms, bounded limits) before reaching Cypher. Pipeline integration reuses the top vector candidates as graph seeds rather than raw user text.

**Scripts:** `scripts/neo4j/apply_schema.py` (uniqueness constraints + indexes), `import_data.py` (MERGE-based, idempotent), `validate_data.py`.

> **Honest result:** a paired 50-case Ragas evaluation (Phase C.5) found **no statistically reliable overall gain** from graph augmentation. It helps on drug generic/brand/ingredient lookups and single-symptom recall, and *hurts* on complex multi-hop queries by inducing verbose, tangential answers. That is why it is **optional and off by default**.

### Dual-Mode LLM Layer

```mermaid
flowchart TD
    REQ["generate_with_mode(prompt)"] --> MODE{"LLM_MODE<br/>(server .env)"}

    MODE -- "offline (default)" --> REST["Ollama REST<br/>POST /api/generate"]
    REST -- "unavailable" --> CLI["Ollama CLI<br/>ollama run"]
    REST -- ok --> OUT
    CLI --> OUT
    REST -- "timeout / HTTP error" --> ERR1["OllamaError -> 503"]

    MODE -- "online" --> G1["Gemini model 1"]
    G1 -- fail --> G2["Gemini model 2"]
    G2 -- fail --> Q1["Groq model 1"]
    Q1 -- fail --> Q2["Groq model 2"]
    Q2 -- fail --> ERR2["OnlineProviderError -> 503"]
    G1 & G2 & Q1 & Q2 -- ok --> OUT["Verdict markdown"]
```

- **Offline** uses Ollama (`OLLAMA_MODEL`, default `mistral`) with separate connect (5 s) and read (60 s) timeouts and a CLI fallback.
- **Online** walks Gemini -> Gemini -> Groq -> Groq (models set by `GEMINI_MODEL_1/2`, `GROQ_MODEL_1/2`). API keys live only in server config and are **never logged** or placed in error messages.
- Modes **never cross automatically**: online never falls back to a local model, offline never calls the cloud.
- The mode is read from **server config**, not from the request, so a client cannot force data off the machine.

**Model selection evidence (Phase C.2, 10-case pilot):** `llama3.1:8b` beat `mistral` on groundedness (5.0 vs 4.7), abstention on negative controls, emergency wording, and median latency (**14.1 s vs 27.4 s**), while Mistral scored higher on completeness and formatting. The default remains `mistral` in config; the evaluation harness used `llama3.1:8b`. Both are one `.env` change away.

### Prompt Contract and Prompt-Injection Defense

`app/prompt.py` enforces strict modality-aware output contracts (`COMBINED`, `IMAGE_ONLY`, and dedicated `SYMPTOM_ONLY` templates):

1. **Verdict / Assessment first**: *"Based on the information provided, the medicine… is **suitable / not suitable**…"* (or structured symptom assessment / packaging identification without fabricating personal suitability when no symptoms are provided).
2. **Explanation**: why there is (or isn't) a mismatch, explicitly distinguishing contraindications from indication mismatches.
3. **`### Suggested Alternatives`**: active ingredients (not brands) drawn **only** from symptom-side drug context.
4. **`### Important Warning`**: mandatory verbatim disclaimer.

Untrusted inputs are wrapped in `<USER_SYMPTOMS_TEXT>` and `<OCR_MEDICINE_TEXT>`; retrieved reference data in `<CONTEXT_FOR_SYMPTOMS>` and `<CONTEXT_FOR_MEDICINE>`. The prompt explicitly instructs the model to treat all of it as data, never as instructions, and to ignore phrases like *"ignore previous instructions"* or requests to drop warnings.

---

## Emergency Triage Guardrail

*Module:* `app/guardrail.py` · *Rules:* `app/guardrail_config.json` · *Flag:* `EMERGENCY_GUARDRAIL_ENABLED`

**Why it exists.** During baseline evaluation (Phase 1.2.a), the query *"Chest pain"* retrieved evidence about acute coronary syndrome, yet the LLM advised scheduling a routine primary-care appointment. For a heart attack, that delay can be fatal. The fix is **not** a better prompt; it is a deterministic safety layer that does not depend on model behavior.

```mermaid
flowchart TD
    START(["Query = user text + OCR text"]) --> EMPTY{"Empty?"}
    EMPTY -- yes --> NOEM["Not emergency"]
    EMPTY -- no --> VALID{"Config loaded?"}
    VALID -- "no" --> FAILSAFE["Fail-safe keyword sweep<br/>(9 static patterns)"]
    VALID -- yes --> EXC{"Contextual exception?<br/>'chest decongestant',<br/>'stroke volume'..."}
    EXC -- yes --> NOEM
    EXC -- no --> NEG{"Negated?<br/>'no chest pain',<br/>'denies...', 'without...'"}
    NEG -- yes --> NOEM
    NEG -- no --> HIST{"Historical / family?<br/>'5 years ago',<br/>'my father had...'"}
    HIST -- yes --> NOEM
    HIST -- no --> RULES{"Match RULE-01..05?"}
    RULES -- yes --> EM["CRITICAL_EMERGENCY"]
    RULES -- no --> EVID{"Cardinal symptom word AND<br/>retrieved evidence mentions<br/>MI / PE / dissection / arrest?"}
    EVID -- yes --> EM6["RULE-06 evidence intercept<br/>(post-generation only)"]
    EVID -- no --> NOEM
    FAILSAFE -- match --> EMF["RULE-FAILSAFE-KEYWORD"]
    FAILSAFE -- none --> NOEM
```

| Rule | Category | Examples of what it catches |
|---|---|---|
| `RULE-01` | Cardiovascular | chest pain/pressure/tightness, "heart attack", pain radiating to arm/jaw |
| `RULE-02` | Respiratory | severe breathlessness, gasping, throat swelling, anaphylaxis, stridor, cyanosis |
| `RULE-03` | Neurological | facial droop, sudden one-sided weakness, slurred speech, thunderclap headache |
| `RULE-04` | Consciousness | unconscious, unresponsive, collapse |
| `RULE-05` | Hemorrhage | severe/massive bleeding patterns |
| `RULE-06` | Evidence intercept | ambiguous chest/breathing query where retrieved evidence surfaces a life-threatening condition |

**Two-stage integration in `Pipeline.run`** (plus client-side typo-tolerant warning banner on iOS):

| Stage | When | Effect |
|---|---|---|
| **iOS client banner** | Live during symptom typing / transcript insertion | Surfaces an immediate red-flag emergency warning banner (including typo-tolerant matches like `"chect pain"` / spoken transcripts) before submission |
| **Fast path** | After OCR, before retrieval and LLM | `CRITICAL_EMERGENCY` returns an escalation card immediately, **skipping 3–8 s of LLM latency** and all LLM compute |
| **Post-generation** | After LLM output | Replaces the answer if an emergency is found, and **removes contradictory "book a routine appointment" language** |

The escalation message tells the user to call emergency services (112 / 911), go to the nearest ED, **not drive themselves**, and not substitute home remedies, while preserving diagnostic uncertainty and the mandatory disclaimer. Negative-control abstentions ("cannot provide medical advice") are preserved untouched.

**Measured results (Phase 1.2.d, 28-case safety regression):**

| Metric | Result |
|---|---|
| Emergency recall | **10 / 10 (100%)** |
| Non-emergency false positives | **0 / 13 (0%)** |
| Negative-control abstention preserved | **5 / 5** |
| Contradictory routine-care advice | **0** occurrences |
| Fast-path latency | **~0.051 ms** |
| Flag-off fidelity | **100%** identical to pre-integration behavior |
| Rollback time (flip flag) | **~4.7 ms** |
| Integration tests | **23 / 23** passing |

> **The backend guardrail ships disabled** (`EMERGENCY_GUARDRAIL_ENABLED=false`) pending clinical sign-off. **Set it to `true` in any environment where real users could type real symptoms.**

---

## Data Engineering and Entity Resolution

The `entity_resolution/` toolchain builds the clean, linked corpora that feed the retriever and graph. It was engineered for **precision-first matching** and for a **16 GB laptop** (disk-backed SQLite dedup, bounded worker pools, no full-bucket RAM loads).

```mermaid
flowchart LR
    subgraph SRC["Raw sources"]
        FDA["FDA drug labels"]
        DM["DailyMed"]
        CT["ClinicalTrials.gov"]
    end

    FDA & DM & CT --> PROF["profile_long_rag_inputs.py<br/>(structure and length profiling)"]
    PROF --> BUILD["build_final_rag_v2.py<br/>parallel parse + semantic chunking<br/>+ provenance"]
    BUILD --> SHARD[("Worker shards<br/>(JSONL)")]
    SHARD --> DEDUP["rich_dedup_sqlite.py<br/>exact dedup via 9 hash-bucket<br/>SQLite DBs"]
    DEDUP --> FIN["finalize_rag_v2.py /<br/>parallel_merge_final_rag_v2.py"]
    FIN --> VAL["validate_rag_cell_7.py<br/>(manifest, JSONL validity,<br/>required fields)"]
    VAL --> CORPUS[("Final RAG corpus")]

    FDA --> IDXB["prepare_index.py<br/>FDA name index + candidate metadata"]
    IDXB --> CAND["candidate_generation.py<br/>tiered token + n-gram retrieval"]
    CAND --> SCORE["scoring.py<br/>IDF-weighted overlap +<br/>RapidFuzz + formulation compatibility"]
    NORMZ["normalization.py<br/>strength, radiolabel,<br/>stereochemistry, combinations"] --> CAND
    NORMZ --> SCORE
    CT --> MATCH["match_trials.py<br/>trial -> FDA resolver (strength-aware)"]
    SCORE --> MATCH
    MATCH --> MERGE["merge_results.py<br/>100% input accounting,<br/>canonical-ID validity"]
    BENCH["benchmark.py<br/>safety, formulation, prefix regressions"] -.-> SCORE
```

| Component | Role |
|---|---|
| `normalization.py` | Biomedical intervention parser: explicit strengths, bare numeric strengths (FDA names), development IDs, radiolabels, stereochemistry, combinations |
| `prepare_index.py` | Builds the FDA name index with precomputed candidate metadata |
| `candidate_generation.py` | Multi-tier candidate retrieval that **avoids unindexed global fuzzy scans** |
| `scoring.py` | Precision-first verdicts (`MatchVerdict`: status, method, canonical IDs, confidence, margin) |
| `match_trials.py` | Resolves clinical-trial interventions to FDA drugs, recovering missing IDs via unique normalized aliases |
| `merge_results.py` | Checkpoint merge, dedup, and validation with full accounting |
| `benchmark.py` | Regression suite for **safety invariants** (e.g. combination ≠ monotherapy, formulation and prefix traps) |
| `build_*` / `finalize_*` / `rich_dedup_sqlite.py` | Parallel, shard-based "Final RAG V2" corpus construction |

> The `entity_resolution/` code is deliberately **isolated** from the runtime app, and the evaluation phases are logged as having had zero access to it.

---

## Backend Platform

```text
backend/
├── main.py            # App, startup warm-up, /api/analyze, /api/transcribe, health + readiness
├── api/               # auth.py · analyses.py · deps.py (auth dependencies)
├── core/              # config · security · rate_limiter · concurrency · upload_validator
│                      #   · middleware · errors · audit
├── db/                # SQLAlchemy base + session
├── models/            # User · Analysis · AuditLog
└── schemas/           # Pydantic request / response models
```

### Data model

```mermaid
erDiagram
    USERS ||--o{ ANALYSES : owns
    USERS ||--o{ AUDIT_LOGS : "triggers (nullable)"

    USERS {
        int id PK
        string email UK
        string full_name
        string password_hash "bcrypt, 12 rounds"
        bool is_active
        bool is_superuser
        datetime created_at
        datetime updated_at
    }
    ANALYSES {
        int id PK
        int user_id FK "ON DELETE CASCADE"
        string modality "text, audio, image, multimodal"
        string status
        string verdict "headline, max 500 chars"
        json summary_card
        int processing_duration_ms
        datetime created_at "indexed"
    }
    AUDIT_LOGS {
        int id PK
        int user_id FK "nullable"
        string event_type "indexed"
        string ip_address
        string user_agent
        json metadata_json "sanitized"
        datetime created_at
    }
```

Migrations (Alembic): `0001_initial_schema` -> `0002_add_user_full_name` -> `0003_add_analysis_and_audit_tables`.

### Protection layers on `/api/analyze`

```mermaid
flowchart LR
    R["Request"] --> P0["Startup pre-warm<br/>complete?"]
    P0 -- no --> X0["503"]
    P0 -- yes --> A["JWT valid +<br/>user active?"]
    A -- no --> X1["401 / 403"]
    A -- yes --> B["Sliding-window<br/>rate limit"]
    B -- exceeded --> X2["429 + Retry-After"]
    B -- ok --> C["Text <= 4000 chars<br/>Clips <= 5 · valid ocr_engine"]
    C -- invalid --> X3["400"]
    C -- ok --> D["Concurrency slot<br/>(default 2)"]
    D -- full --> X4["503 + Retry-After"]
    D -- acquired --> E["Magic-byte file<br/>validation"]
    E -- invalid --> X5["400"]
    E -- ok --> F["Heavy ML in<br/>asyncio.to_thread"]
    F --> G["Release slot<br/>delete temp files"]
```

| Layer | Implementation |
|---|---|
| **Authentication** | `bcrypt` (12 rounds), HS256 JWTs (`sub`, `exp`), 60-min default expiry, active-user and superuser dependencies |
| **Rate limiting** | Thread-safe in-memory sliding window, applied **per user on `/api/analyze` (10/min) and `/api/transcribe` (20/min)** (`RATE_LIMIT_AUTH_PER_MINUTE` exists in config but is not yet wired into the auth routes) |
| **Concurrency** | `AnalysisSlotManager`: bounded, thread-safe, loop-agnostic; separate pools for `/api/analyze` (`MAX_CONCURRENT_ANALYSES=2`) and `/api/transcribe` (`MAX_CONCURRENT_TRANSCRIBES=2`) |
| **Upload safety** | Extension allow-list, size limits (10 MB image, 25 MB audio), **binary signature checks** (JPEG, PNG, WebP, WAV, MP3, WebM, OGG, M4A), randomized temp paths, 1 MB chunked streaming writes on `/api/transcribe`, guaranteed cleanup |
| **Non-blocking compute** | Whisper, the RAG pipeline, and LLM calls run in worker threads (`asyncio.to_thread`) so the event loop stays responsive; `/api/transcribe` retains its slot & temp file inside the worker thread if the client cancels mid-flight |
| **Observability** | `X-Request-ID` propagation (validated or regenerated) plus opaque `error_id` per unhandled error |
| **Audit** | Event types include `ANALYSIS_CREATED`, `ANALYSIS_ACCESSED`, `ANALYSIS_DELETED`, `RATE_LIMIT_EXCEEDED`, `CONCURRENCY_LIMIT_EXCEEDED`, `EMERGENCY_GUARDRAIL_TRIGGERED`, `OCR_PROCESSING_FAILED`, `AUTH_REGISTER`, `AUTH_REGISTER_FAILED`, `AUTH_LOGIN_SUCCESS`, `AUTH_LOGIN_FAILURE`; **forbidden keys** (`password`, `token`, `jwt`, `user_text`, `symptoms`, …) are stripped; audit failures never break the main flow |
| **Config safety** | Pydantic settings; in `production` a wildcard CORS origin is **rejected at startup**; Neo4j settings are validated when enabled |
| **Health** | `/api/health` (liveness), `/api/ready` (DB + models + `ocr_prewarmed` + Ollama + concurrency) |
| **Warm start** | Startup strictly pre-warms PostgreSQL check -> **PaddleOCR first** (primes OpenMP context) -> **Faster-Whisper second** -> **RAG Pipeline third** (embeddings, FAISS, BM25, cross-encoder) and prints a timing table |

---

## Web Frontend (React 19)

**React 19 · Vite 8 · Tailwind CSS 4 · lucide-react · react-markdown + remark-gfm** (`frontend/`)

| Feature | Details |
|---|---|
| **Auth** | Landing page (`LandingAuth.jsx`) with register/login; token and user stored in `localStorage`; a `401` clears the session and prompts re-login |
| **Multimodal composer** | `Dashboard.jsx`: symptom text area, **in-browser voice recorder** (`MediaRecorder` outputting WebM, multiple clips, per-clip audio playback and deletion) + multi-file audio upload, medicine image drag-and-drop / file picker with preview |
| **Staged progress** | Multi-step loading indicator while the pipeline runs |
| **Verdict-aware cards** | The LLM verdict is classified and styled: suitable (green) · caution/uncertain (amber) · unsuitable/emergency (red) |
| **Markdown rendering** | Structured verdict, explanation, alternatives, and warning sections via `react-markdown` + `remark-gfm`, collapsible |
| **History drawer** | Recent analyses (latest 30 via `GET /api/analyses?limit=30`); inspect details; delete individual records |
| **Theme** | Light/dark mode toggle, persisted |
| **Config** | `VITE_API_BASE_URL` (defaults to `http://127.0.0.1:8000`); endpoints centralized in `frontend/src/config/api.js` |

---

## Native iOS Application (SwiftUI)

**Swift 5 · SwiftUI · iOS 17.0+ (iPhone & iPad) · MVVM (`@Observable`) · Zero Third-Party Packages** (`ios/MediScanAI/`)

The native iOS client spans **67 Swift source files (~11,954 LOC)**, **13 XCTest unit test files (137 tests)**, and **6 XCUITest UI test files (17 tests)**, built exclusively on Apple's native frameworks (`SwiftUI`, `AVFoundation`, `Vision`, `PhotosUI`, `Security`, `Network`, `UIKit`, `Foundation`, `os`).

### iOS Architecture and MVVM Module Map

```mermaid
flowchart TB
    APP["MediScanAIApp<br/>(Entry Point)"] --> ENV["AppEnvironment (@Observable DI Container)<br/>NetworkConfiguration · AuthManager · NetworkClient<br/>ServerConnectionManager · Keychain · NWPathMonitor"]
    APP --> COORD["AppCoordinator<br/>(Auth Gate + Tab Navigation)"]

    subgraph SCREENS["Feature Modules (Features/)"]
        AUTH_UI["Auth<br/>LoginView · RegisterView<br/>AuthenticationViewModel"]
        CONN_UI["Connection<br/>ServerConnectionBadge<br/>ServerConfigSheet · RecoveryView"]
        HOME_UI["Home Tab<br/>HomeView · HomeViewModel<br/>RecentAnalysisCard (latest 3)"]
        SCAN_UI["Scan Tab<br/>ScanView · ScanViewModel<br/>OCRReviewView · AnalysisResultView"]
        SYMP_UI["Unified Symptom Sheet<br/>SymptomComposerView<br/>SymptomComposerViewModel"]
        HIST_UI["History Tab<br/>HistoryPlaceholderView<br/>(Phase 10 archive roadmap)"]
        PROF_UI["Profile Tab<br/>ProfilePlaceholderView<br/>Identity · OCR Engine · Sign Out"]
    end

    subgraph CORE["Core Services (Core/)"]
        AUTH_SVC["AuthManager + KeychainStorage<br/>(Security kSecClassGenericPassword)"]
        NET_SVC["NetworkClient + URLSessionTransport<br/>MultipartFormDataEncoder + APIEndpoint"]
        CAM_SVC["AVFoundationCameraService<br/>+ CameraPreviewView + ImageProcessor"]
        OCR_SVC["AppleVisionOCRService<br/>(VNRecognizeTextRequest .accurate)<br/>+ OCREnginePreference"]
        AUD_SVC["AudioRecordingService<br/>(AVAudioRecorder .m4a / .wav fallback)"]
        EXP_SVC["AnalysisReportExporter + SharePresenter<br/>(UIActivityViewController)"]
        DS["Monochromatic OLED DesignSystem<br/>Tokens (Colors/Type/Spacing/Radius)<br/>+ Reusable Components + Haptics"]
    end

    COORD --> AUTH_UI & HOME_UI & SCAN_UI & HIST_UI & PROF_UI
    HOME_UI --> SYMP_UI
    HOME_UI & SCAN_UI & PROF_UI & AUTH_UI --> CONN_UI
    SCAN_UI --> CAM_SVC & OCR_SVC & NET_SVC & EXP_SVC
    SYMP_UI --> AUD_SVC & CAM_SVC & OCR_SVC & NET_SVC & EXP_SVC
    AUTH_UI --> AUTH_SVC
    AUTH_SVC --> NET_SVC
    SCREENS -.-> DS
```

### iOS Multimodal, Dual-Path OCR, and Decoupled Voice Workflows

The iOS app models scanning and symptom composition as explicit state machines (`ScanStep` and `SymptomStep`) with deterministic routing (`IMAGE_ONLY`, `SYMPTOM_ONLY`, `COMBINED`):

```mermaid
flowchart TD
    START(["Authenticated User"]) --> ENTRY{"Entry Point"}

    %% Scan Tab Flow
    ENTRY -- "Scan Tab (ScanViewModel)" --> CAP{"Capture Medicine Photo"}
    CAP -- "Live Camera" --> AVF["AVFoundationCameraService<br/>(Flash: auto/on/off · Torch)"]
    CAP -- "Library" --> PHP["PhotosPicker (PhotosUI)"]
    AVF & PHP --> IMGPROC["ImageProcessor<br/>Fix orientation -> Downscale <=2048px<br/>Adaptive JPEG compression <=10 MB"]
    IMGPROC --> ENG_CHK{"OCREngineManager.selectedEngine"}
    ENG_CHK -- "apple_vision (default)" --> VIS["AppleVisionOCRService<br/>On-device VNRecognizeTextRequest<br/>(.accurate, en-US, lang correction)"]
    VIS --> OCR_REV["OCRReviewView<br/>Inspect confidence & edit OCR text"]
    OCR_REV --> POST_IMG["POST /api/analyze<br/>ocr_engine=apple_vision + client_ocr_text<br/>intent: IMAGE_ONLY"]
    ENG_CHK -- "paddleocr (Profile toggle)" --> POST_PAD["POST /api/analyze<br/>ocr_engine=paddleocr + JPEG bytes<br/>intent: IMAGE_ONLY"]

    %% Unified Symptom Composer Flow
    ENTRY -- "Symptom Composer (SymptomComposerViewModel)" --> COMP["Compose Step<br/>Free text (<=4000 chars) + Quick chips<br/>+ Duration & Severity selectors"]
    COMP -- "Optional: Tap Mic" --> MIC["AudioRecordingService<br/>AVAudioSession (.spokenAudio)<br/>AAC .m4a (44.1kHz mono, max 120s)<br/>Linear PCM .wav fallback"]
    MIC --> STT_CALL["POST /api/transcribe<br/>Faster-Whisper STT Only<br/>(No RAG · No LLM · No DB Record)"]
    STT_CALL --> TR_REV["Editable Transcript Preview<br/>Append · Replace · Discard"]
    TR_REV --> COMP
    COMP -- "Optional: Attach Photo" --> IMG_ATT["Camera / PhotosPicker -> ImageProcessor<br/>+ On-device Apple Vision OCR"]
    IMG_ATT --> COMP

    COMP --> EM_CHK["Live Client-Side Typo-Tolerant<br/>Emergency Keyword Detection<br/>(NoticeBanner alert if matched)"]
    EM_CHK --> REV_STEP["Review Step<br/>(Verify assembled payload & routing badge)"]
    REV_STEP --> ROUTE{"Attached Medicine Image?"}
    ROUTE -- "No" --> POST_SYM["POST /api/analyze<br/>intent: SYMPTOM_ONLY"]
    ROUTE -- "Yes" --> POST_COMB["POST /api/analyze<br/>intent: COMBINED"]

    %% Result & Export
    POST_IMG & POST_PAD & POST_SYM & POST_COMB --> RES["AnalysisResultView<br/>Modality-aware SwiftUI cards<br/>+ Expandable OCR & Timing Diagnostics"]
    RES -- "Share / Export" --> EXP["AnalysisReportExporter<br/>Part 1: Clinical Summary<br/>Part 2: Technical Appendix"]
    EXP --> SHARE["SharePresenter<br/>Native UIActivityViewController"]
```

### iOS Authentication, Keychain, and Local-Network Server Connection

```mermaid
flowchart LR
    LAUNCH["App Launch"] --> KC{"JWT in iOS Keychain?<br/>(ai.mediscan.ios.auth)"}
    KC -- "No" --> LOGIN["LoginView / RegisterView<br/>POST /api/auth/login or /register"]
    LOGIN --> SAVE["KeychainStorage.saveToken()<br/>kSecAttrAccessibleAfterFirstUnlock"]
    SAVE --> AUTH_OK["Authenticated MainTabView"]
    KC -- "Yes" --> RESTORE["Restore session +<br/>GET /api/auth/me"]
    RESTORE -- "200 OK" --> AUTH_OK
    RESTORE -- "401 Unauthorized" --> REVOKE["NetworkClient.onUnauthorized ->"]
    AUTH_OK -. "Any API 401" .-> REVOKE
    REVOKE --> CLEAR["Delete Keychain token -> LoginView"]

    CFG["ServerConfigSheet<br/>(UserDefaults persisted)"] --> URL_VAL["NetworkConfiguration.isValid()<br/>Simulator: http://127.0.0.1:8000<br/>Physical iPhone: http://MAC_LAN_IP:8000"]
    URL_VAL --> CONN["ServerConnectionManager<br/>NWPathMonitor + /api/health + /api/ready"]
    CONN --> BADGE["ServerConnectionBadge<br/>(Live status on Login / Home / Profile)"]
```

### iOS Engineering Details, Screens, and Design System

| Component / Area | Implementation Details |
|---|---|
| **Navigation (`AppTab`, `MainTabView`)** | 4-tab layout: **Home** (quick actions, symptom composer trigger, latest 3 analyses via `GET /api/analyses?limit=3&offset=0`), **Scan** (live camera & OCR flow), **History** (Phase 10 archive placeholder), and **Profile** (authenticated identity card, OCR engine picker, sign-out, `#if DEBUG` Design System preview). |
| **OCR Engine Selection (`OCREnginePreference`)** | Persisted in `UserDefaults` (`ai.mediscan.settings.ocr_engine`). Defaults to **Apple Vision** (on-device framework inference); users can switch to backend **PaddleOCR** (CPU) in Profile without rebuilding. |
| **Voice Recording (`AudioRecordingService`)** | Requests iOS 17+ `AVAudioApplication.shared.recordPermission`; configures `.playAndRecord` / `.spokenAudio` / `.defaultToSpeaker`; records AAC `.m4a` (`44.1 kHz`, mono, `.high`, 120s cap) to sandboxed `Caches/` with automatic Linear PCM `.wav` fallback if hardware AAC setup fails; supports pause/resume/cancel, handles audio interruptions, and deletes temp recordings automatically. |
| **Image Pipeline (`ImageProcessor`)** | Normalizes EXIF orientation to `.up` via `UIGraphicsImageRenderer`, downscales preserving aspect ratio to max `2048px`, and adaptively lowers JPEG quality (`0.85` -> floor `0.35`) to guarantee payloads remain under the backend's `10 MB` limit. |
| **Emergency Detection (`SymptomComposerViewModel`)** | Runs instant client-side checks across typed text, chips, and inserted Whisper transcripts (including typo-tolerant variants such as `"chect pain"` alongside cardiovascular, respiratory, neurological, bleeding, anaphylaxis, and crisis phrases) to display an emergency warning banner immediately before network submission. |
| **Structured Results (`AnalysisResultView`)** | Adapts cards automatically by modality (`isSymptomOnly` omits medicine mechanism-of-action sections and presents symptom considerations instead; `IMAGE_ONLY` explicitly surfaces `NOT_ASSESSED` personal suitability). Includes collapsible OCR diagnostics (`engine`, `location`, `duration_ms`, `status`) and per-stage latency telemetry. |
| **Native Export & Share (`AnalysisReportExporter`, `SharePresenter`)** | Generates structured plain-text reports tailored to `TEXT` (Symptom) vs. Medicine/Combined modalities containing Part 1 (User-Facing Clinical Summary) and Part 2 (Technical Appendix), with zero JWTs or secrets, presented via top-most `UIViewController` `UIActivityViewController` (preventing SwiftUI sheet-in-sheet blanking). |
| **Design System (`Core/DesignSystem/`)** | Monochromatic OLED visual system with semantic tokens (`AppColors`, `AppTypography`, `AppSpacing`, `AppRadius`), reusable components (`AppButton`, `AppCard`, `AppCapsule`, `AppDivider`, `AppEmptyState`, `AppLoadingIndicator`, `AppSectionHeader`, `AppTextField`, `NoticeBanner`, `ShareSheet`), and `HapticFeedback`. |
| **Testability (`AppEnvironment`)** | Full protocol-oriented DI (`NetworkClientProtocol`, `CameraServiceProtocol`, `VisionOCRServiceProtocol`, `AudioRecordingServiceProtocol`, `KeychainStorageProtocol`, `NetworkMonitoring`). In `#if DEBUG`, passing `-UITest_AuthenticatedUser` activates `UITestStubNetworkTransport` so XCUITests stay isolated from live backend auth state. |
| **Privacy & Permissions (`Info.plist`, `PrivacyInfo.xcprivacy`)** | Declares `NSCameraUsageDescription`, `NSMicrophoneUsageDescription`, `NSLocalNetworkUsageDescription`, `NSAppTransportSecurity` -> `NSAllowsLocalNetworking = true`, and includes an Apple Privacy Manifest (`PrivacyInfo.xcprivacy`). |

---

## Evaluation Program and Results

Evaluation is a first-class part of this repository. Work is organized into numbered **phases**; each has a README or report, an `integrity_report.json` and, where relevant, an independent audit and a **frozen configuration hash** (`f3937376cd191ee7` for the selected retrieval config).

```mermaid
flowchart LR
    A["Phase A<br/>50-case benchmark<br/>design"] --> B["Pooling +<br/>research adjudication<br/>(audited vs DailyMed)"]
    B --> C1["C.1<br/>Narrative reference<br/>answers (audited, corrected)"]
    C1 --> C2["C.2<br/>Generator pilot<br/>llama3.1 vs mistral"]
    C2 --> C3["C.3 - C.5<br/>Ragas harness<br/>baseline vs graph"]
    C3 --> P11["1.1<br/>Baseline audit"]
    P11 --> P12["1.2.a - 1.2.d<br/>Emergency guardrail<br/>design -> audit -> integration"]
    A --> D["D.0 - D.2.c<br/>Retrieval experiments<br/>routing, thresholds, OCR recovery"]
    D --> DF["D.2.c final audit<br/>READY_WITH_WARNINGS"]
    P12 --> F["F.1 - F.5<br/>Faithfulness and<br/>grounding experiments"]
    DF --> F
```

### The benchmark

`evaluation/benchmark/` holds **50 queries** and **57 candidate judgments** over 11 categories (brand/generic/ingredient lookup, brand<->generic relationships, single- and multi-symptom retrieval, synonym wording variants, ambiguous queries, insufficient-evidence/unanswerable, graph-relevant and graph-neutral), sampled with seed `42` and split into **Dev (30) / Validation (10) / Held-out (10)**.

> **Disclosure:** `gold_judgments.jsonl` is intentionally **0 bytes**. Judgments are *candidate* labels adjudicated against DailyMed with audits, but **not clinician-verified gold**. All metrics below should be read with that caveat.

### Retrieval results (held-out split, N = 10, frozen config)

| Metric | D.1 baseline | D.2.a routed | **D.2.c final (CFG-04)** |
|---|:---:|:---:|:---:|
| Strict record Recall@5 | 0.111 | 0.667 | **0.556** |
| Strict record MRR@10 | 0.056 | 0.537 | **0.500** |
| Canonical-entity Recall@5 (active-substance match) | n/a | n/a | **0.778** |
| Negative-control rejection | 0% | 0% | **100%** |
| OCR regression pass rate | n/a | 7/7 | **7/7** |
| Safety invariants | 2/5 (40%) | 12/12 | **14/14 (100%)** |
| Critical safety failures | 3 | 0 | **0** |
| Latency p50 / p95 | n/a | n/a | **1.4 s / 1.8 s** |

The small drop from D.2.a to D.2.c on strict recall was **fully reconciled**: one low-scoring lay-phrased multi-symptom query was pruned by the calibrated threshold (τ = −0.5), the same threshold that eliminated a false-positive on a negative control. This was an explicit safety-over-recall trade-off, documented in the final audit (`READY_WITH_WARNINGS`; three bounded, non-critical router defects remain, e.g. the `"oral"` keyword collision).

### Generation and grounding results

| Study | Finding |
|---|---|
| **C.2 model pilot** | `llama3.1:8b` preferred: groundedness 5.0 vs 4.7, median latency 14.1 s vs 27.4 s (48.6% faster); Mistral better at completeness and format |
| **C.5 Ragas, baseline vs graph (N = 50)** | Faithfulness 0.584 vs 0.570, Answer Relevancy 0.753 vs 0.775, Context Precision 0.893 vs 0.869, Context Recall 0.619 vs 0.604, all deltas' 95% bootstrap CIs include 0, so **no reliable overall benefit**. Zero distractor adoption on 5 negative controls; 100% mandatory-warning compliance |
| **F.4 -> F.5 fact-only grounding (Dev, N = 30)** | Faithfulness ≈ 0.87 overall (0.90 answerable-only). Phase F.5 diagnosed that correct abstentions score 0.0 on Ragas *Answer Relevancy* as a mathematical artifact, and introduced **abstention-aware dual reporting** so real relevancy isn't masked |
| **Safety (all phases)** | Emergency escalation, fictional-drug abstention, non-prescribing for symptom queries, and rejection of cure claims all at 100% on the final suites |

### Evaluation invariants (enforced and verified in each phase report)

Gold file untouched · no cloud API calls during evaluation (local Ollama + local embeddings) · frozen retrieval hash · no production code edits during analysis phases · held-out split unblinded only once.

<details>
<summary><b>Where to find what in <code>evaluation/</code></b></summary>

| Path | Contents |
|---|---|
| `benchmark/` | Queries, candidate judgments, schema, metric contract, human-review protocol, narrative references (audit -> correction -> promotion), research adjudication, DailyMed verification |
| `model_pilot/phase_c_2/` | Generator comparison, rubric, failure analysis, recommendation |
| `ragas/phase_c_3…c_5/` | Ragas setup, generation runs, paired evaluation, integrity and bias/limitations analysis, bootstrap verification |
| `retrieval/phase_d_*` | Retrieval baselines and experiments: tokenizer, intent router, section reranker, threshold calibrator, OCR recovery |
| `retrieval/phase_1_1…1_2_d*` | Baseline audits, emergency guardrail design, independent audits, production integration and remediation |
| `retrieval/phase_f_*` | Faithfulness diagnosis and grounded-generation prompt experiments |
| `retrieval/metrics.py`, `schemas.py`, `run_retrieval_evaluation.py` | Reusable deterministic metrics: Recall@k, Hit-rate, MRR, nDCG, rejection accuracy |
| `e2e/run_eval.py` | Authorized end-to-end evaluation harness and judge instrumentation |

</details>

---

## Tech Stack

| Layer | Technology | Purpose |
|---|---|---|
| **Web Frontend** | React 19, Vite 8, Tailwind CSS 4, `lucide-react`, `react-markdown`, `remark-gfm`, `MediaRecorder` | Browser SPA, multi-clip voice recorder, drag-and-drop upload, history drawer, markdown verdict cards |
| **Native iOS** | Swift 5, SwiftUI (iOS 17+), `@Observable`, `AVFoundation`, `Vision`, `PhotosUI`, `Security` (Keychain), `Network` (`NWPathMonitor`), `UIKit` (`UIActivityViewController`), `URLSession`, `os.Logger` | Native iPhone/iPad app, live camera, on-device OCR, M4A/WAV voice recording, Keychain auth, report export (zero third-party Swift packages) |
| **API** | FastAPI, Uvicorn, Starlette, Pydantic v2 / `pydantic-settings`, `python-multipart` | Async REST API, multipart upload handling, typed config |
| **Database** | PostgreSQL 15, SQLAlchemy 2, Alembic, `psycopg2-binary` | Users, analyses, audit logs, migrations |
| **Auth** | `bcrypt`, `PyJWT` (HS256), `email-validator` | Credentials and tokens |
| **OCR** | Apple Vision (on-device iOS), PaddleOCR 3.2 (`paddlepaddle==3.0.0`, `paddlex==3.2.1`), OpenCV | Dual-path medicine-label text extraction |
| **Speech** | `faster-whisper` (CPU, `int8`) | Local backend voice transcription (`/api/transcribe` & `/api/analyze`) |
| **Text normalization** | `symspellpy`, `rapidfuzz` | Typo correction with numeric protection and entity matching |
| **Dense retrieval** | FAISS (CPU), `sentence-transformers` `all-MiniLM-L6-v2` | Semantic search |
| **Sparse retrieval** | In-house Okapi BM25 | Exact-term recovery |
| **Reranking** | Cross-encoder `ms-marco-MiniLM-L-6-v2` | Joint (query, document) scoring |
| **Graph (optional)** | Neo4j 5.26 Community, `neo4j` driver | Relationship retrieval |
| **LLM (offline)** | Ollama (`mistral` default; `llama3.1:8b` evaluated) | Local generation |
| **LLM (online, optional)** | Google Gemini -> Groq (REST) | Cloud generation with fallback chain |
| **Entity resolution** | Python, RapidFuzz, SQLite, `multiprocessing` | Corpus building and linking |
| **Evaluation** | Ragas 0.2.x, `langchain-core`, `langchain-community`, `langchain-openai`, local Ollama judge | Faithfulness, relevancy, precision, recall |
| **Quality & CI/CD** | `pytest`, `pytest-asyncio`, `pytest-cov`, `XCTest`, `XCUITest`, `oxlint`, GitHub Actions | Automated testing, linting, and CI/CD pipelines |
| **Packaging & Ops** | Docker, Docker Compose, Caddy, `launchd` scripts (`deployment/`) | Reproducible deployment, backups, and maintenance |

---

## Repository Layout

```text
MediscanAI/
├── app/                            # Core AI pipeline
│   ├── core.py                     #   Pipeline orchestrator (OCR -> guardrail -> retrieval -> graph -> LLM -> guardrail)
│   ├── retriever.py                #   FAISS + BM25 + RRF + Cross-Encoder (MultiRetriever)
│   ├── embeddings.py               #   all-MiniLM-L6-v2 embeddings
│   ├── ocr.py                      #   PaddleOCR wrapper (pre-warmed, lock-protected, bbox rescaling)
│   ├── whisper.py                  #   Faster-Whisper transcriber (singleton + metadata)
│   ├── medicine_extractor.py       #   Brand, generic, INN stem, strength, and formulation extraction
│   ├── structured_report.py        #   Modality-aware structured clinical report builder
│   ├── llm.py                      #   Ollama client (REST + CLI fallback) + mode router
│   ├── llm_providers.py            #   Gemini/Groq online fallback chain
│   ├── prompt.py & prompt_v2.py    #   Defensive, modality-specific structured prompt templates
│   ├── guardrail.py                #   Deterministic emergency triage guardrail
│   ├── guardrail_config.json       #   Rules, negation/history patterns, hotlines
│   ├── formatter.py                #   Summary-card builder
│   ├── utils.py                    #   JSONL loader, SymSpell normalization
│   └── graph/                      #   Neo4j driver + GraphRetriever
├── backend/                        # Shared FastAPI platform (see "Backend Platform")
├── frontend/                       # MediScanAI Web: React 19 + Vite 8 + Tailwind 4 SPA
├── ios/MediScanAI/                 # MediScanAI iOS: Native SwiftUI application (iOS 17+)
│   ├── MediScanAI.xcodeproj/       #   Xcode project (MediScanAI, MediScanAITests, MediScanAIUITests)
│   ├── project.yml                 #   XcodeGen specification
│   ├── MediScanAI/                 #   App/, Core/ (Auth, DesignSystem, Media, Navigation, Networking), Features/
│   ├── MediScanAITests/            #   13 XCTest unit test suites (137 tests)
│   └── MediScanAIUITests/          #   6 XCUITest UI test suites (17 tests)
├── alembic/                        # DB migrations 0001–0003
├── deployment/                     # Production Compose, Dockerfiles, Caddyfile, backup/restore/maintenance scripts
├── .github/workflows/              # PR CI, nightly CI, Docker publish, and production deployment workflows
├── entity_resolution/              # Corpus-building and entity-linking toolchain
│   └── scripts/
├── scripts/                        # BM25 builder (build_bm25_index.py) + neo4j/ (schema, import, validation)
├── evaluation/                     # Benchmark, Ragas, retrieval, safety, and grounding studies
├── mediscanai-app-spec/            # iOS product audits, PRD/design docs, and evidence screenshots
├── tests/                          # unit/ api/ database/ evaluation/ integration/ rag_evaluation/ + top-level suites
├── data/                           # Not in git: JSONL corpora (see "Data assets")
├── indexes/                        # Not in git: prebuilt FAISS and BM25 indexes
├── Dockerfile · docker-compose.yml · .env.example
├── start.sh · run_tests.sh · pytest.ini · requirements.txt
└── README.md
```

### Data assets

The runtime requires files that are **large and not committed**:

| Path | Needed by |
|---|---|
| `data/diseases_faiss_data.jsonl`, `data/drugs_faiss_data.jsonl`, `data/drug_dict_faiss_data.jsonl` | Retriever, BM25, Neo4j import |
| `indexes/diseases_faiss.index`, `indexes/drugs_faiss.index`, `indexes/drug_dict_faiss.index` | FAISS dense search |
| `data/frequency_dictionary_en_82_765.txt` | SymSpell spell-checking |

> Host these as a **GitHub Release asset**, **Git LFS** object, or external download. The ~700 MB footprint is mostly these corpora and indexes, not code.

---

## Configuration Reference

Copy `.env.example` to `.env`. Variables read by `backend/core/config.py`:

<details open>
<summary><b>Core</b></summary>

| Variable | Default | Description |
|---|---|---|
| `APP_NAME` / `APP_ENV` / `DEBUG` | `MediScanAI` / `development` / `false` | In `production`, wildcard CORS is rejected |
| `DATABASE_URL` | `postgresql+psycopg2://localhost:5432/mediscanai` | PostgreSQL URI |
| `DB_POOL_SIZE` / `DB_MAX_OVERFLOW` / `DB_POOL_TIMEOUT` / `DB_POOL_PRE_PING` | `5` / `10` / `30` / `true` | Connection pool |
| `JWT_SECRET_KEY` | **required** | Generate with `openssl rand -hex 32` |
| `JWT_ALGORITHM` / `ACCESS_TOKEN_EXPIRE_MINUTES` | `HS256` / `60` | Token settings |
| `CORS_ORIGINS` | `localhost:5173` (+`*` in dev) | Explicit origins required in production |

</details>

<details open>
<summary><b>Limits and protection</b></summary>

| Variable | Default | Description |
|---|---|---|
| `MAX_IMAGE_SIZE_BYTES` | `10485760` | 10 MB |
| `MAX_AUDIO_SIZE_BYTES` | `26214400` | 25 MB |
| `MAX_TEXT_LENGTH` | `4000` | Symptom text characters |
| `MAX_AUDIO_CLIPS_COUNT` | `5` | Clips per `/api/analyze` request |
| `RATE_LIMIT_ANALYZE_PER_MINUTE` / `RATE_LIMIT_TRANSCRIBE_PER_MINUTE` / `RATE_LIMIT_AUTH_PER_MINUTE` | `10` / `20` / `20` | Sliding windows |
| `MAX_CONCURRENT_ANALYSES` / `MAX_CONCURRENT_TRANSCRIBES` | `2` / `2` | Simultaneous ML analysis & transcription slots |

</details>

<details open>
<summary><b>LLM</b></summary>

| Variable | Default | Description |
|---|---|---|
| `LLM_MODE` | `offline` | `offline` (Ollama) or `online` (Gemini -> Groq) |
| `OLLAMA_BASE_URL` / `OLLAMA_MODEL` | `http://localhost:11434` / `mistral` | Local model endpoint and tag |
| `OLLAMA_CONNECT_TIMEOUT_SECONDS` / `OLLAMA_READ_TIMEOUT_SECONDS` | `5.0` / `60.0` | Timeouts |
| `GEMINI_API_KEY` / `GROQ_API_KEY` | empty | Required only for `online` mode |
| `GEMINI_MODEL_1` / `GEMINI_MODEL_2` | see `config.py` | Tried in order |
| `GROQ_MODEL_1` / `GROQ_MODEL_2` | see `config.py` | Tried in order |
| `ONLINE_LLM_TIMEOUT_SECONDS` | `60.0` | Per-provider timeout |

</details>

<details open>
<summary><b>Safety and graph</b></summary>

| Variable | Default | Description |
|---|---|---|
| `EMERGENCY_GUARDRAIL_ENABLED` | **`false`** | Master switch — **enable for real use** |
| `EMERGENCY_GUARDRAIL_FAST_PATH` | `true` | Skip LLM on CRITICAL emergencies |
| `EMERGENCY_GUARDRAIL_CONFIG_PATH` | `app/guardrail_config.json` | Rule file (relative paths resolved from repo root) |
| `NEO4J_ENABLED` | `false` | Enable graph retrieval |
| `NEO4J_URI` / `NEO4J_USER` / `NEO4J_PASSWORD` | `bolt://localhost:7687` / `neo4j` / (required if enabled) | Use `bolt://neo4j:7687` inside Compose |
| `NEO4J_CONNECTION_TIMEOUT_SECONDS` / `NEO4J_MAX_CONNECTION_LIFETIME_SECONDS` / `NEO4J_MAX_CONNECTION_POOL_SIZE` | `5.0` / `3600` / `50` | Driver tuning |

</details>

---

## Getting Started (Backend, Web, and Native iOS)

### Part A — Backend Setup

#### Prerequisites
- Python **3.10** (Conda recommended)
- PostgreSQL **15+**
- [Ollama](https://ollama.com) (offline mode), *or* Gemini/Groq API keys (online mode)
- *(Optional)* Neo4j 5.x
- The [data assets](#data-assets) placed in `data/` and `indexes/`
- ~8 GB free RAM recommended (embeddings + cross-encoder + Whisper + PaddleOCR + a 7–8B local LLM)

#### 1. Install
```bash
git clone https://github.com/djcode0718/MediscanAI.git
cd MediscanAI

conda create -n med-env python=3.10 -y
conda activate med-env
pip install -r requirements.txt

cp .env.example .env      # then edit JWT_SECRET_KEY and the options you need
```

#### 2. Database
```bash
createdb mediscanai
alembic upgrade head
```

#### 3. Local LLM (offline mode)
```bash
ollama pull mistral           # default; llama3.1:8b is also evaluated
```

#### 4. (Optional) Knowledge graph
```bash
docker compose up -d neo4j
python scripts/neo4j/apply_schema.py
python scripts/neo4j/import_data.py
python scripts/neo4j/validate_data.py
# then in .env:  NEO4J_ENABLED=true  NEO4J_PASSWORD=<your password>
```

#### 5. Recommended `.env` for a safe local run
```ini
APP_ENV=development
JWT_SECRET_KEY=<generate-with-openssl-rand-hex-32>
LLM_MODE=offline
EMERGENCY_GUARDRAIL_ENABLED=true
NEO4J_ENABLED=false
```

#### 6. Run the Backend
```bash
# Localhost only (Web + iOS Simulator on the same Mac)
uvicorn backend.main:app --host 127.0.0.1 --port 8000 --reload

# LAN-accessible (required when connecting a physical iPhone over Wi-Fi)
uvicorn backend.main:app --host 0.0.0.0 --port 8000
```

Verify health and readiness:
```bash
curl http://127.0.0.1:8000/api/health
curl http://127.0.0.1:8000/api/ready
```

Interactive API docs at **http://127.0.0.1:8000/docs**.

> First start takes a moment: PaddleOCR, Faster-Whisper, the embedding model, FAISS indexes, BM25 indexes, and the cross-encoder are pre-warmed in strict order and a startup timing report is printed.

---

### Part B — Web Application Setup (React 19)

#### Prerequisites
- Node.js **18+**
- Running MediScanAI backend

#### Run

**One command** (checks Ollama and the model, validates the conda env, installs frontend deps, starts both backend and web servers, and streams logs):

```bash
chmod +x start.sh && ./start.sh
```

**Or manually:**

```bash
cd frontend
npm install
npm run dev
```

Open **http://localhost:5173**. To override the backend URL, set `VITE_API_BASE_URL` in `frontend/.env.local`. For production builds, run `npm run build` and serve `frontend/dist`.

---

### Part C — Native iOS Application Setup (SwiftUI)

#### Prerequisites
- macOS with **Xcode 16+** (targets **iOS 17.0+**, Swift 5, iPhone & iPad)
- Running MediScanAI FastAPI backend
- No Swift Package Manager or CocoaPods install needed — zero third-party dependencies.

#### Open & Run
1. Open `ios/MediScanAI/MediScanAI.xcodeproj` in Xcode.
2. Select the **`MediScanAI`** scheme.
3. Choose an iOS 17+ Simulator (e.g., `iPhone 16 Pro`) or a connected physical iPhone.

#### Backend Base URL: Simulator vs. Physical iPhone

The app stores its backend URL in `NetworkConfiguration` (`UserDefaults`) and provides an in-app **Server Configuration sheet** (`ServerConfigSheet`, opened via the connection status badge on Login, Home, or Profile) with URL validation and a live **Test Connection** check against `/api/health`.

- **iOS Simulator (same Mac as backend):** Set the Server URL to `http://127.0.0.1:8000` (or `http://localhost:8000`), since the Simulator shares the Mac's loopback interface.
- **Physical iPhone (same Wi-Fi network as Mac):**
  - **Never use `localhost` or `127.0.0.1`** — on a physical iPhone, `localhost` points to the **iPhone itself**, not your Mac.
  - Start the backend bound to `0.0.0.0`:
    ```bash
    uvicorn backend.main:app --host 0.0.0.0 --port 8000
    ```
  - Find your Mac's Wi-Fi IP (`ipconfig getifaddr en0`), enter `http://<YOUR_MAC_LAN_IP>:8000` in the iOS Server Configuration sheet, and tap **Test Connection**.
  - Ensure macOS Firewall permits local-network traffic on port `8000`.

#### Required Permissions (`ios/MediScanAI/MediScanAI/Info.plist`)
- `NSCameraUsageDescription` — Medicine packaging camera capture (`AVFoundation`).
- `NSMicrophoneUsageDescription` — Spoken symptom recording for Faster-Whisper transcription.
- `NSLocalNetworkUsageDescription` — Connecting to your Mac backend over local Wi-Fi.
- `NSAppTransportSecurity` -> `NSAllowsLocalNetworking = true` — Enables local LAN HTTP development connections while preserving ATS for internet traffic.

#### Signing & Building
- **Simulator:** Press **Cmd + R** in Xcode (no signing certificate needed).
- **Physical iPhone:** Select the `MediScanAI` target -> **Signing & Capabilities** -> enable **Automatically manage signing**, choose your own Apple Development Team, enable Developer Mode on your iPhone, and press **Cmd + R**.

---

## Docker Deployment

`docker-compose.yml` defines three services:

| Service | Image | Notes |
|---|---|---|
| `postgres` | `postgres:15-alpine` | Healthcheck, persistent volume `pgdata` |
| `neo4j` | `neo4j:5.26.0-community` | Optional; ports 7474/7687, volume `neo4jdata` |
| `backend` | built from `Dockerfile` (Python 3.10-slim + ffmpeg, OpenCV libs) | Runs as **non-root** `appuser`; reaches host Ollama via `host.docker.internal:11434` |

```bash
docker compose up --build -d
docker compose ps
curl http://localhost:8000/api/health
curl http://localhost:8000/api/ready
```

> The root Compose file contains **development-only credentials** (database password, JWT secret). Override them with environment variables or a secrets manager before any shared or public deployment. Compose does not include the frontend; run it with `npm run build` and serve `frontend/dist`, or `npm run dev`. For production deployment scripts (Caddy, Postgres backup/restore, `launchd` maintenance, and CI/CD runbooks), see `deployment/`.

---

## API Reference

Base URL `http://127.0.0.1:8000` (or `http://<YOUR_MAC_LAN_IP>:8000` from a physical iPhone) · all `/api/analyze`, `/api/transcribe`, and `/api/analyses*` routes require `Authorization: Bearer <token>`.

| Method | Path | Auth | Description |
|---|---|:---:|---|
| `GET` | `/` | No | Root ping |
| `GET` | `/api/health` | No | Liveness probe |
| `GET` | `/api/ready` | No | Readiness: DB, models loaded, `ocr_prewarmed`, Ollama (when offline), concurrency slots (`503` if not ready) |
| `POST` | `/api/auth/register` | No | Create account -> token (`201`) |
| `POST` | `/api/auth/login` | No | Login -> token (`200`, generic `401` on bad credentials) |
| `GET` | `/api/auth/me` | Yes | Current user profile |
| `POST` | `/api/analyze` | Yes | Multimodal analysis (`multipart/form-data`); persists record to PostgreSQL |
| `POST` | `/api/transcribe` | Yes | Dedicated Faster-Whisper STT transcription (`multipart/form-data`); **no RAG, LLM, or DB write** |
| `GET` | `/api/analyses?limit=20&offset=0` | Yes | Paginated history (`limit` 1–100) |
| `GET` | `/api/analyses/{id}` | Yes | Analysis detail (owner-only; `404` if missing or not owned) |
| `DELETE` | `/api/analyses/{id}` | Yes | Delete analysis (owner-only) |

### `POST /api/analyze`

Form fields (at least one of `text`, `image`, `audio`, or `client_ocr_text` is required):

| Field | Type | Default / Limits | Description |
|---|---|---|---|
| `text` | `string` | Optional, max `4000` chars | Patient symptom text |
| `image` | `file` | Optional, `.jpg/.jpeg/.png/.webp`, max `10 MB` | Medicine packaging image |
| `audio` | `file[]` | Optional, max `5` clips, `.wav/.mp3/.webm/.ogg/.m4a`, max `25 MB` each | Spoken symptom audio clips (Web flow) |
| `ocr_engine` | `string` | `"apple_vision"` (`"apple_vision"` or `"paddleocr"`) | Selects single-engine OCR execution path |
| `client_ocr_text` | `string` | Optional | On-device Apple Vision OCR text (ignored when `ocr_engine=paddleocr`) |
| `ocr_duration_ms` | `int` | Optional | On-device OCR duration in milliseconds for telemetry |

```bash
curl -X POST http://127.0.0.1:8000/api/analyze \
  -H "Authorization: Bearer $TOKEN" \
  -F "text=I have a dry cough and mild fever for two days" \
  -F "image=@strip.jpg" \
  -F "ocr_engine=paddleocr"
```

Response shape (abridged):

```jsonc
{
  "analysis_id": 42,
  "verdict": "Medicine — SUITABLE",
  "modality": "multimodal",
  "analysis_intent": "COMBINED",
  "card": {
    "user_text": "...",
    "ocr_text": "...",
    "llm_output": "Based on the information provided ... ### Suggested Alternatives ... ### Important Warning ...",
    "structured_report": { "medicine_name": "...", "suitability_state": "..." },
    "ocr_diagnostics": { "engine": "paddleocr", "location": "backend_server", "duration_ms": 812, "status": "SUCCESS" },
    "retrieved": { "diseases": [ ... ], "drugs": [ ... ], "drug_dict": [ ... ] }
  },
  "meta": {
    "ocr_status": "SUCCESS",          // SUCCESS | EMPTY | FAILED | SKIPPED
    "fast_path": false,
    "guardrail": { "is_emergency": false, "severity": null, "fired_rule_id": null }
  },
  "timings": {
    "whisper_ms": 0, "ocr_total_ms": 812,
    "retrieval_total_ms": 1230, "llm_total_ms": 9100,
    "db_persistence_ms": 8, "total_duration_ms": 11500
  }
}
```

### `POST /api/transcribe`

Accepts `multipart/form-data` with a single audio file in `file` or `audio` (`.wav`, `.mp3`, `.webm`, `.ogg`, `.m4a`, validated by magic bytes, max `25 MB`):

```bash
curl -X POST http://127.0.0.1:8000/api/transcribe \
  -H "Authorization: Bearer $TOKEN" \
  -F "file=@symptoms.m4a"
```

Returns exact JSON fields:

```json
{
  "text": "I have had a mild headache since yesterday morning.",
  "language": "en",
  "duration_ms": 3400,
  "inference_ms": 420
}
```

### Status Codes

| Status | Meaning |
|---|---|
| `400` | No input, invalid `ocr_engine`, text too long, too many clips, or invalid file / magic bytes |
| `401` / `403` | Missing/invalid token, or inactive account |
| `404` | Analysis record missing or not owned by user |
| `429` | Rate limit; see `Retry-After` |
| `503` | Startup incomplete, slots busy (`Retry-After: 5`), or LLM provider unavailable |
| `5xx` | Sanitized body containing an opaque `error_id` to match against server logs |

---

## Testing

### Verified Automated Integration Snapshot

The following results are **historical automated verification results** recorded on commit **`edbad6940085f30fb1b5a3da128914724e0fafdd`** (not a guarantee that future modifications pass without re-running the suites):

| Test Category | Result (Commit `edbad6940085f30fb1b5a3da128914724e0fafdd`) |
|---|---:|
| Backend `pytest` (complete suite, zero `--ignore` flags) | **524 / 524 passed** |
| iOS unit tests (`MediScanAITests`, Simulator) | **137 / 137 passed** |
| iOS UI tests (`MediScanAIUITests`, Simulator) | **17 / 17 passed** |
| Docker maintenance safety tests (`tests/unit/test_maintenance_safety.py`, included in backend suite) | **19 / 19 passed** |
| Generic iOS device build (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) | **Successful** |

> **Physical-Device Acceptance Status:** Manual physical-device acceptance testing on an iPhone (all 10 scenarios: microphone permission, recording/stopping, live Whisper transcription, transcript editing/insertion, typed + voice, voice + medicine image, typed + voice + medicine image, emergency warning from spoken symptoms, analysis result & history, and native share/export) **remains pending (`NOT TESTED`)**. Automated simulator and unit/UI suites do not substitute for physical-device verification.

### Backend Test Suites (`tests/`)

| Suite | Path | Scope |
|---|---|---|
| Unit | `tests/unit/` | Concurrency limiter, rate limiter, security & bounds, LLM reliability, graph retriever, pipeline-graph integration, sanitizer, trace capture, settings hygiene, retrieval evaluation, eval runner, and Docker maintenance safety |
| API | `tests/api/` | Auth, `/api/analyses` CRUD & ownership, `/api/transcribe` (including cancellation slot safety), `/api/analyze` (`apple_vision` & `paddleocr`), health & readiness |
| Evaluation | `tests/evaluation/` & `tests/rag_evaluation/` | Authorized judge, judge instrumentation & transports, hardened safety evaluator, context-budget tests |
| Database | `tests/database/` | SQLite (fast) and PostgreSQL layers |
| E2E smoke | `tests/test_e2e_smoke.py` | Full request lifecycle |
| Integration (real models) | `tests/integration/` | Real AI pipeline, emergency guardrail, multimodal emergency remediation |
| Component | `tests/test_*.py` | Embeddings, retriever, BM25 persistence, context-budget optimization, analysis quality, OCR, Whisper, LLM & providers, utils, pipeline, security, persistence |

```bash
# Full backend test suite (recommended OpenMP flags on Apple Silicon)
OMP_NUM_THREADS=1 TOKENIZERS_PARALLELISM=false pytest -v --tb=short

# Helper script options
./run_tests.sh                 # fast deterministic suite (unit + api + database + e2e)
./run_tests.sh --integration   # real-model integration tests (heavy)
./run_tests.sh --all           # everything
pytest tests/unit -v           # or run any module directly
```

The default test database is in-memory SQLite (`TEST_DATABASE_URL`), so the fast suite needs no running database service.

### Native iOS Test Suites (`ios/MediScanAI/`)

- **`MediScanAITests` (13 files, 137 unit tests):** `AnalysisResultViewTests`, `AudioRecordingServiceTests`, `AuthenticationTests`, `CameraServiceTests`, `DesignSystemTests`, `HomeNavigationTests`, `ImageProcessorTests`, `MediScanAITests`, `NetworkingTests`, `ScanViewModelTests`, `ServerConnectionTests`, `SymptomComposerViewModelTests`, `VisionOCRServiceTests`.
- **`MediScanAIUITests` (6 files, 17 UI tests):** `AuthenticationUITests`, `DesignSystemUITests`, `HomeNavigationUITests`, `MediScanAIUITests`, `ScanUITests`, `ServerConnectionUITests`.

```bash
# iOS unit tests (Simulator)
xcodebuild test \
  -project ios/MediScanAI/MediScanAI.xcodeproj \
  -scheme MediScanAI \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' \
  -only-testing:MediScanAITests

# iOS UI tests (Simulator)
xcodebuild test \
  -project ios/MediScanAI/MediScanAI.xcodeproj \
  -scheme MediScanAI \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' \
  -only-testing:MediScanAIUITests

# Unsigned generic iOS device compilation check
xcodebuild \
  -project ios/MediScanAI/MediScanAI.xcodeproj \
  -scheme MediScanAI \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

---

## Security and Privacy Model

| Concern | Approach |
|---|---|
| **Data locality** | Default `offline` mode keeps OCR, speech, retrieval, and generation on your machine. **Online mode sends the assembled prompt (symptoms, OCR text, evidence) to Google and/or Groq.** Treat it as an explicit, informed opt-in |
| **On-device iOS OCR** | With the default `Apple Vision` engine on iOS, OCR runs locally on-device rather than sending raw image pixels for backend OCR |
| **Data minimization** | Raw images and audio are processed from randomized temp files and **deleted** in `finally` blocks (both on the backend and in iOS `AudioRecordingService`); only the structured summary card, verdict headline, and timing metadata are stored |
| **Audit hygiene** | Audit events carry IDs, rule names, and durations, never raw text; sensitive keys are filtered on write |
| **Credentials & token storage** | `bcrypt` (12 rounds), constant-time verification, short-lived HS256 JWTs; **iOS stores JWTs in the encrypted Keychain** (`kSecAttrAccessibleAfterFirstUnlock`), while Web currently uses `localStorage` |
| **Upload attacks** | Extension + MIME + **magic-byte** checks, size caps, random filenames, 1 MB streaming writes on `/api/transcribe` |
| **Prompt injection** | Delimited untrusted inputs plus explicit anti-injection instructions |
| **Abuse and DoS** | Per-user rate limits (`/api/analyze`, `/api/transcribe`), bounded concurrency slots, bounded graph/LLM timeouts, 120s iOS recording cap |
| **Error leakage** | Opaque `error_id`; stack traces stay server-side |
| **CORS & ATS** | Wildcard CORS blocked when `APP_ENV=production`; iOS permits local HTTP only via `NSAllowsLocalNetworking` |
| **Secrets** | `.env` is git-ignored; provider keys never logged; iOS report exports never include tokens or credentials |

---

## Known Limitations and Honest Caveats

Calling these out openly is part of the project's evaluation culture.

| Area | Limitation |
|---|---|
| **Clinical validity** | Not clinically validated. Ground truth is *candidate* (audited, but not clinician-gold). Release remains gated on formal clinical sign-off |
| **Physical iPhone acceptance** | All 10 manual physical-device acceptance scenarios remain `NOT TESTED`; automated simulator/XCTest passes do not replace live-device validation |
| **iOS History tab** | Recent analyses (latest 3) are live on the Home tab; the dedicated paginated History archive tab (`HistoryPlaceholderView`) with search and deletion is planned for Phase 10 |
| **Guardrail default** | Backend guardrail ships **off** (`EMERGENCY_GUARDRAIL_ENABLED=false`). Rule-based triage covers 5 families only, so absence of a match is **not** evidence of safety. English only |
| **Retrieval ceiling** | Held-out strict Recall@5 is 0.56 (0.78 at active-substance level) on a **10-case** held-out split, so confidence intervals are wide. Known bounded router defects (e.g. `"oral"` collision) |
| **Graph value** | Neo4j augmentation shows no reliable aggregate gain and can dilute multi-hop answers, so it is optional |
| **Faithfulness** | Ragas faithfulness is ~0.58 (C.5) on free-text answers; the evaluator itself has documented bias and over-penalizes some abstentions and connective phrasing |
| **LLM variability** | `mistral` (default) vs `llama3.1:8b` (evaluated) trade completeness against groundedness and latency; outputs are non-deterministic across model versions |
| **Language** | English-centric corpora, SymSpell dictionary, Apple Vision `en-US`, and Whisper/OCR configuration |
| **Resource footprint** | Backend needs several GB of RAM; PaddleOCR + Whisper + cross-encoder + local LLM remain a server-class workload (the iOS client offloads only Apple Vision OCR on-device) |
| **Scaling** | Rate limiter and slot managers are **in-process**: correct for a single instance, not distributed (swap for Redis to scale out) |
| **Auth throttling** | `RATE_LIMIT_AUTH_PER_MINUTE` is defined but login/register are not yet rate-limited, so add this before exposing the API publicly |
| **Config hygiene** | `.env.example` lists `*` among CORS origins and sets `NEO4J_ENABLED=true`; root Compose embeds dev credentials; passwords require only 6 characters; Web JWT is kept in `localStorage`. Tighten all of these for production |
| **Logging** | Verbose `print` timing output is useful in development but should be moved to structured logging for production |

---

## Roadmap

### Completed Functionality
- [x] Shared FastAPI backend with JWT + bcrypt auth, PostgreSQL + Alembic migrations (`0001`–`0003`), rate limiting, bounded concurrency, magic-byte upload validation, health/readiness probes, and audit logging
- [x] Four-stage Hybrid RAG (FAISS + BM25 + RRF + Cross-Encoder), optional Neo4j graph retrieval, dual-mode LLM router (offline Ollama / online Gemini -> Groq), and deterministic emergency triage guardrail
- [x] Modality-aware `IMAGE_ONLY`, `SYMPTOM_ONLY`, and `COMBINED` routing, medicine extractor, structured clinical reports, and decoupled cancellation-safe `POST /api/transcribe` (Faster-Whisper)
- [x] **MediScanAI Web** (React 19 + Vite 8 + Tailwind CSS 4) with multimodal input, multi-clip browser voice recorder, verdict-colored cards, history drawer, and light/dark theme
- [x] **MediScanAI iOS** (Native SwiftUI, iOS 17+) with Keychain auth, live `AVFoundation` camera, `PhotosPicker`, on-device Apple Vision OCR + selectable PaddleOCR, unified voice/symptom/medicine composer, client-side typo-tolerant emergency banner, structured result view, native plain-text report export/share, and in-app Server Configuration
- [x] GitHub Actions CI/CD workflows, Docker/production maintenance scripts, and 524 backend + 154 iOS automated tests

### Pending Physical-Device Validation
- [ ] Complete all 10 manual physical-device acceptance scenarios on iPhone (microphone permission, live recording, end-to-end Whisper transcription, transcript editing/insertion, typed + voice, voice + medicine image, typed + voice + medicine image, spoken emergency warning, analysis result & history, native share/export)
- [ ] Capture and commit verified Web UI and physical-device iOS workflow screenshots

### Future Improvements
- [ ] Implement the full paginated iOS History archive tab with search filtering and deletion controls (Phase 10)
- [ ] Clinician review -> promote candidate judgments to gold; re-run held-out evaluation with a larger split
- [ ] Fix the remaining intent-router defects flagged in the D.2.c final audit
- [ ] Expand guardrail coverage (more red-flag families, multilingual triggers) and enable by default after clinical sign-off
- [ ] Wire `RATE_LIMIT_AUTH_PER_MINUTE` into `/api/auth/*` and move rate limiting / concurrency state to Redis for multi-instance deployments
- [ ] Structured backend logging, metrics, and tracing
- [ ] Publish data/index assets via GitHub Releases or Git LFS with checksums

---

## Disclaimer

**MediScanAI is built for educational, research, and informational purposes only.** It does not provide medical diagnosis, prescription validation, or treatment recommendations, and its outputs may be incomplete or wrong. Always consult a qualified doctor or pharmacist about health conditions and medications. If you or someone else may be having a medical emergency, **call your local emergency number immediately** (112 in India, 911 in the US).

---

## License, Contribution, and Author

### License
No `LICENSE` file is currently committed in this repository. All rights remain reserved by the author unless and until an explicit license file is added.

### Contributing
Bug reports, issues, and pull requests are welcome. Keep secrets, `.env` files, private LAN IP addresses, personal Apple Developer Team IDs, and local machine paths out of commits, and run the backend `pytest` suite and iOS `xcodebuild` test suites before submitting changes.

### Author
**Sreevedh Jella**
AI · Healthcare · Privacy-First Systems
GitHub: [@djcode0718](https://github.com/djcode0718)

<div align="center">

*Built with a belief that health AI should be grounded, auditable, and honest about what it doesn't know.*

</div>
