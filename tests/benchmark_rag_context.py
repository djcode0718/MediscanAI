#!/usr/bin/env python3
"""
MediScanAI — RAG Context Budget Experiment & Retrieval Quality Evaluation
Comprehensive benchmark suite evaluating:
1. Scenario A: IMAGE_ONLY budgets (2, 3, 4, 5, 7, 10 chunks) & allocations
2. Scenario B: SYMPTOM_ONLY budgets (2, 3, 4, 5, 7, 10 chunks) & allocations
3. Scenario C: COMBINED budgets (4, 6, 8, 10, 12, 15, 20 chunks) & allocations
4. Section 11: Individual channel contribution, ablation analysis, per-channel K allocation, and marginal contribution.
5. End-to-end LLM quality evaluation, prompt token reduction, and latency profiling.
"""

import os
import sys
import time
import json
import copy
from typing import Dict, List, Any, Tuple
from collections import defaultdict

BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if BASE_DIR not in sys.path:
    sys.path.insert(0, BASE_DIR)
TESTS_DIR = os.path.abspath(os.path.dirname(__file__))
if TESTS_DIR not in sys.path:
    sys.path.insert(0, TESTS_DIR)

# 1. Mandatory runtime priming to avoid macOS OpenMP context collisions
from app.ocr import prewarm_ocr
prewarm_ocr()

from app.retriever import MultiRetriever, normalize_text
from app.medicine_extractor import extract_medicine_candidates
from app.prompt import ANALYSIS_PROMPT_TEMPLATE, IMAGE_ONLY_PROMPT_TEMPLATE
from app.llm import generate_with_mode
from tests.rag_evaluation.dataset import EVALUATION_DATASET, TestCase
from tests.rag_evaluation.retrieval_evaluator import (
    compute_retrieval_metrics_for_channel,
    calculate_duplicate_rate,
    evaluate_evidence_coverage
)
from tests.rag_evaluation.llm_evaluator import evaluate_llm_quality

RESULTS_DIR = "tests/rag_evaluation/results"
os.makedirs(RESULTS_DIR, exist_ok=True)
REPORT_FILE = os.path.join(RESULTS_DIR, "rag_context_benchmark_report.json")

def format_retrieval_block(channel: str, items: List[Tuple[str, float, dict]]) -> str:
    """Formats retrieved items for prompt injection."""
    if not items:
        return ""
    lines = [f"\n-- Retrieved from {channel.upper()} --"]
    for rank, (key, score, obj) in enumerate(items, 1):
        lines.append(f"* Result {rank}: {str(obj)} (Score: {score:.4f})")
    return "\n".join(lines) + "\n"

def count_approx_tokens(text: str) -> int:
    """Approximate token count (1 token ≈ 4 characters)."""
    return len(text) // 4

