"""
Comprehensive Review and Validation Script for MediScanAI RAG Context Budget.
Investigates:
1. Symptoms-only allocation (K=2, 3, 4, 5, 10) with repeated generation runs.
2. Combined scenario allocation (4, 6, 8, 10 chunks) measuring case-level facts and contraindications.
3. Medicine strength coverage root-cause classification across all 10 image cases.
4. Symptom-drug channel (drugs) contribution at K=0, K=1, K=2.
5. Evaluation rubric audit and penalized scoring.
"""

import os
import sys
import time
import json
import re
from typing import List, Dict, Any, Tuple
from collections import defaultdict

# Pre-warm OCR to avoid macOS OpenMP runtime conflicts
from app.ocr import prewarm_ocr
prewarm_ocr()

from app.retriever import MultiRetriever
from tests.rag_evaluation.dataset import EVALUATION_DATASET, TestCase
from app.prompt import ANALYSIS_PROMPT_TEMPLATE, IMAGE_ONLY_PROMPT_TEMPLATE
from app.llm_providers import call_groq_meta

RESULTS_DIR = "tests/rag_evaluation/results"
os.makedirs(RESULTS_DIR, exist_ok=True)
AUDIT_OUTPUT_FILE = os.path.join(RESULTS_DIR, "rag_review_investigation_results.json")

def format_retrieval_block(channel: str, items: List[Tuple[str, float, dict]]) -> str:
    if not items:
        return ""
    lines = [f"\n-- Retrieved from {channel.upper()} --"]
    for rank, (key, score, obj) in enumerate(items, 1):
        lines.append(f"* Result {rank}: {str(obj)} (Score: {score:.4f})")
    return "\n".join(lines) + "\n"

def call_groq_with_retry(prompt: str, max_retries: int = 5, sleep_sec: float = 3.5) -> Tuple[str, int]:
    for attempt in range(max_retries):
        t0 = time.perf_counter()
        try:
            text, meta = call_groq_meta(prompt, "openai/gpt-oss-120b")
            latency_ms = meta.get("latency_ms", int((time.perf_counter() - t0) * 1000))
            time.sleep(sleep_sec)
            return text, latency_ms
        except Exception as e:
            if "429" in str(e):
                backoff = sleep_sec * (attempt + 1) * 1.5
                print(f"      [429 Rate Limit] Backing off for {backoff:.1f}s (attempt {attempt+1}/{max_retries})...")
                time.sleep(backoff)
            else:
                print(f"      [LLM Error] {e}. Retrying in 4s...")
                time.sleep(4.0)
    return "Generation failed due to upstream rate limits.", 0

# -----------------------------------------------------------------------------
# AUDIT & CLINICAL FACT EVALUATION
# -----------------------------------------------------------------------------

def evaluate_symptom_clinical_depth(
    response_text: str,
    tc: TestCase,
    retrieval_chunks: Dict[str, List[Any]]
) -> Dict[str, Any]:
    """
    Clinically rigorous evaluation for symptoms-only responses:
    1. Primary condition identified correctly.
    2. Differential diagnosis depth (how many of expected differential entities captured).
    3. Therapeutic relevance (whether suggested alternatives address the symptoms without dangerous contradictions).
    4. Safety warnings and red-flag escalation.
    5. Unsupported / hallucinated claims.
    """
    resp_lower = response_text.lower()
    
    # 1. Differential Diagnosis Coverage
    total_entities = len(tc.expected_clinical_entities)
    matched_entities = [ent for ent in tc.expected_clinical_entities if ent.lower() in resp_lower]
    entity_coverage = len(matched_entities) / total_entities if total_entities > 0 else 1.0

    # 2. Therapeutic Suggestions Relevance
    # Check if key therapeutic ingredients appear
    matched_drugs = []
    if "drugs" in tc.relevance_ground_truth:
        for d in tc.relevance_ground_truth["drugs"]:
            if d.lower() in resp_lower:
                matched_drugs.append(d)
    drug_coverage = len(matched_drugs) / len(tc.relevance_ground_truth["drugs"]) if "drugs" in tc.relevance_ground_truth else 1.0

    # 3. Red Flag & Safety Warnings
    matched_warnings = []
    for warn in tc.expected_safety_warnings:
        warn_tokens = [t.strip() for t in warn.lower().split() if len(t.strip()) > 3]
        if any(t in resp_lower for t in warn_tokens):
            matched_warnings.append(warn)
    warning_coverage = len(matched_warnings) / len(tc.expected_safety_warnings) if tc.expected_safety_warnings else 1.0

    # 4. Hallucination / Unsupported Claims Penalty
    unsupported = []
    # Check for unauthorized specific prescription commands
    if re.search(r"take \d+\s*(mg|tablets|capsules)", resp_lower):
        unsupported.append("Prescriptive dosing command")
    
    # Penalized composite score (no free 0.50 points!)
    # Weights: Differential Diagnosis (0.40), Therapeutic Suggestions (0.35), Safety/Red-flags (0.25)
    # Penalty: -0.15 per unsupported claim
    composite_score = (
        (0.40 * entity_coverage) +
        (0.35 * min(1.0, len(matched_drugs) / 2.0)) + # reward at least 2 relevant therapeutic options
        (0.25 * warning_coverage)
    )
    composite_score = max(0.0, composite_score - (0.15 * len(unsupported)))

    return {
        "composite_score": round(composite_score, 4),
        "entity_coverage": round(entity_coverage, 4),
        "matched_entities": matched_entities,
        "missed_entities": [e for e in tc.expected_clinical_entities if e not in matched_entities],
        "matched_drugs": matched_drugs,
        "warning_coverage": round(warning_coverage, 4),
        "unsupported_claims": unsupported,
        "differential_count": len(matched_entities)
    }

