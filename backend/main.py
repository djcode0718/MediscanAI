# backend/main.py
import os
import shutil
import logging
import time
import asyncio
from typing import List, Optional, Dict, Any
from fastapi import FastAPI, File, UploadFile, Form, HTTPException, Depends, Request, status
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy.orm import Session

from backend.core.config import settings, get_settings
from backend.core.errors import global_exception_handler
from backend.core.middleware import CorrelationIdMiddleware
from backend.db.session import check_db_connection, get_db
from backend.models.user import User
from backend.models.analysis import Analysis
from backend.api.auth import router as auth_router
from backend.api.analyses import router as analyses_router
from backend.api.deps import get_current_active_user
from backend.core.upload_validator import (
    validate_image_file,
    validate_audio_file,
    validate_text_length,
    generate_safe_temp_path
)
from backend.core.rate_limiter import check_rate_limit
from backend.core.concurrency import slot_manager, AnalysisSlotManager
from backend.core.audit import record_audit_event
from app.core import Pipeline
from app.whisper import WhisperTranscriber
from app.llm import check_ollama_status, OllamaError
from app.llm_providers import OnlineProviderError

logger = logging.getLogger("mediscanai.api")

app = FastAPI(
    title=settings.APP_NAME,
    version="1.0.0",
    description="Privacy-First Multimodal AI Health Copilot API"
)

# Register global exception handler
app.add_exception_handler(Exception, global_exception_handler)

# Register Correlation / Request ID Middleware
app.add_middleware(CorrelationIdMiddleware)

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["X-Request-ID"],
)

# Include Routers
app.include_router(auth_router)
app.include_router(analyses_router)

# Global model instances loaded lazily or on startup
pipeline_instance: Optional[Pipeline] = None
transcriber_instance: Optional[WhisperTranscriber] = None
ocr_prewarmed: bool = False
startup_complete: bool = False
startup_failure_reason: Optional[str] = None


def get_pipeline() -> Pipeline:
    global pipeline_instance
    if pipeline_instance is None:
        try:
            print("🚀 Loading MediScanAI RAG Pipeline (FAISS + SentenceTransformers)...")
            pipeline_instance = Pipeline()
        except Exception as e:
            logger.error(f"Error loading Pipeline: {e}", exc_info=True)
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"retrieval pipeline failed to load: {e}"
            )
    return pipeline_instance


def get_transcriber() -> WhisperTranscriber:
    global transcriber_instance
    if transcriber_instance is None:
        try:
            print("🎙️ Loading Faster-Whisper Speech-to-Text Model...")
            transcriber_instance = WhisperTranscriber(model_size="base")
        except Exception as e:
            logger.error(f"Error loading Whisper: {e}", exc_info=True)
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"speech transcription model failed to load: {e}"
            )
    return transcriber_instance