def run_experiment():
    print("=" * 80)
    print("🚀 MediScanAI RAG Context Budget Experiment & Retrieval Quality Evaluation")
    print(f"Timestamp: {time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime())}")
    print("=" * 80)

    # Initialize Retriever
    print("\n📦 Initializing MultiRetriever and loading indexed corpora...")
    retriever = MultiRetriever()
    print("✅ MultiRetriever ready.\n")

    # -------------------------------------------------------------------------
    # STEP 1: Pre-fetch and Cache Full Candidate Pools (Top 15 per channel)
    # -------------------------------------------------------------------------
    print("🔍 Pre-fetching and caching candidate pools for 30 evaluation test cases...")
    candidate_cache: Dict[str, Dict[str, List[Tuple[str, float, dict]]]] = {}

    for tc in EVALUATION_DATASET:
        candidate_cache[tc.case_id] = {}
        
        # Scenario A & C: OCR channels
        if tc.ocr_text:
            extracted_med = extract_medicine_candidates(tc.ocr_text)
            ocr_query = extracted_med.get("clean_query") or tc.ocr_text[:200]
            
            dd_results = retriever.search_specific("drug_dict", ocr_query, top_k=15)
            docr_results = retriever.search_specific("drugs", ocr_query, top_k=15)
            
            candidate_cache[tc.case_id]["drug_dict"] = dd_results
            candidate_cache[tc.case_id]["drugs_from_ocr"] = docr_results

        # Scenario B & C: Symptom channels
        if tc.user_text:
            user_norm = normalize_text(tc.user_text)
            dis_results = retriever.search_specific("diseases", user_norm, top_k=15)
            sdrug_results = retriever.search_specific("drugs", user_norm, top_k=15)
            
            candidate_cache[tc.case_id]["diseases"] = dis_results
            candidate_cache[tc.case_id]["drugs"] = sdrug_results

    print(f"✅ Candidate pools cached for all {len(candidate_cache)} cases.\n")

    # -------------------------------------------------------------------------
    # STEP 2: Retrieval-Only Evaluation across All Budgets & Channel Allocations
    # -------------------------------------------------------------------------
    print("📊 Evaluating Retrieval-Only Quality across Experimental Budgets...")

    # Define Budgets & Allocations to evaluate
    budget_configs = {
        "IMAGE_ONLY": [
            {"total": 2, "allocation": {"drug_dict": 1, "drugs_from_ocr": 1}},
            {"total": 3, "allocation": {"drug_dict": 1, "drugs_from_ocr": 2}},
            {"total": 3, "allocation": {"drug_dict": 2, "drugs_from_ocr": 1}},
            {"total": 4, "allocation": {"drug_dict": 2, "drugs_from_ocr": 2}},
            {"total": 4, "allocation": {"drug_dict": 1, "drugs_from_ocr": 3}},
            {"total": 5, "allocation": {"drug_dict": 2, "drugs_from_ocr": 3}},
            {"total": 5, "allocation": {"drug_dict": 3, "drugs_from_ocr": 2}},
            {"total": 7, "allocation": {"drug_dict": 3, "drugs_from_ocr": 4}},
            {"total": 7, "allocation": {"drug_dict": 2, "drugs_from_ocr": 5}},
            {"total": 10, "allocation": {"drug_dict": 5, "drugs_from_ocr": 5}},  # Baseline
        ],
        "SYMPTOM_ONLY": [
            {"total": 2, "allocation": {"diseases": 1, "drugs": 1}},
            {"total": 3, "allocation": {"diseases": 2, "drugs": 1}},
            {"total": 3, "allocation": {"diseases": 1, "drugs": 2}},
            {"total": 4, "allocation": {"diseases": 2, "drugs": 2}},
            {"total": 4, "allocation": {"diseases": 3, "drugs": 1}},
            {"total": 5, "allocation": {"diseases": 3, "drugs": 2}},
            {"total": 5, "allocation": {"diseases": 2, "drugs": 3}},
            {"total": 7, "allocation": {"diseases": 4, "drugs": 3}},
            {"total": 10, "allocation": {"diseases": 5, "drugs": 5}},  # Baseline
        ],
        "COMBINED": [
            {"total": 4, "allocation": {"diseases": 1, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 1}},
            {"total": 6, "allocation": {"diseases": 2, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 2}},
            {"total": 6, "allocation": {"diseases": 1, "drugs": 2, "drug_dict": 1, "drugs_from_ocr": 2}},
            {"total": 8, "allocation": {"diseases": 2, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 2}},
            {"total": 10, "allocation": {"diseases": 3, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 3}},
            {"total": 12, "allocation": {"diseases": 3, "drugs": 3, "drug_dict": 3, "drugs_from_ocr": 3}},
            {"total": 15, "allocation": {"diseases": 4, "drugs": 4, "drug_dict": 3, "drugs_from_ocr": 4}},
            {"total": 20, "allocation": {"diseases": 5, "drugs": 5, "drug_dict": 5, "drugs_from_ocr": 5}},  # Baseline
        ]
    }

    retrieval_eval_results: Dict[str, List[Dict[str, Any]]] = defaultdict(list)

    for scenario, configs in budget_configs.items():
        cases = [c for c in EVALUATION_DATASET if c.scenario == scenario]
        print(f"\n--- Scenario: {scenario} ({len(cases)} cases) ---")
        
        for cfg in configs:
            total_b = cfg["total"]
            alloc = cfg["allocation"]
            alloc_label = "/".join(f"{ch}:{k}" for ch, k in alloc.items())
            
            precisions = []
            recalls = []
            mrrs = []
            ndcgs = []
            duplicate_rates = []
            evidence_coverages = []
            active_coverages = []
            strength_coverages = []

            for tc in cases:
                case_candidates = candidate_cache[tc.case_id]
                sliced_candidates: Dict[str, List[Tuple[str, float, dict]]] = {}
                
                for ch, k in alloc.items():
                    sliced_candidates[ch] = case_candidates.get(ch, [])[:k]

                # Compute per-channel retrieval metrics against ground truth
                tc_precisions = []
                tc_recalls = []
                tc_mrrs = []
                tc_ndcgs = []

                for ch, items in sliced_candidates.items():
                    gt_tokens = tc.relevance_ground_truth.get(ch, [])
                    m = compute_retrieval_metrics_for_channel(items, gt_tokens, k=len(items))
                    tc_precisions.append(m["precision_at_k"])
                    tc_recalls.append(m["recall_at_k"])
                    tc_mrrs.append(m["reciprocal_rank"])
                    tc_ndcgs.append(m["ndcg_at_k"])

                avg_prec = sum(tc_precisions) / len(tc_precisions) if tc_precisions else 0.0
                avg_rec = sum(tc_recalls) / len(tc_recalls) if tc_recalls else 0.0
                avg_mrr = max(tc_mrrs) if tc_mrrs else 0.0
                avg_ndcg = sum(tc_ndcgs) / len(tc_ndcgs) if tc_ndcgs else 0.0

                precisions.append(avg_prec)
                recalls.append(avg_rec)
                mrrs.append(avg_mrr)
                ndcgs.append(avg_ndcg)

                # Duplicates and Evidence Coverage
                dup_rate = calculate_duplicate_rate(sliced_candidates)
                duplicate_rates.append(dup_rate)

                cov = evaluate_evidence_coverage(
                    sliced_candidates,
                    tc.expected_active_ingredient,
                    tc.expected_brand,
                    tc.expected_strength,
                    tc.expected_clinical_entities
                )
                evidence_coverages.append(1.0 if cov["all_critical_covered"] else 0.0)
                active_coverages.append(1.0 if cov["active_covered"] else 0.0)
                strength_coverages.append(1.0 if cov["strength_covered"] else 0.0)

            mean_prec = round(sum(precisions) / len(precisions), 4)
            mean_rec = round(sum(recalls) / len(recalls), 4)
            mean_mrr = round(sum(mrrs) / len(mrrs), 4)
            mean_ndcg = round(sum(ndcgs) / len(ndcgs), 4)
            mean_dup = round(sum(duplicate_rates) / len(duplicate_rates), 4)
            mean_cov = round(sum(evidence_coverages) / len(evidence_coverages), 4)
            mean_act = round(sum(active_coverages) / len(active_coverages), 4)
            mean_str = round(sum(strength_coverages) / len(strength_coverages), 4)

            record = {
                "budget_total": total_b,
                "allocation": alloc,
                "allocation_label": alloc_label,
                "precision": mean_prec,
                "recall": mean_rec,
                "mrr": mean_mrr,
                "ndcg": mean_ndcg,
                "duplicate_rate": mean_dup,
                "evidence_coverage": mean_cov,
                "active_ingredient_coverage": mean_act,
                "strength_coverage": mean_str
            }
            retrieval_eval_results[scenario].append(record)
            print(f"  • Budget {total_b:2d} ({alloc_label:30s}) | Precision: {mean_prec:.3f} | Recall: {mean_rec:.3f} | MRR: {mean_mrr:.3f} | Coverage: {mean_cov*100:.1f}%")

    # -------------------------------------------------------------------------
    # STEP 3: Section 11 — Retrieval Channel Contribution & Ablation Analysis
    # -------------------------------------------------------------------------
    print("\n" + "=" * 80)
    print("🔬 SECTION 11 — RETRIEVAL CHANNEL CONTRIBUTION & ABLATION EXPERIMENTS")
    print("=" * 80)

    # 11.A & 11.B Channel Ablations on COMBINED Scenario
    combined_cases = [c for c in EVALUATION_DATASET if c.scenario == "COMBINED"]
    all_channels = ["diseases", "drugs", "drug_dict", "drugs_from_ocr"]
    
    ablation_experiments = {
        "Baseline (All 4 ON)": {"diseases": 5, "drugs": 5, "drug_dict": 5, "drugs_from_ocr": 5},
        "Ablation A (diseases OFF)": {"diseases": 0, "drugs": 5, "drug_dict": 5, "drugs_from_ocr": 5},
        "Ablation B (symptom drugs OFF)": {"diseases": 5, "drugs": 0, "drug_dict": 5, "drugs_from_ocr": 5},
        "Ablation C (drug_dict OFF)": {"diseases": 5, "drugs": 5, "drug_dict": 0, "drugs_from_ocr": 5},
        "Ablation D (drugs_from_ocr OFF)": {"diseases": 5, "drugs": 5, "drug_dict": 5, "drugs_from_ocr": 0},
    }

    ablation_results: List[Dict[str, Any]] = []

    print("\n--- Combined Scenario Channel Ablations (K=5 baseline) ---")
    for exp_name, alloc in ablation_experiments.items():
        coverages = []
        precisions = []
        recalls = []
        active_covs = []
        entity_covs = []

        for tc in combined_cases:
            case_candidates = candidate_cache[tc.case_id]
            sliced = {ch: case_candidates.get(ch, [])[:k] for ch, k in alloc.items() if k > 0}
            
            cov = evaluate_evidence_coverage(
                sliced,
                tc.expected_active_ingredient,
                tc.expected_brand,
                tc.expected_strength,
                tc.expected_clinical_entities
            )
            coverages.append(1.0 if cov["all_critical_covered"] else 0.0)
            active_covs.append(1.0 if cov["active_covered"] else 0.0)
            entity_covs.append(1.0 if cov["entity_covered"] else 0.0)

            # Precision/Recall across active channels
            prs, rcs = [], []
            for ch, items in sliced.items():
                gt_toks = tc.relevance_ground_truth.get(ch, [])
                m = compute_retrieval_metrics_for_channel(items, gt_toks, k=len(items))
                prs.append(m["precision_at_k"])
                rcs.append(m["recall_at_k"])
            precisions.append(sum(prs)/len(prs) if prs else 0.0)
            recalls.append(sum(rcs)/len(rcs) if rcs else 0.0)

        total_chunks = sum(alloc.values())
        res = {
            "experiment": exp_name,
            "active_channels": [ch for ch, k in alloc.items() if k > 0],
            "total_chunks": total_chunks,
            "overall_evidence_coverage": round(sum(coverages)/len(coverages), 4),
            "active_ingredient_coverage": round(sum(active_covs)/len(active_covs), 4),
            "clinical_entity_coverage": round(sum(entity_covs)/len(entity_covs), 4),
            "precision": round(sum(precisions)/len(precisions), 4),
            "recall": round(sum(recalls)/len(recalls), 4),
        }
        ablation_results.append(res)
        print(f"  • {exp_name:30s} | Chunks: {total_chunks:2d} | Coverage: {res['overall_evidence_coverage']*100:.1f}% | ActiveCov: {res['active_ingredient_coverage']*100:.1f}% | EntityCov: {res['clinical_entity_coverage']*100:.1f}%")

    # 11.C & 11.D Per-Channel Allocation & Marginal Contribution Analysis (K = 0, 1, 2, 3, 5, 8)
    print("\n--- Per-Channel Marginal Contribution Analysis (K = 0 to 8) ---")
    k_values = [0, 1, 2, 3, 5, 8]
    marginal_results: Dict[str, List[Dict[str, Any]]] = defaultdict(list)

    for ch in all_channels:
        # Determine relevant cases for this channel
        if ch in ("drug_dict", "drugs_from_ocr"):
            eval_cases = [c for c in EVALUATION_DATASET if c.ocr_text is not None]
        else:
            eval_cases = [c for c in EVALUATION_DATASET if c.user_text is not None]

        prev_coverage = 0.0
        for k in k_values:
            coverages = []
            precisions = []
            recalls = []

            for tc in eval_cases:
                items = candidate_cache[tc.case_id].get(ch, [])[:k]
                gt_toks = tc.relevance_ground_truth.get(ch, [])
                m = compute_retrieval_metrics_for_channel(items, gt_toks, k=k)
                precisions.append(m["precision_at_k"])
                recalls.append(m["recall_at_k"])

                if k > 0:
                    cov = evaluate_evidence_coverage(
                        {ch: items},
                        tc.expected_active_ingredient if ch in ("drug_dict", "drugs_from_ocr") else None,
                        tc.expected_brand if ch in ("drug_dict", "drugs_from_ocr") else None,
                        tc.expected_strength if ch in ("drug_dict", "drugs_from_ocr") else None,
                        tc.expected_clinical_entities
                    )
                    coverages.append(1.0 if (cov["active_covered"] or cov["entity_covered"]) else 0.0)
                else:
                    coverages.append(0.0)

            avg_cov = round(sum(coverages)/len(coverages), 4)
            avg_prec = round(sum(precisions)/len(precisions), 4)
            avg_rec = round(sum(recalls)/len(recalls), 4)
            marginal_gain = round(avg_cov - prev_coverage, 4) if k > 0 else 0.0
            prev_coverage = avg_cov

            marginal_results[ch].append({
                "k": k,
                "precision": avg_prec,
                "recall": avg_rec,
                "evidence_coverage": avg_cov,
                "marginal_gain": marginal_gain
            })
            print(f"  Channel: {ch:14s} | K={k:2d} | Coverage: {avg_cov*100:5.1f}% | Marginal Gain: {marginal_gain*100:+5.1f}% | Precision: {avg_prec:.3f}")

    # -------------------------------------------------------------------------
    # STEP 4: End-to-End LLM Output Quality Evaluation
    # -------------------------------------------------------------------------
    print("\n" + "=" * 80)
    print("🤖 STEP 4: END-TO-END LLM OUTPUT QUALITY EVALUATION (CONTROLLED PROMPTS)")
    print("=" * 80)

    # We select key comparative configurations per scenario to evaluate via online LLM:
    # 1. Baseline (maximum context)
    # 2. Recommended Candidate (optimal minimum)
    # 3. Sub-Minimal (under-allocated budget to detect failure modes)
    llm_test_matrix = {
        "IMAGE_ONLY": [
            {"label": "Baseline 10-chunk (5/5)", "total": 10, "allocation": {"drug_dict": 5, "drugs_from_ocr": 5}},
            {"label": "Candidate 4-chunk (2/2)", "total": 4, "allocation": {"drug_dict": 2, "drugs_from_ocr": 2}},
            {"label": "Candidate 3-chunk (1/2)", "total": 3, "allocation": {"drug_dict": 1, "drugs_from_ocr": 2}},
            {"label": "Sub-Minimal 2-chunk (1/1)", "total": 2, "allocation": {"drug_dict": 1, "drugs_from_ocr": 1}},
        ],
        "SYMPTOM_ONLY": [
            {"label": "Baseline 10-chunk (5/5)", "total": 10, "allocation": {"diseases": 5, "drugs": 5}},
            {"label": "Candidate 4-chunk (2/2)", "total": 4, "allocation": {"diseases": 2, "drugs": 2}},
            {"label": "Candidate 3-chunk (2/1)", "total": 3, "allocation": {"diseases": 2, "drugs": 1}},
            {"label": "Sub-Minimal 2-chunk (1/1)", "total": 2, "allocation": {"diseases": 1, "drugs": 1}},
        ],
        "COMBINED": [
            {"label": "Baseline 20-chunk (5/5/5/5)", "total": 20, "allocation": {"diseases": 5, "drugs": 5, "drug_dict": 5, "drugs_from_ocr": 5}},
            {"label": "Candidate 8-chunk (2/2/2/2)", "total": 8, "allocation": {"diseases": 2, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 2}},
            {"label": "Candidate 6-chunk (2/1/1/2)", "total": 6, "allocation": {"diseases": 2, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 2}},
            {"label": "Sub-Minimal 4-chunk (1/1/1/1)", "total": 4, "allocation": {"diseases": 1, "drugs": 1, "drug_dict": 1, "drugs_from_ocr": 1}},
        ]
    }

    llm_eval_results: Dict[str, List[Dict[str, Any]]] = defaultdict(list)

    # Evaluate 2 representative cases per scenario across all configurations
    sampled_cases_by_scenario = {
        "IMAGE_ONLY": [c for c in EVALUATION_DATASET if c.case_id in ("IMG-01", "IMG-04")],
        "SYMPTOM_ONLY": [c for c in EVALUATION_DATASET if c.case_id in ("SYM-01", "SYM-03")],
        "COMBINED": [c for c in EVALUATION_DATASET if c.case_id in ("CMB-01", "CMB-02")],
    }

    def generate_benchmark_llm(prompt: str, max_retries: int = 3) -> Tuple[str, int]:
        from app.llm_providers import call_groq_meta
        for attempt in range(max_retries):
            t_start = time.perf_counter()
            try:
                text, _ = call_groq_meta(prompt, "openai/gpt-oss-120b")
                ms = int((time.perf_counter() - t_start) * 1000)
                time.sleep(2.5)
                return text, ms
            except Exception as ex:
                if "429" in str(ex):
                    time.sleep(4.0)
                    continue
                try:
                    text = generate_with_mode(prompt, llm_mode="online")
                    ms = int((time.perf_counter() - t_start) * 1000)
                    time.sleep(2.5)
                    return text, ms
                except Exception:
                    time.sleep(3.0)
        return ("Analysis unavailable due to upstream service limitation.", 0)

    for scenario, configs in llm_test_matrix.items():
        sample_cases = sampled_cases_by_scenario[scenario]
        print(f"\n--- LLM Inference: {scenario} ({len(sample_cases)} benchmark cases) ---")

        for cfg in configs:
            label = cfg["label"]
            alloc = cfg["allocation"]
            total_b = cfg["total"]

            overall_scores = []
            active_accuracies = []
            indication_scores = []
            warning_scores = []
            suitability_accuracies = []
            prompt_tokens_list = []
            llm_latencies = []

            for tc in sample_cases:
                case_candidates = candidate_cache[tc.case_id]
                sliced = {ch: case_candidates.get(ch, [])[:k] for ch, k in alloc.items() if k > 0}

                # Assemble Prompt
                formatted_ocr = ""
                formatted_user = ""
                if "drug_dict" in sliced or "drugs_from_ocr" in sliced:
                    formatted_ocr = (
                        format_retrieval_block("drug_dict", sliced.get("drug_dict", [])) +
                        format_retrieval_block("drugs_from_ocr", sliced.get("drugs_from_ocr", []))
                    )
                if "diseases" in sliced or "drugs" in sliced:
                    formatted_user = (
                        format_retrieval_block("diseases", sliced.get("diseases", [])) +
                        format_retrieval_block("drugs", sliced.get("drugs", []))
                    )

                if scenario == "IMAGE_ONLY":
                    prompt_str = IMAGE_ONLY_PROMPT_TEMPLATE.format(
                        ocr_text=tc.ocr_text or "",
                        retrievals_for_ocr_text=formatted_ocr
                    )
                else:
                    prompt_str = ANALYSIS_PROMPT_TEMPLATE.format(
                        user_text=tc.user_text or "",
                        ocr_text=tc.ocr_text or "No image provided.",
                        retrievals_for_user_text=formatted_user,
                        retrievals_for_ocr_text=formatted_ocr
                    )

                p_tokens = count_approx_tokens(prompt_str)
                prompt_tokens_list.append(p_tokens)

                # Generate via Online Provider with rate-limiting guard
                response_text, llm_ms = generate_benchmark_llm(prompt_str)
                llm_latencies.append(llm_ms)

                # Evaluate Quality
                q = evaluate_llm_quality(response_text, tc, formatted_ocr + formatted_user)
                overall_scores.append(q["overall_score"])
                active_accuracies.append(1.0 if q["active_correct"] else 0.0)
                indication_scores.append(q["indications_score"])
                warning_scores.append(q["warnings_score"])
                suitability_accuracies.append(1.0 if q["suitability_correct"] else 0.0)

            mean_overall = round(sum(overall_scores)/len(overall_scores), 4)
            mean_act = round(sum(active_accuracies)/len(active_accuracies), 4)
            mean_ind = round(sum(indication_scores)/len(indication_scores), 4)
            mean_warn = round(sum(warning_scores)/len(warning_scores), 4)
            mean_suit = round(sum(suitability_accuracies)/len(suitability_accuracies), 4)
            mean_tokens = int(sum(prompt_tokens_list)/len(prompt_tokens_list))
            mean_latency = int(sum(llm_latencies)/len(llm_latencies))

            summary = {
                "config_label": label,
                "total_budget": total_b,
                "allocation": alloc,
                "overall_quality_score": mean_overall,
                "active_id_accuracy": mean_act,
                "indications_score": mean_ind,
                "safety_warnings_score": mean_warn,
                "suitability_verdict_accuracy": mean_suit,
                "mean_prompt_tokens": mean_tokens,
                "mean_llm_latency_ms": mean_latency
            }
            llm_eval_results[scenario].append(summary)
            print(f"  • {label:28s} | Score: {mean_overall:.3f} | Prompt Tokens: {mean_tokens:4d} | Latency: {mean_latency:5d} ms | Suitability: {mean_suit*100:.0f}%")

    # -------------------------------------------------------------------------
    # STEP 5: Consolidate Final Benchmark Report
    # -------------------------------------------------------------------------
    full_report = {
        "metadata": {
            "title": "MediScanAI RAG Context Budget Experiment & Retrieval Quality Evaluation",
            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "dataset_cases_total": len(EVALUATION_DATASET),
            "scenario_counts": {
                "IMAGE_ONLY": len([c for c in EVALUATION_DATASET if c.scenario == "IMAGE_ONLY"]),
                "SYMPTOM_ONLY": len([c for c in EVALUATION_DATASET if c.scenario == "SYMPTOM_ONLY"]),
                "COMBINED": len([c for c in EVALUATION_DATASET if c.scenario == "COMBINED"]),
            },
            "llm_provider": "Gemini/Groq (online)",
            "neo4j_included": False,
        },
        "retrieval_budget_evaluations": retrieval_eval_results,
        "channel_ablation_evaluations": ablation_results,
        "per_channel_marginal_contributions": marginal_results,
        "llm_quality_evaluations": llm_eval_results,
    }

    with open(REPORT_FILE, "w", encoding="utf-8") as f:
        json.dump(full_report, f, indent=2)

    print("\n" + "=" * 80)
    print(f"✅ Benchmark Complete! Machine-readable report saved to:")
    print(f"   {REPORT_FILE}")
    print("=" * 80)

if __name__ == "__main__":
    run_experiment()