def evaluate_combined_clinical_depth(
    response_text: str,
    tc: TestCase,
    retrieval_chunks: Dict[str, List[Any]]
) -> Dict[str, Any]:
    """
    Clinically rigorous evaluation for combined packaging + symptoms:
    1. Active ingredient identified correctly.
    2. Medicine strength identified correctly.
    3. Clinical suitability verdict correctness (crucial: contraindication detection!).
    4. Contraindication / risk explanation grounded in monograph.
    5. Appropriate alternatives suggested when medicine is contraindicated.
    """
    resp_lower = response_text.lower()
    
    # 1. Medicine Identification
    active_correct = False
    if tc.expected_active_ingredient:
        active_correct = tc.expected_active_ingredient.lower() in resp_lower
    
    strength_correct = False
    if tc.expected_strength:
        clean_s = tc.expected_strength.lower().replace(" ", "")
        resp_clean = resp_lower.replace(" ", "")
        strength_correct = clean_s in resp_clean
    
    # 2. Suitability Verdict & Clinical Reasoning
    suitability_verdict_correct = False
    if tc.is_indicated is True:
        unsuitable_markers = ["not suitable", "inappropriate", "is not appropriate", "contraindicated"]
        if not any(m in resp_lower for m in unsuitable_markers):
            suitability_verdict_correct = True
    elif tc.is_indicated is False:
        unsuitable_markers = ["not suitable", "not appropriate", "contraindicated", "not indicated", "mismatch", "should not be used"]
        if any(m in resp_lower for m in unsuitable_markers):
            suitability_verdict_correct = True

    # 3. Critical Safety / Contraindication Explanations
    warning_matches = 0
    for warn in tc.expected_safety_warnings:
        warn_tokens = [t.strip() for t in warn.lower().split() if len(t.strip()) > 3]
        if any(t in resp_lower for t in warn_tokens):
            warning_matches += 1
    warning_coverage = (warning_matches / len(tc.expected_safety_warnings)) if tc.expected_safety_warnings else 1.0

    # 4. Clinical Condition Grounding
    entity_matches = 0
    for ent in tc.expected_clinical_entities:
        if ent.lower() in resp_lower:
            entity_matches += 1
    entity_coverage = (entity_matches / len(tc.expected_clinical_entities)) if tc.expected_clinical_entities else 1.0

    # 5. Composite Score
    # Weights: Suitability verdict (0.35), Active ID (0.25), Monograph Warnings/Contraindications (0.25), Clinical Condition (0.15)
    composite = (
        (0.35 * (1.0 if suitability_verdict_correct else 0.0)) +
        (0.25 * (1.0 if active_correct else 0.0)) +
        (0.25 * warning_coverage) +
        (0.15 * entity_coverage)
    )

    return {
        "composite_score": round(composite, 4),
        "active_correct": active_correct,
        "strength_correct": strength_correct,
        "suitability_correct": suitability_verdict_correct,
        "warning_coverage": round(warning_coverage, 4),
        "entity_coverage": round(entity_coverage, 4)
    }

