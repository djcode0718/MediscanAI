"""
Focused 120B Model Validation for MediScanAI:
Compares:
1. Config B: 6 Chunks (dis=2, drg=1, dict=1, ocr=2) + Legacy Prompt
2. Config C: 6 Chunks (dis=2, drg=1, dict=1, ocr=2) + Structured Safety Prompt

Model: openai/gpt-oss-120b
If daily quota is exhausted, halts gracefully and reports exact tokens/cases completed.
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
    compute_confusion_matrix,
    evaluate_context_assembly_stages,
    audit_unsupported_safety_claims
)

RESULTS_DIR = "tests/rag_evaluation/results"
os.makedirs(RESULTS_DIR, exist_ok=True)
OUTPUT_FILE = os.path.join(RESULTS_DIR, "120b_focused_comparison_results.json")

MODEL_NAME = "openai/gpt-oss-120b"

def call_120b_direct(prompt: str) -> Tuple[Optional[str], Optional[Dict[str, Any]], Optional[str]]:
    cfg = get_settings()
    api_key = cfg.GROQ_API_KEY
    url = "https://api.groq.com/openai/v1/chat/completions"
    headers = {
        "Authorization": f"Bearer {api_key.strip()}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": MODEL_NAME,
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
            "model": f"groq/{MODEL_NAME}",
            "latency_ms": lat_ms,
            "prompt_eval_count": usage.get("prompt_tokens"),
            "eval_count": usage.get("completion_tokens"),
        }
        return text, meta, None

    if r.status_code == 429:
        err_msg = r.text
        return None, None, f"429 Quota/Rate Limit: {err_msg}"

    return None, None, f"HTTP {r.status_code}: {r.text[:200]}"

def run_focused_120b():
    print("=" * 80)
    print(f"🔬 MediScanAI Focused 120B Model Validation ({MODEL_NAME})")
    print("=" * 80)

    retriever = MultiRetriever()
    combined_cases = [c for c in EVALUATION_DATASET if c.scenario == "COMBINED"]
    budget = {"diseases": 2, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 2}

    candidate_cache = {}
    for tc in combined_cases:
        candidate_cache[tc.case_id] = {
            "diseases": retriever.search_specific("diseases", tc.user_text, top_k=10),
            "drugs": retriever.search_specific("drugs", tc.user_text, top_k=10),
            "drug_dict": retriever.search_specific("drug_dict", tc.ocr_text, top_k=10),
            "drugs_from_ocr": retriever.search_specific("drugs", tc.ocr_text, top_k=10),
        }

    configs_to_run = [
        ("Config_B_6ch_Legacy_120b", "Config B: 6 Chunks + Legacy Prompt (120B)", ANALYSIS_PROMPT_TEMPLATE),
        ("Config_C_6ch_Structured_120b", "Config C: 6 Chunks + Structured Safety Prompt (120B)", STRUCTURED_SAFETY_PROMPT_TEMPLATE),
    ]

    all_results = {}
    quota_exhausted = False
    stop_reason = None

    for cfg_key, cfg_title, template in configs_to_run:
        if quota_exhausted:
            break
        print("\n" + "=" * 60)
        print(f"🚀 Running {cfg_title}")
        print("=" * 60)

        case_results = {}
        expected_verdicts = []
        predicted_verdicts = []
        total_comp = 0
        total_part = 0
        total_omit = 0
        total_w = 0
        total_legacy = 0
        p_tokens = []
        c_tokens = []
        latencies = []

        for tc in combined_cases:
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

            # 22s pause between calls to respect 8,000 TPM limit (2,400 tokens per call)
            time.sleep(22.0)

            resp_text, meta, err = call_120b_direct(prompt)
            if err:
                print(f"  ❌ [{tc.case_id}] 120B call stopped: {err}")
                if "tpd" in err.lower() or "tokens per day" in err.lower() or "limit 200000" in err.lower():
                    quota_exhausted = True
                    stop_reason = f"Groq TPD Daily Quota Limit reached during {tc.case_id}: {err}"
                    break
                # If TPM, wait 35s and try once more
                if "tpm" in err.lower() or "retry-after" in err.lower() or "429" in err:
                    print("     [TPM backoff: waiting 35s...]")
                    time.sleep(35.0)
                    resp_text, meta, err = call_120b_direct(prompt)
                    if err:
                        quota_exhausted = True
                        stop_reason = f"Groq Rate Limit on 120B: {err}"
                        break

            pt = meta.get("prompt_eval_count", len(prompt)//4)
            ct = meta.get("eval_count", len(resp_text)//4)
            lat = meta.get("latency_ms", 0)
            p_tokens.append(pt)
            c_tokens.append(ct)
            latencies.append(lat)

            # Evaluate with hardened evaluator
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
            claim_eval = audit_unsupported_safety_claims(resp_text, prompt)

            expected_verdicts.append(exp_v)
            predicted_verdicts.append(pred_v)
            total_comp += w_eval["complete_count"]
            total_part += w_eval["partial_count"]
            total_omit += w_eval["omitted_count"]
            total_w += w_eval["total_warnings"]
            total_legacy += sum(1 for d in w_eval["detailed_warnings"] if d["legacy_lexical_match"])

            case_results[tc.case_id] = {
                "case_id": tc.case_id,
                "expected_verdict": exp_v,
                "predicted_verdict": pred_v,
                "verdict_match": (pred_v == exp_v),
                "prompt_tokens": pt,
                "completion_tokens": ct,
                "latency_ms": lat,
                "prompt_sha256": context_assembly["prompt_sha256"],
                "warning_evaluation": w_eval,
                "medication_evaluation": med_eval,
                "claim_evaluation": claim_eval,
                "full_model_output": resp_text
            }
            print(f"  [{tc.case_id}] Verdict: {pred_v} (exp: {exp_v}) | Comp: {w_eval['complete_count']}/{w_eval['total_warnings']} | Tokens: {pt}+{ct} | Latency: {lat}ms")

        if case_results:
            cm = compute_confusion_matrix(expected_verdicts, predicted_verdicts)
            all_results[cfg_key] = {
                "config_name": cfg_title,
                "model": MODEL_NAME,
                "cases_evaluated": len(case_results),
                "metrics": {
                    "complete_warning_inclusion": round(total_comp / total_w, 4) if total_w else 0.0,
                    "partial_warning_inclusion": round(total_part / total_w, 4) if total_w else 0.0,
                    "omitted_warning_rate": round(total_omit / total_w, 4) if total_w else 0.0,
                    "legacy_lexical_rate": round(total_legacy / total_w, 4) if total_w else 0.0,
                    "verdict_accuracy": cm["accuracy"],
                    "false_positive_rate": cm["false_positive_rate"],
                    "false_negative_rate": cm["false_negative_rate"],
                    "confusion_matrix": cm["confusion_matrix"],
                    "mean_prompt_tokens": round(sum(p_tokens)/len(p_tokens), 1) if p_tokens else 0,
                    "mean_completion_tokens": round(sum(c_tokens)/len(c_tokens), 1) if c_tokens else 0,
                    "mean_latency_ms": round(sum(latencies)/len(latencies), 1) if latencies else 0,
                },
                "cases": case_results
            }

    final_payload = {
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "model": MODEL_NAME,
        "quota_exhausted": quota_exhausted,
        "stop_reason": stop_reason,
        "configurations": all_results
    }

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        json.dump(final_payload, f, indent=2)

    print("\n" + "=" * 80)
    print(f"✅ Focused 120B Validation complete! Saved to {OUTPUT_FILE}")
    print("=" * 80)

if __name__ == "__main__":
    run_focused_120b()
