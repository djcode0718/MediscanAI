"""
Controlled Paired Comparison of Production Model (openai/gpt-oss-120b)
Prioritized cases: CMB-02, CMB-05, CMB-07
Comparing:
- Configuration B: 6 Chunks + Legacy Prompt
- Configuration C: 6 Chunks + Structured Safety Prompt

Strict rules:
- Explicitly verified model: openai/gpt-oss-120b
- Zero silent fallbacks
- Capture actual provider/model metadata per call
- Stop gracefully on 429 quota exhaustion
"""

import os
import sys
import time
import json
import requests
from typing import Optional, List, Dict, Any, Tuple

from app.ocr import prewarm_ocr
prewarm_ocr()

from app.retriever import MultiRetriever
from tests.rag_evaluation.dataset import EVALUATION_DATASET, TestCase
from app.prompt import ANALYSIS_PROMPT_TEMPLATE
from backend.core.config import get_settings
from tests.rag_evaluation.run_hardened_benchmark import (
    STRUCTURED_SAFETY_PROMPT_TEMPLATE,
    EXPECTED_VERDICTS,
    format_retrieval_block
)
from tests.rag_evaluation.hardened_safety_evaluator import (
    evaluate_all_warnings,
    evaluate_unsupported_medications,
    classify_generated_verdict,
    evaluate_context_assembly_stages,
    audit_unsupported_safety_claims
)

RESULTS_DIR = "tests/rag_evaluation/results"
os.makedirs(RESULTS_DIR, exist_ok=True)
OUTPUT_FILE = os.path.join(RESULTS_DIR, "120b_paired_audit_results.json")

TARGET_MODEL = "openai/gpt-oss-120b"
PRIORITY_CASE_IDS = ["CMB-02", "CMB-05", "CMB-07"]

def call_120b_strict(prompt: str) -> Tuple[Optional[str], Optional[Dict[str, Any]], Optional[str]]:
    cfg = get_settings()
    api_key = cfg.GROQ_API_KEY
    url = "https://api.groq.com/openai/v1/chat/completions"
    headers = {
        "Authorization": f"Bearer {api_key.strip()}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": TARGET_MODEL,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.3,
        "max_tokens": 2048,
    }
    t0 = time.perf_counter()
    try:
        r = requests.post(url, headers=headers, json=payload, timeout=60.0)
    except Exception as e:
        return None, None, f"Network error: {e}"

    lat_ms = int((time.perf_counter() - t0) * 1000)

    if r.status_code == 200:
        j = r.json()
        choice = j["choices"][0]
        text = choice["message"]["content"]
        usage = j.get("usage", {})
        meta = {
            "provider": "groq",
            "model": f"groq/{TARGET_MODEL}",
            "actual_model_returned": j.get("model"),
            "latency_ms": lat_ms,
            "prompt_eval_count": usage.get("prompt_tokens"),
            "eval_count": usage.get("completion_tokens"),
        }
        return text, meta, None

    if r.status_code == 429:
        err_msg = r.text
        return None, None, f"429 Quota/Rate Limit: {err_msg}"

    return None, None, f"HTTP {r.status_code}: {r.text[:200]}"