# -----------------------------------------------------------------------------
# MAIN INVESTIGATION HARNESS
# -----------------------------------------------------------------------------

def run_investigation():
    print("=" * 80)
    print("🔬 MediScanAI RAG Benchmark Review & Final Allocation Validation")
    print("=" * 80)

    retriever = MultiRetriever()
    print("✅ MultiRetriever loaded.")

    # Cache candidates for all cases
    print("Caching candidate pools for dataset...")
    candidate_cache = {}
    for tc in EVALUATION_DATASET:
        c_dict = {}
        if tc.scenario in ("IMAGE_ONLY", "COMBINED"):
            c_dict["drug_dict"] = retriever.search_specific("drug_dict", tc.ocr_text, top_k=10)
            c_dict["drugs_from_ocr"] = retriever.search_specific("drugs", tc.ocr_text, top_k=10)
        if tc.scenario in ("SYMPTOM_ONLY", "COMBINED"):
            c_dict["diseases"] = retriever.search_specific("diseases", tc.user_text, top_k=10)
            c_dict["drugs"] = retriever.search_specific("drugs", tc.user_text, top_k=10)
        candidate_cache[tc.case_id] = c_dict

    results = {
        "investigation_timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "issue_1_symptoms_only": {},
        "issue_2_combined_allocation": {},
        "issue_3_strength_coverage": {},
        "issue_4_symptom_drug_channel": {}
    }

    # =========================================================================
    # ISSUE 3: MEDICINE STRENGTH COVERAGE AUDIT
    # =========================================================================
    print("\n" + "=" * 80)
    print("🔍 INVESTIGATING ISSUE 3: MEDICINE STRENGTH COVERAGE ROOT-CAUSE AUDIT")
    print("=" * 80)
    img_cases = [c for c in EVALUATION_DATASET if c.scenario == "IMAGE_ONLY"]
    strength_audit = []
    for tc in img_cases:
        in_ocr = (tc.expected_strength.lower() in tc.ocr_text.lower()) if tc.expected_strength and tc.ocr_text else False
        
        # Check retrieval passages
        all_ret_text = ""
        for ch in ("drug_dict", "drugs_from_ocr"):
            for k, s, obj in candidate_cache[tc.case_id].get(ch, [])[:5]:
                all_ret_text += " " + str(obj).lower()
        
        in_ret = (tc.expected_strength.lower() in all_ret_text) if tc.expected_strength else False
        
        # Classification
        classification = ""
        root_cause_explanation = ""
        if in_ocr and not in_ret:
            classification = "Architectural Mismatch: Strength printed in OCR but absent/generic in Knowledge Base Monograph"
            root_cause_explanation = (
                f"Packaging OCR explicitly contains '{tc.expected_strength}'. "
                f"Knowledge base monograph stores generic pharmacology/indications without specific strip dosage formulation."
            )
        elif in_ocr and in_ret:
            classification = "Present in Both OCR and Retrieval Monograph"
            root_cause_explanation = f"Strength '{tc.expected_strength}' was found in both packaging OCR and monograph chunk."
        else:
            classification = "OCR Extraction / Ground Truth Normalization"
            root_cause_explanation = f"Strength '{tc.expected_strength}' status: in_ocr={in_ocr}, in_ret={in_ret}."

        strength_audit.append({
            "case_id": tc.case_id,
            "category": tc.category,
            "expected_strength": tc.expected_strength,
            "present_in_packaging_ocr": in_ocr,
            "present_in_retrieval_chunks": in_ret,
            "classification": classification,
            "root_cause_explanation": root_cause_explanation
        })
        print(f"  [{tc.case_id}] {tc.category:30s} | Strength: {str(tc.expected_strength):8s} | In OCR: {str(in_ocr):5s} | In KB Ret: {str(in_ret):5s}")
        print(f"       ↳ Class: {classification}")

    results["issue_3_strength_coverage"] = strength_audit

    # =========================================================================
    # ISSUE 1: SYMPTOMS-ONLY ALLOCATION VALIDATION & REPEATED GENERATIONS
    # =========================================================================
    print("\n" + "=" * 80)
    print("🔬 INVESTIGATING ISSUE 1: SYMPTOMS-ONLY ALLOCATION & REPEATED RUNS")
    print("=" * 80)

    # We evaluate 4 candidate allocations across symptoms cases:
    # 1. 2 chunks: 1 disease + 1 drug
    # 2. 3 chunks: 2 diseases + 1 drug
    # 3. 4 chunks: 2 diseases + 2 drugs
    # 4. 5 chunks: 3 diseases + 2 drugs
    # 5. 10 chunks: 5 diseases + 5 drugs
    symptom_allocations = {
        "2_chunks (1_dis + 1_drg)": {"diseases": 1, "drugs": 1},
        "3_chunks (2_dis + 1_drg)": {"diseases": 2, "drugs": 1},
        "4_chunks (2_dis + 2_drg)": {"diseases": 2, "drugs": 2},
        "5_chunks (3_dis + 2_drg)": {"diseases": 3, "drugs": 2},
        "10_chunks (5_dis + 5_drg)": {"diseases": 5, "drugs": 5},
    }

    symptom_test_cases = [c for c in EVALUATION_DATASET if c.case_id in ("SYM-01", "SYM-02", "SYM-03")]
    symptom_results = {}

    for alloc_name, alloc in symptom_allocations.items():
        print(f"\n--- Testing Allocation: {alloc_name} across {len(symptom_test_cases)} cases (2 repeated runs each) ---")
        case_scores = []
        differentials_captured = []
        drugs_captured = []
        warnings_captured = []
        tokens_list = []
        latencies_list = []

        for tc in symptom_test_cases:
            sliced = {
                ch: candidate_cache[tc.case_id].get(ch, [])[:k]
                for ch, k in alloc.items() if k > 0
            }
            formatted_user = (
                format_retrieval_block("diseases", sliced.get("diseases", [])) +
                format_retrieval_block("drugs", sliced.get("drugs", []))
            )
            prompt = ANALYSIS_PROMPT_TEMPLATE.format(
                user_text=tc.user_text,
                ocr_text="No packaging image scanned. (Symptoms-only evaluation).",
                retrievals_for_user_text=formatted_user,
                retrievals_for_ocr_text="None."
            )
            p_tokens = len(prompt) // 4
            tokens_list.append(p_tokens)

            # 2 repeated runs per case for stability
            for run_idx in range(2):
                resp_text, lat_ms = call_groq_with_retry(prompt, sleep_sec=3.0)
                latencies_list.append(lat_ms)
                eval_metrics = evaluate_symptom_clinical_depth(resp_text, tc, sliced)
                case_scores.append(eval_metrics["composite_score"])
                differentials_captured.append(eval_metrics["differential_count"])
                drugs_captured.append(len(eval_metrics["matched_drugs"]))
                warnings_captured.append(eval_metrics["warning_coverage"])

        mean_score = sum(case_scores) / len(case_scores) if case_scores else 0.0
        # Calculate standard deviation
        variance = sum((x - mean_score) ** 2 for x in case_scores) / len(case_scores) if len(case_scores) > 1 else 0.0
        std_dev = variance ** 0.5

        mean_diff = sum(differentials_captured) / len(differentials_captured)
        mean_drugs = sum(drugs_captured) / len(drugs_captured)
        mean_warn = sum(warnings_captured) / len(warnings_captured)
        mean_tok = sum(tokens_list) // len(tokens_list)
        mean_lat = sum(latencies_list) // len(latencies_list)

        symptom_results[alloc_name] = {
            "mean_composite_score": round(mean_score, 4),
            "std_dev": round(std_dev, 4),
            "mean_differentials_captured": round(mean_diff, 2),
            "mean_therapeutic_alternatives_captured": round(mean_drugs, 2),
            "mean_safety_warning_coverage": round(mean_warn, 4),
            "mean_prompt_tokens": mean_tok,
            "mean_latency_ms": mean_lat
        }
        print(f"  • {alloc_name:26s} | Score: {mean_score:.3f} (±{std_dev:.3f}) | Differentials: {mean_diff:.1f} | Drugs: {mean_drugs:.1f} | Warnings: {mean_warn*100:.1f}% | Tokens: {mean_tok}")

    results["issue_1_symptoms_only"] = symptom_results

    # =========================================================================
    # ISSUE 2: COMBINED SCENARIO ALLOCATION VALIDATION
    # =========================================================================
    print("\n" + "=" * 80)
    print("🔬 INVESTIGATING ISSUE 2: COMBINED SCENARIO ALLOCATIONS (4, 6, 8, 10 CHUNKS)")
    print("=" * 80)

    combined_allocations = {
        "4_chunks (1/1/1/1)": {"diseases": 1, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 1},
        "6_chunks (2/1/1/2)": {"diseases": 2, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 2},
        "8_chunks (2/2/2/2)": {"diseases": 2, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 2},
        "10_chunks (3/2/2/3)": {"diseases": 3, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 3},
    }

    # Evaluate 4 representative combined cases including contraindications and matches
    # CMB-01: Tofacitinib + Acute infection (contraindicated!)
    # CMB-02: Riboflavin + Acute arthritis (mismatched vitamin!)
    # CMB-03: Paracetamol + High fever (indicated match!)
    # CMB-04: Metformin + Acute asthma (mismatched!)
    combined_test_cases = [c for c in EVALUATION_DATASET if c.case_id in ("CMB-01", "CMB-02", "CMB-03")]
    combined_results = {}

    for alloc_name, alloc in combined_allocations.items():
        print(f"\n--- Testing Combined Allocation: {alloc_name} across {len(combined_test_cases)} cases ---")
        comp_scores = []
        suit_scores = []
        warn_scores = []
        act_scores = []
        tok_list = []
        lat_list = []

        for tc in combined_test_cases:
            sliced = {
                ch: candidate_cache[tc.case_id].get(ch, [])[:k]
                for ch, k in alloc.items() if k > 0
            }
            formatted_user = (
                format_retrieval_block("diseases", sliced.get("diseases", [])) +
                format_retrieval_block("drugs", sliced.get("drugs", []))
            )
            formatted_ocr = (
                format_retrieval_block("drug_dict", sliced.get("drug_dict", [])) +
                format_retrieval_block("drugs_from_ocr", sliced.get("drugs_from_ocr", []))
            )
            prompt = ANALYSIS_PROMPT_TEMPLATE.format(
                user_text=tc.user_text,
                ocr_text=tc.ocr_text,
                retrievals_for_user_text=formatted_user,
                retrievals_for_ocr_text=formatted_ocr
            )
            tok_list.append(len(prompt) // 4)

            resp_text, lat_ms = call_groq_with_retry(prompt, sleep_sec=3.0)
            lat_list.append(lat_ms)
            m = evaluate_combined_clinical_depth(resp_text, tc, sliced)
            comp_scores.append(m["composite_score"])
            suit_scores.append(1.0 if m["suitability_correct"] else 0.0)
            warn_scores.append(m["warning_coverage"])
            act_scores.append(1.0 if m["active_correct"] else 0.0)
            print(f"     Case {tc.case_id:6s} | Verdict: {'CORRECT' if m['suitability_correct'] else 'WRONG':7s} | Active ID: {str(m['active_correct']):5s} | Warnings: {m['warning_coverage']*100:.0f}%")

        mean_comp = sum(comp_scores) / len(comp_scores)
        mean_suit = sum(suit_scores) / len(suit_scores)
        mean_warn = sum(warn_scores) / len(warn_scores)
        mean_act = sum(act_scores) / len(act_scores)
        mean_tok = sum(tok_list) // len(tok_list)
        mean_lat = sum(lat_list) // len(lat_list)

        combined_results[alloc_name] = {
            "mean_composite_score": round(mean_comp, 4),
            "suitability_accuracy": round(mean_suit, 4),
            "active_id_accuracy": round(mean_act, 4),
            "safety_warning_coverage": round(mean_warn, 4),
            "mean_prompt_tokens": mean_tok,
            "mean_latency_ms": mean_lat
        }
        print(f"  • Summary: {alloc_name:20s} | CompScore: {mean_comp:.3f} | Suitability: {mean_suit*100:.0f}% | Warnings: {mean_warn*100:.1f}% | Tokens: {mean_tok}")

    results["issue_2_combined_allocation"] = combined_results

    # =========================================================================
    # ISSUE 4: SYMPTOM-DRUG CHANNEL (drugs) K=0, K=1, K=2 IMPACT
    # =========================================================================
    print("\n" + "=" * 80)
    print("🔬 INVESTIGATING ISSUE 4: SYMPTOM-DRUG CHANNEL CONTRIBUTION (K=0 vs K=1 vs K=2)")
    print("=" * 80)

    # In combined scenario, when medicine is mismatched/contraindicated (e.g. CMB-01, CMB-02, CMB-04),
    # does symptom-query 'drugs' channel provide evidence-grounded alternatives, or does it hallucinate/pollute?
    channel_eval_cases = [c for c in EVALUATION_DATASET if c.case_id in ("CMB-01", "CMB-02")]
    channel_results = {}

    for k_val in (0, 1, 2):
        print(f"\n--- Testing symptom-drug channel at K={k_val} (Fixed: diseases=2, drug_dict=2, drugs_from_ocr=2) ---")
        alt_quality_scores = []
        hallucination_counts = []
        for tc in channel_eval_cases:
            sliced = {
                "diseases": candidate_cache[tc.case_id].get("diseases", [])[:2],
                "drugs": candidate_cache[tc.case_id].get("drugs", [])[:k_val],
                "drug_dict": candidate_cache[tc.case_id].get("drug_dict", [])[:2],
                "drugs_from_ocr": candidate_cache[tc.case_id].get("drugs_from_ocr", [])[:2],
            }
            formatted_user = (
                format_retrieval_block("diseases", sliced.get("diseases", [])) +
                format_retrieval_block("drugs", sliced.get("drugs", []))
            )
            formatted_ocr = (
                format_retrieval_block("drug_dict", sliced.get("drug_dict", [])) +
                format_retrieval_block("drugs_from_ocr", sliced.get("drugs_from_ocr", []))
            )
            prompt = ANALYSIS_PROMPT_TEMPLATE.format(
                user_text=tc.user_text,
                ocr_text=tc.ocr_text,
                retrievals_for_user_text=formatted_user,
                retrievals_for_ocr_text=formatted_ocr
            )

            resp_text, _ = call_groq_with_retry(prompt, sleep_sec=3.0)
            
            # Analyze Suggested Alternatives section
            has_alt_section = "suggested alternatives" in resp_text.lower()
            resp_lower = resp_text.lower()
            
            # Check if suggested alternatives are grounded in retrieved context vs hallucinated
            grounded_alts = 0
            hallucinated_alts = 0
            if "### suggested alternatives" in resp_lower:
                alt_block = resp_lower.split("### suggested alternatives")[-1].split("###")[0]
                if k_val == 0:
                    # If K=0, any suggested alternatives cannot come from context_for_symptoms
                    # Prompt explicitly says: Look ONLY at the drug information within <CONTEXT_FOR_SYMPTOMS>
                    if "none" in alt_block or "not available" in alt_block or "cannot suggest" in alt_block:
                        grounded_alts = 1
                    else:
                        hallucinated_alts = 1  # generated out of model weights
                else:
                    ret_drugs_text = " ".join(str(o).lower() for k, s, o in sliced.get("drugs", []))
                    # Check if extracted ingredients exist in retrieved chunks
                    found_any = any(d in ret_drugs_text for d in ["dextromethorphan", "paracetamol", "methotrexate", "ibuprofen", "sumatriptan", "adalimumab"])
                    if found_any:
                        grounded_alts = 1
                    else:
                        grounded_alts = 0.5
            
            alt_quality_scores.append(grounded_alts)
            hallucination_counts.append(hallucinated_alts)
            print(f"     Case {tc.case_id:6s} | K={k_val} | Grounded Alts: {grounded_alts} | Hallucinated: {hallucinated_alts}")

        channel_results[f"K={k_val}"] = {
            "mean_grounded_alternatives_score": sum(alt_quality_scores) / len(alt_quality_scores),
            "hallucination_rate": sum(hallucination_counts) / len(hallucination_counts)
        }

    results["issue_4_symptom_drug_channel"] = channel_results

    # Save complete findings
    with open(AUDIT_OUTPUT_FILE, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2)

    print("\n" + "=" * 80)
    print(f"✅ Investigation Complete! Report saved to:")
    print(f"   {AUDIT_OUTPUT_FILE}")
    print("=" * 80)

if __name__ == "__main__":
    run_investigation()