@app.on_event("startup")
async def startup_event():
    global pipeline_instance, transcriber_instance, ocr_prewarmed, startup_complete, startup_failure_reason
    _t_startup = time.perf_counter()
    print("\n" + "=" * 60)
    print("[STARTUP] MediScanAI initialization beginning...")
    print("=" * 60)

    # 1. Verify PostgreSQL connectivity
    _t_db = time.perf_counter()
    db_healthy = check_db_connection()
    _db_s = time.perf_counter() - _t_db
    if db_healthy:
        print(f"[STARTUP] PostgreSQL connection: {_db_s:.2f}s ✅")
    else:
        print(f"[STARTUP] PostgreSQL connection: {_db_s:.2f}s ⚠️  (failed — will retry on request)")

    # 2. Mandatory: Initialize and Pre-warm PaddleOCR FIRST (Primes OpenMP context)
    _t_ocr = time.perf_counter()
    try:
        from app.ocr import prewarm_ocr
        prewarm_ocr()
        ocr_prewarmed = True
        print(f"[STARTUP] PaddleOCR pre-warm: {time.perf_counter()-_t_ocr:.2f}s ✅")
    except Exception as e:
        ocr_prewarmed = False
        startup_complete = False
        startup_failure_reason = f"PaddleOCR mandatory pre-warming failed: {e}"
        logger.critical(f"FATAL: PaddleOCR mandatory pre-warming failed: {e}", exc_info=True)
        print(f"[STARTUP] PaddleOCR pre-warm: {time.perf_counter()-_t_ocr:.2f}s ❌ (FATAL: {e})")
        # Abort startup to avoid native OpenMP crash and invalid readiness state
        return

    # 3. Pre-warm Whisper (STT) SECOND — only after PaddleOCR succeeds
    _t_whisper = time.perf_counter()
    try:
        get_transcriber()
        print(f"[STARTUP] Whisper model total: {time.perf_counter()-_t_whisper:.2f}s ✅")
    except Exception as e:
        startup_complete = False
        startup_failure_reason = f"Whisper speech model failed to load: {e}"
        logger.critical(f"FATAL: Whisper initialization failed: {e}", exc_info=True)
        print(f"[STARTUP] Whisper model: {time.perf_counter()-_t_whisper:.2f}s ❌ (FATAL: {e})")
        return

    # 4. Pre-warm Pipeline (embedding model + FAISS + BM25 + CrossEncoder)
    _t_pipeline = time.perf_counter()
    try:
        get_pipeline()
        print(f"[STARTUP] RAG pipeline total: {time.perf_counter()-_t_pipeline:.2f}s ✅")
    except Exception as e:
        startup_complete = False
        startup_failure_reason = f"RAG pipeline failed to load: {e}"
        logger.critical(f"FATAL: RAG pipeline initialization failed: {e}", exc_info=True)
        print(f"[STARTUP] RAG pipeline: {time.perf_counter()-_t_pipeline:.2f}s ❌ (FATAL: {e})")
        return

    # 5. Check Emergency Guardrail status
    if settings.EMERGENCY_GUARDRAIL_ENABLED:
        print(f"[STARTUP] Emergency Triage Guardrail: ENABLED (Fast-path: {settings.EMERGENCY_GUARDRAIL_FAST_PATH}) 🚨")
    else:
        print("[STARTUP] Emergency Triage Guardrail: DISABLED (baseline mode) 🛡️")

    startup_complete = True
    startup_failure_reason = None
    _total_s = time.perf_counter() - _t_startup
    print("[STARTUP] " + "-" * 50)
    print(f"[STARTUP] Total initialization: {_total_s:.2f}s ✅")
    print("=" * 60 + "\n")


@app.get("/")
def read_root():
    """Basic root health ping."""
    return {
        "status": "running",
        "app": settings.APP_NAME,
        "environment": settings.APP_ENV,
        "message": "MediScanAI FastAPI backend is active."
    }


@app.get("/api/health")
def health_check():
    """
    Liveness probe: answers whether the application process is alive and responsive.
    Always returns fast without executing heavy downstream queries.
    """
    return {
        "status": "alive",
        "app": settings.APP_NAME,
        "environment": settings.APP_ENV,
        "timestamp": time.time()
    }


@app.get("/api/ready")
def readiness_check():
    """
    Readiness probe: answers whether this instance is capable of serving analysis requests.
    Checks PostgreSQL connectivity, model load status, PaddleOCR pre-warming, and LLM availability.
    When LLM_MODE is 'online', local Ollama is not required.
    """
    db_ok = check_db_connection()
    models_ready = (
        startup_complete
        and ocr_prewarmed
        and pipeline_instance is not None
        and transcriber_instance is not None
    )

    is_online_llm = (settings.LLM_MODE == "online")
    if is_online_llm:
        ollama_ok = True
        ollama_status_str = "not_required"
    else:
        ollama_ok = check_ollama_status()
        ollama_status_str = "available" if ollama_ok else "unavailable"

    is_ready = db_ok and models_ready and ollama_ok
    status_code = status.HTTP_200_OK if is_ready else status.HTTP_503_SERVICE_UNAVAILABLE

    response_payload = {
        "status": "ready" if is_ready else "not_ready",
        "app": settings.APP_NAME,
        "environment": settings.APP_ENV,
        "components": {
            "database": "connected" if db_ok else "disconnected",
            "models_loaded": "ready" if models_ready else "not_loaded",
            "ocr_prewarmed": "ready" if ocr_prewarmed else "failed_or_pending",
            "ollama_service": ollama_status_str
        },
        "concurrency": {
            "active_slots": slot_manager.active_slots,
            "max_concurrent": slot_manager.max_concurrent
        }
    }
    if startup_failure_reason:
        response_payload["startup_error"] = startup_failure_reason

    if not is_ready:
        raise HTTPException(
            status_code=status_code,
            detail=response_payload
        )

    return response_payload


