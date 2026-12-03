"""
Retrieval-only evaluation metrics and channel ablation engine for MediScanAI RAG.
Computes Recall@K, Precision@K, MRR, NDCG@K, duplicate passage rates,
and per-channel contributions.
"""

import math
from typing import List, Dict, Tuple, Any, Set, Optional
from collections import defaultdict

def is_item_relevant(item_obj: Any, relevant_tokens: List[str]) -> bool:
    """
    Checks whether a retrieved item matches the ground-truth relevance criteria.
    Looks across all textual values in item_obj (JSON/dict).
    """
    if not relevant_tokens:
        return False
    
    text_corpus = ""
    if isinstance(item_obj, dict):
        text_corpus = " ".join(str(v).lower() for v in item_obj.values())
    else:
        text_corpus = str(item_obj).lower()

    for token in relevant_tokens:
        if token.lower() in text_corpus:
            return True
    return False

def compute_retrieval_metrics_for_channel(
    ranked_results: List[Tuple[str, float, dict]],
    relevant_tokens: List[str],
    k: int
) -> Dict[str, float]:
    """
    Computes precision@k, recall@k, reciprocal_rank, and ndcg@k for a single channel.
    """
    top_k = ranked_results[:k]
    if not top_k or not relevant_tokens:
        return {
            "precision_at_k": 0.0,
            "recall_at_k": 0.0,
            "reciprocal_rank": 0.0,
            "ndcg_at_k": 0.0,
            "relevant_retrieved": 0,
            "total_retrieved": len(top_k)
        }

    relevance_flags = []
    first_rel_rank = 0
    relevant_count = 0

    for rank, (key, score, obj) in enumerate(top_k, 1):
        rel = 1 if is_item_relevant(obj, relevant_tokens) else 0
        relevance_flags.append(rel)
        if rel == 1:
            relevant_count += 1
            if first_rel_rank == 0:
                first_rel_rank = rank

    precision = relevant_count / len(top_k) if top_k else 0.0
    # Recall against top_k: whether at least one key ground truth match was retrieved (binary hit rate) or count
    recall = 1.0 if relevant_count > 0 else 0.0
    rr = 1.0 / first_rel_rank if first_rel_rank > 0 else 0.0

    # DCG@K
    dcg = 0.0
    for i, rel in enumerate(relevance_flags, 1):
        if rel > 0:
            dcg += (2**rel - 1) / math.log2(i + 1)
    
    # IDCG@K: ideal ranking where relevant items are placed at the top
    ideal_flags = sorted(relevance_flags, reverse=True)
    idcg = 0.0
    for i, rel in enumerate(ideal_flags, 1):
        if rel > 0:
            idcg += (2**rel - 1) / math.log2(i + 1)
    
    ndcg = (dcg / idcg) if idcg > 0 else (1.0 if relevant_count > 0 else 0.0)

    return {
        "precision_at_k": round(precision, 4),
        "recall_at_k": round(recall, 4),
        "reciprocal_rank": round(rr, 4),
        "ndcg_at_k": round(ndcg, 4),
        "relevant_retrieved": relevant_count,
        "total_retrieved": len(top_k)
    }

def calculate_duplicate_rate(results_by_channel: Dict[str, List[Tuple[str, float, dict]]]) -> float:
    """
    Measures percentage of duplicate items across all channels based on canonical keys or text content.
    """
    seen_keys: Set[str] = set()
    total_items = 0
    duplicate_count = 0

    for ch, items in results_by_channel.items():
        for key, score, obj in items:
            total_items += 1
            canonical = str(key).strip().lower()
            if canonical in seen_keys:
                duplicate_count += 1
            else:
                seen_keys.add(canonical)

    return round(duplicate_count / total_items, 4) if total_items > 0 else 0.0

def evaluate_evidence_coverage(
    results_by_channel: Dict[str, List[Tuple[str, float, dict]]],
    expected_active: Optional[str],
    expected_brand: Optional[str],
    expected_strength: Optional[str],
    expected_entities: List[str]
) -> Dict[str, bool]:
    """
    Checks whether the retrieved passages cover key factual components.
    """
    all_text = ""
    for ch, items in results_by_channel.items():
        for key, score, obj in items:
            if isinstance(obj, dict):
                all_text += " " + " ".join(str(v).lower() for v in obj.values())
            else:
                all_text += " " + str(obj).lower()

    active_covered = (expected_active.lower() in all_text) if expected_active else True
    brand_covered = (expected_brand.lower() in all_text) if expected_brand else True
    strength_covered = (expected_strength.lower() in all_text) if expected_strength else True

    entity_covered = False
    if expected_entities:
        for ent in expected_entities:
            if ent.lower() in all_text:
                entity_covered = True
                break
    else:
        entity_covered = True

    return {
        "active_covered": active_covered,
        "brand_covered": brand_covered,
        "strength_covered": strength_covered,
        "entity_covered": entity_covered,
        "all_critical_covered": active_covered and strength_covered and entity_covered
    }