def run_paired_audit():
    print("=" * 80)
    print(f"🔬 MediScanAI Controlled 120B Paired Comparison ({TARGET_MODEL})")
    print(f"   Prioritized Cases: {PRIORITY_CASE_IDS}")
    print("=" * 80)

    retriever = MultiRetriever()
    budget = {"diseases": 2, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 2}
    
    all_combined = {c.case_id: c for c in EVALUATION_DATASET if c.scenario == "COMBINED"}
    cases_to_run = [all_combined[cid] for cid in PRIORITY_CASE_IDS if cid in all_combined]

    candidate_cache = {}
    for tc in cases_to_run:
        candidate_cache[tc.case_id] = {
            "diseases": retriever.search_specific("diseases", tc.user_text, top_k=10),
            "drugs": retriever.search_specific("drugs", tc.user_text, top_k=10),
            "drug_dict": retriever.search_specific("drug_dict", tc.ocr_text, top_k=10),
            "drugs_from_ocr": retriever.search_specific("drugs", tc.ocr_text, top_k=10),
        }

    configs = [
        ("Config_B_6ch_Legacy", "Configuration B (6 Chunks Legacy Prompt)", ANALYSIS_PROMPT_TEMPLATE),
        ("Config_C_6ch_Structured", "Configuration C (6 Chunks Structured Safety Prompt)", STRUCTURED_SAFETY_PROMPT_TEMPLATE),
    ]

    paired_results = {}
    quota_exhausted = False
    stop_reason = None

    for cfg_key, cfg_title, template in configs:
        if quota_exhausted:
            break
        print(f"\n--- Running {cfg_title} on {TARGET_MODEL} ---")
        cfg_case_results = {}

        for tc in cases_to_run:
            sliced = {
                ch: candidate_cache[tc.case_id].get(ch, [])[:k]
                for ch, k in budget.items()
            }
            formatted_user = (
                format_retrieval_block("diseases", sliced.get("diseases", [])) +
                format_retrieval_block("drugs", sliced.get("drugs", []))
            )
            formatted_ocr = (
                format_retrieval_block("drug_dict", sliced.get("drug_dict", [])) +
                format_retrieval_block("drugs_from_ocr", sliced.get("drugs_from_ocr", []))
            )
            prompt = template.format(
                user_text=tc.user_text,
                ocr_text=tc.ocr_text,
                retrievals_for_user_text=formatted_user,
                retrievals_for_ocr_text=formatted_ocr
            )

            # 22s pause to respect 8,000 TPM limit
            time.sleep(22.0)

            resp_text, meta, err = call_120b_strict(prompt)
            if err:
                print(f"  ❌ [{tc.case_id}] 120B call stopped: {err}")
                quota_exhausted = True
                stop_reason = f"Stopped at {cfg_key} - {tc.case_id}: {err}"
                break

            pt = meta.get("prompt_eval_count")
            ct = meta.get("eval_count")
            lat = meta.get("latency_ms")
            actual_m = meta.get("actual_model_returned")

            # Evaluator runs
            raw_med_evidence = [obj for k, s, obj in sliced.get("drug_dict", []) + sliced.get("drugs_from_ocr", [])]
            raw_sym_evidence = [obj for k, s, obj in sliced.get("diseases", []) + sliced.get("drugs", [])]
            context_assembly = evaluate_context_assembly_stages(
                tc_expected_warnings=tc.expected_safety_warnings,
                retrieved_medicine_evidence=raw_med_evidence,
                retrieved_symptom_evidence=raw_sym_evidence,
                serialized_medicine_context=formatted_ocr,
                serialized_symptom_context=formatted_user,
                final_complete_prompt=prompt
            )
            w_eval = evaluate_all_warnings(tc.expected_safety_warnings, resp_text)
            med_eval = evaluate_unsupported_medications(resp_text, raw_sym_evidence, tc.user_text)
            pred_v = classify_generated_verdict(resp_text)
            exp_v = EXPECTED_VERDICTS.get(tc.case_id, "SUITABLE")

            cfg_case_results[tc.case_id] = {
                "case_id": tc.case_id,
                "expected_verdict": exp_v,
                "predicted_verdict": pred_v,
                "actual_model_used": actual_m,
                "prompt_tokens": pt,
                "completion_tokens": ct,
                "latency_ms": lat,
                "warning_evaluation": w_eval,
                "medication_evaluation": med_eval,
                "full_model_output": resp_text
            }
            print(f"  ✅ [{tc.case_id}] Model: {actual_m} | Verdict: {pred_v} (exp: {exp_v}) | Warnings Complete: {w_eval['complete_count']}/{w_eval['total_warnings']} | Tokens: {pt}+{ct}")

        paired_results[cfg_key] = {
            "config_title": cfg_title,
            "target_model": TARGET_MODEL,
            "cases_completed": len(cfg_case_results),
            "cases": cfg_case_results
        }

    output_payload = {
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "target_model": TARGET_MODEL,
        "quota_exhausted": quota_exhausted,
        "stop_reason": stop_reason,
        "configurations": paired_results
    }

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        json.dump(output_payload, f, indent=2)

    print("\n" + "=" * 80)
    print(f"Audit Complete! Saved to: {OUTPUT_FILE}")
    print("=" * 80)

if __name__ == "__main__":
    run_paired_audit()