@app.post("/api/analyze")
async def analyze(
    request: Request,
    text: Optional[str] = Form(None),
    image: Optional[UploadFile] = File(None),
    audio: Optional[List[UploadFile]] = File(None),
    ocr_engine: Optional[str] = Form("apple_vision"),
    client_ocr_text: Optional[str] = Form(None),
    ocr_duration_ms: Optional[int] = Form(None),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_active_user)
):
    """
    Protected, Rate-Limited, Concurrency-Controlled Multimodal Analysis Endpoint.
    LLM provider is determined by LLM_MODE in server config (.env), not by the client.
    """
    # 0. Startup & Pre-Warm Verification: Do not accept analysis requests if startup failed or pre-warm not complete
    if not (ocr_prewarmed and startup_complete):
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"MediScanAI is still initializing or encountered a startup error: {startup_failure_reason or 'Required ML components not ready.'}"
        )

    # Read server-configured LLM mode (set via LLM_MODE in .env)
    llm_mode = getattr(settings, "LLM_MODE", None) or get_settings().LLM_MODE

    # 1. Rate Limiting Check (Request frequency)
    rate_key = f"user:{current_user.id}"
    is_allowed, retry_after = check_rate_limit(rate_key, settings.RATE_LIMIT_ANALYZE_PER_MINUTE, window_seconds=60)
    if not is_allowed:
        record_audit_event(
            event_type="RATE_LIMIT_EXCEEDED",
            user_id=current_user.id,
            ip_address=request.client.host if request.client else None,
            user_agent=request.headers.get("user-agent"),
            metadata={"endpoint": "/api/analyze", "limit_per_min": settings.RATE_LIMIT_ANALYZE_PER_MINUTE},
            db=db
        )
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Rate limit exceeded. Please wait {retry_after} seconds before submitting another analysis.",
            headers={"Retry-After": str(retry_after)}
        )

    # 2. Input Bounds Validation
    validate_text_length(text)

    if ocr_engine and ocr_engine not in ("apple_vision", "paddleocr"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Unsupported ocr_engine '{ocr_engine}'. Allowed values are 'apple_vision' or 'paddleocr'."
        )

    if audio and len(audio) > settings.MAX_AUDIO_CLIPS_COUNT:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Maximum allowed audio clips count is {settings.MAX_AUDIO_CLIPS_COUNT}."
        )

    # 3. Concurrency Capacity Check (Simultaneous compute protection)
    if not slot_manager.try_acquire():
        record_audit_event(
            event_type="CONCURRENCY_LIMIT_EXCEEDED",
            user_id=current_user.id,
            ip_address=request.client.host if request.client else None,
            user_agent=request.headers.get("user-agent"),
            metadata={"endpoint": "/api/analyze", "max_concurrent": settings.MAX_CONCURRENT_ANALYSES},
            db=db
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="MediScanAI is currently processing maximum concurrent clinical analyses. Please try again shortly.",
            headers={"Retry-After": "5"}
        )

    temp_files = []
    combined_symptoms = text or ""
    temp_image_path = None
    start_time = time.perf_counter()
    stage_timings: Dict[str, int] = {}

    try:
        # 4. Process & Validate Voice Audio Clips (Non-blocking transcription)
        if audio and len(audio) > 0:
            t_whisper_start = time.perf_counter()
            transcriber = get_transcriber()
            transcriptions = []
            
            for index, clip in enumerate(audio):
                if not clip.filename:
                    continue
                
                # File signature & size validation
                validate_audio_file(clip)
                
                # Generate safe randomized temporary path
                suffix = os.path.splitext(clip.filename)[1] or ".wav"
                temp_audio_path = generate_safe_temp_path(suffix)
                temp_files.append(temp_audio_path)
                
                with open(temp_audio_path, "wb") as f_out:
                    shutil.copyfileobj(clip.file, f_out)
                
                # Non-blocking transcription offloaded to worker thread
                logger.info(f"Transcribing audio clip {index+1}/{len(audio)} in worker thread...")
                clip_text = await asyncio.to_thread(transcriber.transcribe_audio_file, temp_audio_path)
                if clip_text and not clip_text.startswith("Error:"):
                    transcriptions.append(clip_text)
            
            if transcriptions:
                voice_text = " ".join(transcriptions)
                if combined_symptoms:
                    combined_symptoms += f" (Spoken: {voice_text})"
                else:
                    combined_symptoms = voice_text
            
            stage_timings["whisper_ms"] = int((time.perf_counter() - t_whisper_start) * 1000)

        # 5. Process & Validate Medicine Image
        if image and image.filename:
            validate_image_file(image)
            suffix = os.path.splitext(image.filename)[1] or ".jpg"
            temp_image_path = generate_safe_temp_path(suffix)
            temp_files.append(temp_image_path)
            
            with open(temp_image_path, "wb") as f_out:
                shutil.copyfileobj(image.file, f_out)
            logger.info("Medicine image validated and prepared.")

        # 6. Validation: Ensure we have some text, image, or client OCR context
        clean_text = (text or "").strip()
        has_client_ocr = bool(client_ocr_text and client_ocr_text.strip())

        if not clean_text and not temp_image_path and not has_client_ocr and not combined_symptoms:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="At least symptom text, recorded audio, or a medicine image must be provided."
            )

        # Determine analysis intent and single-engine execution routing
        if temp_image_path or has_client_ocr:
            if not clean_text and not (audio and len(audio) > 0):
                analysis_intent = "IMAGE_ONLY"
                symptoms_input = ""
            else:
                analysis_intent = "COMBINED"
                symptoms_input = combined_symptoms
        else:
            analysis_intent = "SYMPTOM_ONLY"
            symptoms_input = combined_symptoms

        if ocr_engine == "apple_vision":
            ocr_text_override = client_ocr_text if has_client_ocr else None
            ocr_diag_engine = "apple_vision"
            ocr_diag_location = "on_device"
            ocr_diag_duration = ocr_duration_ms or 0
        else:
            # paddleocr requested: ignore client OCR text to enforce single backend engine execution
            ocr_text_override = None
            ocr_diag_engine = "paddleocr"
            ocr_diag_location = "backend_server"
            ocr_diag_duration = None

        # Determine modality
        has_text = bool(clean_text)
        has_image = bool(temp_image_path)
        has_audio = bool(audio and len(audio) > 0)
        modality_count = sum([has_text, has_image, has_audio])
        if modality_count > 1 or analysis_intent == "COMBINED":
            modality = "multimodal"
        elif has_image:
            modality = "image"
        elif has_audio:
            modality = "audio"
        else:
            modality = "text"

        # 7. Execute AI/RAG Pipeline Non-Blockingly
        pipeline = get_pipeline()
        request_id = getattr(request.state, "request_id", "unknown")
        logger.info(
            "Executing clinical pipeline for user ID %d [modality: %s] [intent: %s] "
            "[ocr_engine: %s] [llm_mode: %s] [request_id: %s] in worker thread...",
            current_user.id, modality, analysis_intent, ocr_diag_engine, llm_mode, request_id
        )

        t_rag_start = time.perf_counter()
        result = await asyncio.to_thread(
            pipeline.run,
            user_text=symptoms_input,
            image_path=temp_image_path,
            llm_mode=llm_mode,
            ocr_text_override=ocr_text_override,
            analysis_intent=analysis_intent
        )
        total_pipeline_ms = int((time.perf_counter() - t_rag_start) * 1000)

        # Merge fine-grained pipeline timings from core.py
        pipeline_inner = result.pop("pipeline_timings", {})
        stage_timings.update(pipeline_inner)

        if ocr_engine == "apple_vision":
            stage_timings["client_ocr_ms"] = ocr_duration_ms or 0
            stage_timings["ocr_total_ms"] = ocr_duration_ms or 0
        else:
            stage_timings["client_ocr_ms"] = 0
            stage_timings["backend_ocr_ms"] = stage_timings.get("ocr_total_ms", 0)

        # Non-confusing, non-overlapping telemetry breakdown
        retrieval_ms = (
            stage_timings.get("retrieval_diseases_ms", 0) +
            stage_timings.get("retrieval_drugs_ms", 0) +
            stage_timings.get("retrieval_drug_dict_ms", 0) +
            stage_timings.get("retrieval_drugs_from_ocr_ms", 0) +
            stage_timings.get("retrieval_graph_ms", 0)
        )
        stage_timings["retrieval_total_ms"] = retrieval_ms
        stage_timings["rag_pipeline_ms"] = retrieval_ms  # Pure retrieval phase
        stage_timings["llm_generation_ms"] = stage_timings.get("llm_total_ms", 0)
        stage_timings["pipeline_total_ms"] = total_pipeline_ms

        # Extract structured verdict headline
        structured_rep = result.get("structured_report") or result.get("card", {}).get("structured_report")
        verdict_headline = None
        if structured_rep:
            if analysis_intent == "SYMPTOM_ONLY":
                expl = structured_rep.get("suitability_explanation")
                if expl and len(expl) < 120:
                    verdict_headline = f"Symptom Assessment — {expl}"
                else:
                    verdict_headline = "Symptom Assessment — Clinical Evaluation"
            else:
                med_name = structured_rep.get("medicine_name") or "Medicine"
                s_state = structured_rep.get("suitability_state", "NOT_ASSESSED")
                if s_state == "NOT_ASSESSED":
                    verdict_headline = f"{med_name} — Personal suitability not assessed"
                else:
                    verdict_headline = f"{med_name} — {s_state}"

        if not verdict_headline:
            llm_out = result.get("card", {}).get("llm_output", "")
            if llm_out:
                lines = [line.strip() for line in llm_out.split("\n") if line.strip()]
                if lines:
                    verdict_headline = lines[0].replace("#", "").replace("*", "").strip()[:500]

        # Attach OCR diagnostics to summary card
        ocr_diagnostics = {
            "engine": ocr_diag_engine,
            "location": ocr_diag_location,
            "duration_ms": stage_timings.get("ocr_total_ms", ocr_diag_duration or 0),
            "status": result.get("meta", {}).get("ocr_status", "SUCCESS"),
            "fallback_occurred": result.get("meta", {}).get("ocr_status") == "FAILED"
        }
        if "card" in result:
            result["card"]["ocr_diagnostics"] = ocr_diagnostics
            result["card"]["timings"] = stage_timings
            if "structured_report" in result["card"] and result["card"]["structured_report"]:
                result["card"]["structured_report"]["ocr_diagnostics"] = ocr_diagnostics

        # 8. Persist Analysis Record (Data-Minimized)
        t_persist_start = time.perf_counter()
        duration_ms = int((time.perf_counter() - start_time) * 1000)
        stage_timings["total_duration_ms"] = duration_ms

        analysis = Analysis(
            user_id=current_user.id,
            modality=modality,
            status="completed",
            verdict=verdict_headline,
            summary_card=result.get("card", {}),
            processing_duration_ms=duration_ms
        )
        db.add(analysis)
        db.commit()
        db.refresh(analysis)
        stage_timings["db_persistence_ms"] = int((time.perf_counter() - t_persist_start) * 1000)

        # Attach persisted analysis_id, verdict and stage timings to API response
        result["analysis_id"] = analysis.id
        result["verdict"] = verdict_headline
        result["timings"] = stage_timings
        result["modality"] = modality
        result["analysis_intent"] = analysis_intent
        if "card" in result and isinstance(result["card"], dict):
            result["card"]["modality"] = modality
            result["card"]["analysis_intent"] = analysis_intent

        # 9. Record Operational Audit Event
        record_audit_event(
            event_type="ANALYSIS_CREATED",
            user_id=current_user.id,
            ip_address=request.client.host if request.client else None,
            user_agent=request.headers.get("user-agent"),
            metadata={
                "analysis_id": analysis.id,
                "modality": modality,
                "duration_ms": duration_ms,
                "timings": stage_timings
            },
            db=db
        )

        # 9b. Record Emergency Guardrail Event if triggered (Data-Minimized)
        guardrail_meta = result.get("meta", {}).get("guardrail")
        if guardrail_meta and guardrail_meta.get("is_emergency"):
            record_audit_event(
                event_type="EMERGENCY_GUARDRAIL_TRIGGERED",
                user_id=current_user.id,
                ip_address=request.client.host if request.client else None,
                user_agent=request.headers.get("user-agent"),
                metadata={
                    "analysis_id": analysis.id,
                    "rule_id": guardrail_meta.get("fired_rule_id"),
                    "category": guardrail_meta.get("category"),
                    "severity": guardrail_meta.get("severity"),
                    "fast_path": result.get("meta", {}).get("fast_path", False),
                    "duration_ms": duration_ms
                },
                db=db
            )

        # 9c. Record OCR Processing Failure if occurred (Data-Minimized)
        if result.get("meta", {}).get("ocr_status") == "FAILED":
            record_audit_event(
                event_type="OCR_PROCESSING_FAILED",
                user_id=current_user.id,
                ip_address=request.client.host if request.client else None,
                user_agent=request.headers.get("user-agent"),
                metadata={
                    "analysis_id": analysis.id,
                    "error_type": result.get("meta", {}).get("ocr_error_type", "UnknownError"),
                    "duration_ms": duration_ms
                },
                db=db
            )

        # --- Request-level timing summary ---
        _req_id = getattr(request.state, "request_id", "unknown")
        _provider = "Gemini/Groq" if llm_mode == "online" else "Ollama/Mistral"
        print("\n" + "=" * 60)
        print(f"[TIMING] Request ID: {_req_id}")
        print(f"[TIMING] Analysis ID: {analysis.id}  Modality: {modality}  LLM: {_provider}")
        if "whisper_ms" in stage_timings:
            print(f"[TIMING]   Whisper STT:              {stage_timings['whisper_ms']}ms")
        if "ocr_total_ms" in stage_timings:
            print(f"[TIMING]   OCR total (init+infer):   {stage_timings['ocr_total_ms']}ms")
        print(f"[TIMING]   Retrieval diseases:         {stage_timings.get('retrieval_diseases_ms', 0)}ms")
        print(f"[TIMING]   Retrieval drugs (symptoms): {stage_timings.get('retrieval_drugs_ms', 0)}ms")
        if "retrieval_drug_dict_ms" in stage_timings:
            print(f"[TIMING]   Retrieval drug_dict (OCR):  {stage_timings['retrieval_drug_dict_ms']}ms")
        if "retrieval_drugs_from_ocr_ms" in stage_timings:
            print(f"[TIMING]   Retrieval drugs (OCR):      {stage_timings['retrieval_drugs_from_ocr_ms']}ms")
        print(f"[TIMING]   Prompt assembly:             {stage_timings.get('prompt_assembly_ms', 0)}ms")
        print(f"[TIMING]   LLM (Ollama/Mistral):        {stage_timings.get('llm_total_ms', 0)}ms")
        print(f"[TIMING]   DB persistence:              {stage_timings.get('db_persistence_ms', 0)}ms")
        print(f"[TIMING]   " + "-" * 40)
        print(f"[TIMING]   Total request:              {duration_ms}ms  ({duration_ms/1000:.2f}s)")
        print("=" * 60 + "\n")

        logger.info(
            f"ANALYSIS_COMPLETED: id={analysis.id} modality={modality} "
            f"total_ms={duration_ms} request_id={_req_id} stages={stage_timings}"
        )

        return result

    except HTTPException:
        raise
    except OllamaError as oe:
        logger.error(f"Ollama failure during analysis: {oe.message}")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Clinical AI inference service is temporarily unavailable. Please try again shortly."
        )
    except OnlineProviderError as ope:
        logger.error("Online provider failure during analysis: %s", ope.message)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"Online AI service error: {ope.message}"
        )
    except Exception as e:
        logger.error(f"Error in analysis pipeline execution: {e}", exc_info=True)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to complete clinical analysis. Please try again later."
        )

    finally:
        # Guaranteed release of concurrency slot
        slot_manager.release()

        # Guaranteed cleanup of all temporary files
        for path in temp_files:
            if os.path.exists(path):
                try:
                    os.remove(path)
                except Exception as ex:
                    logger.warning(f"Failed to remove temp file {path}: {ex}")


# Dedicated concurrency limiter for audio transcription workloads
transcribe_slot_manager = AnalysisSlotManager(max_concurrent=settings.MAX_CONCURRENT_TRANSCRIBES)


@app.post("/api/transcribe")
async def transcribe_audio(
    request: Request,
    file: Optional[UploadFile] = File(None),
    audio: Optional[UploadFile] = File(None),
    current_user: User = Depends(get_current_active_user),
    db: Session = Depends(get_db)
):
    """
    Dedicated endpoint for audio transcription using process-wide Faster-Whisper singleton.
    Accepts an audio file (e.g. m4a, wav, mp3, ogg, webm), runs non-blocking STT inference,
    and returns transcript text with duration, language, and inference latency metadata.

    Strict boundary: Performs transcription ONLY. No RAG retrieval, no LLM inference,
    and no database analysis record creation.
    """
    upload_file = file or audio
    if not upload_file or not upload_file.filename:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Audio file is required for transcription."
        )

    # 1. Rate Limiting Check
    rate_key = f"transcribe:{current_user.id}"
    is_allowed, retry_after = check_rate_limit(
        rate_key,
        settings.RATE_LIMIT_TRANSCRIBE_PER_MINUTE,
        window_seconds=60
    )
    if not is_allowed:
        record_audit_event(
            event_type="RATE_LIMIT_EXCEEDED",
            user_id=current_user.id,
            ip_address=request.client.host if request.client else None,
            user_agent=request.headers.get("user-agent"),
            metadata={"endpoint": "/api/transcribe", "limit_per_min": settings.RATE_LIMIT_TRANSCRIBE_PER_MINUTE},
            db=db
        )
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Rate limit exceeded. Please wait {retry_after} seconds before submitting another transcription.",
            headers={"Retry-After": str(retry_after)}
        )

    # 2. File Signature & Size Validation
    validate_audio_file(upload_file)

    # 3. Concurrency Protection
    if not transcribe_slot_manager.try_acquire():
        record_audit_event(
            event_type="CONCURRENCY_LIMIT_EXCEEDED",
            user_id=current_user.id,
            ip_address=request.client.host if request.client else None,
            user_agent=request.headers.get("user-agent"),
            metadata={"endpoint": "/api/transcribe", "max_concurrent": settings.MAX_CONCURRENT_TRANSCRIBES},
            db=db
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="MediScanAI is currently processing maximum concurrent audio transcriptions. Please try again shortly.",
            headers={"Retry-After": "5"}
        )

    temp_audio_path = None
    slot_acquired = True
    thread_dispatched = False

    try:
        suffix = os.path.splitext(upload_file.filename)[1].lower() or ".m4a"
        temp_audio_path = generate_safe_temp_path(suffix)

        # Bounded streaming write in 1MB chunks to avoid memory spikes
        chunk_size = 1024 * 1024
        with open(temp_audio_path, "wb") as f_out:
            while True:
                chunk = await upload_file.read(chunk_size)
                if not chunk:
                    break
                f_out.write(chunk)

        transcriber = get_transcriber()

        def _worker_transcribe_and_cleanup(audio_path: str):
            """
            Worker-thread execution wrapper that guarantees the concurrency slot
            and temporary file are retained until inference actually finishes,
            preventing premature slot release or file deletion upon asyncio task cancellation.
            """
            try:
                return transcriber.transcribe_with_meta(audio_path)
            finally:
                transcribe_slot_manager.release()
                if audio_path and os.path.exists(audio_path):
                    try:
                        os.remove(audio_path)
                    except Exception as ex:
                        logger.warning(f"Failed to remove temp audio file {audio_path}: {ex}")

        thread_dispatched = True
        result = await asyncio.to_thread(_worker_transcribe_and_cleanup, temp_audio_path)

        return {
            "text": result.get("text", ""),
            "language": result.get("language", "en"),
            "duration_ms": result.get("duration_ms", 0),
            "inference_ms": result.get("inference_ms", 0)
        }

    except HTTPException:
        raise
    except asyncio.CancelledError:
        logger.warning(
            "Transcription request task was cancelled (e.g. client disconnect/timeout). "
            "Worker thread will safely complete inference, release slot, and cleanup audio file."
        )
        raise
    except Exception as e:
        logger.error(f"Error in audio transcription execution: {e}", exc_info=True)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to transcribe audio. Please try again later."
        )

    finally:
        # If worker thread was NOT dispatched, outer coroutine handles slot and file cleanup
        if slot_acquired and not thread_dispatched:
            transcribe_slot_manager.release()
        if not thread_dispatched and temp_audio_path and os.path.exists(temp_audio_path):
            try:
                os.remove(temp_audio_path)
            except Exception as ex:
                logger.warning(f"Failed to remove temp audio file {temp_audio_path}: {ex}")


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("backend.main:app", host="127.0.0.1", port=8000, reload=True)
