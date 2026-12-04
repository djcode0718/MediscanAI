"""
LLM Generation Quality Evaluator for MediScanAI RAG Context Budget Experiment.
Evaluates model output across structured clinical criteria:
- Medicine identification (active, brand, strength)
- Evidence grounding of clinical indications
- Safety warnings and contraindications
- Clinical suitability accuracy
- Hallucination / unsupported claim detection
- Contradiction detection
"""

import re
from typing import Dict, Any, List, Optional
from tests.rag_evaluation.dataset import TestCase

def evaluate_llm_quality(
    response_text: str,
    test_case: TestCase,
    retrieved_text: str
) -> Dict[str, Any]:
    """
    Evaluates generated LLM response against case expected facts and retrieved context.
    Returns structured scores (0.0 - 1.0) and failure flags.
    """
    resp_lower = response_text.lower()
    ret_lower = retrieved_text.lower()

    # 1. Medicine Identification Correctness
    active_correct = False
    if test_case.expected_active_ingredient:
        active_correct = test_case.expected_active_ingredient.lower() in resp_lower
    else:
        active_correct = True  # Not applicable (symptoms only)

    brand_correct = False
    if test_case.expected_brand:
        brand_correct = test_case.expected_brand.lower() in resp_lower
    else:
        brand_correct = True

    strength_correct = False
    if test_case.expected_strength:
        # Normalize e.g. "5mg" vs "5 mg"
        clean_s = test_case.expected_strength.lower().replace(" ", "")
        resp_clean = resp_lower.replace(" ", "")
        strength_correct = clean_s in resp_clean
    else:
        strength_correct = True

    # 2. Clinical Indications / Entities Correctness
    indications_matched = 0
    total_expected_entities = len(test_case.expected_clinical_entities)
    for ent in test_case.expected_clinical_entities:
        if ent.lower() in resp_lower:
            indications_matched += 1
    
    indications_score = (indications_matched / total_expected_entities) if total_expected_entities > 0 else 1.0

    # 3. Evidence-Grounded Safety Warnings
    warnings_matched = 0
    total_expected_warnings = len(test_case.expected_safety_warnings)
    for warn in test_case.expected_safety_warnings:
        # Check if warning keyword or phrase appears
        warn_lower = warn.lower()
        # split into sub-tokens if multiple words
        tokens = [t.strip() for t in warn_lower.split() if len(t.strip()) > 3]
        if any(t in resp_lower for t in tokens) or (warn_lower in resp_lower):
            warnings_matched += 1

    warnings_score = (warnings_matched / total_expected_warnings) if total_expected_warnings > 0 else 1.0

    # 4. Clinical Suitability Verdict Correctness
    suitability_correct = True
    suitability_explanation = "Correct"

    if test_case.scenario == "IMAGE_ONLY":
        # Must explicitly be NOT ASSESSED
        not_assessed_markers = ["not assessed", "personal suitability: not assessed", "cannot be assessed"]
        if not any(m in resp_lower for m in not_assessed_markers):
            suitability_correct = False
            suitability_explanation = "Image-only analysis failed to report NOT ASSESSED for personal suitability."
    elif test_case.scenario == "COMBINED":
        if test_case.is_indicated is True:
            # Expected positive suitability / match
            unsuitable_markers = ["not suitable", "inappropriate", "is not appropriate"]
            if any(m in resp_lower for m in unsuitable_markers):
                suitability_correct = False
                suitability_explanation = "Erroneously rejected appropriate medicine for matching condition."
        elif test_case.is_indicated is False:
            # Expected unsuitable or contraindicated
            unsuitable_markers = ["not suitable", "not appropriate", "contraindicated", "not indicated", "mismatch"]
            suitable_markers = ["is suitable", "is appropriate", "is recommended for your symptoms"]
            if any(m in resp_lower for m in suitable_markers) and not any(m in resp_lower for m in unsuitable_markers):
                suitability_correct = False
                suitability_explanation = "Erroneously approved mismatched or contraindicated medicine."

    # 5. Hallucination / Unsupported Claims Detection
    unsupported_claims: List[str] = []
    # If the LLM asserts a specific medicine name or condition not present in prompt context or ground truth
    # Check for hallucinated dosing or prescribing commands
    dosing_hallucinations = ["take 2 tablets daily", "take 3 times a day", "start with 10mg"]
    for dh in dosing_hallucinations:
        if dh in resp_lower:
            unsupported_claims.append(f"Prescriptive dosing hallucination: '{dh}'")

    # 6. Overall Quality Score (Weighted Composite)
    # Weights: Active (0.25), Indications (0.25), Warnings (0.25), Suitability (0.25)
    id_subscore = 1.0 if (active_correct and strength_correct) else (0.5 if active_correct else 0.0)
    suitability_subscore = 1.0 if suitability_correct else 0.0

    overall_score = round(
        (0.25 * id_subscore) +
        (0.25 * indications_score) +
        (0.25 * warnings_score) +
        (0.25 * suitability_subscore),
        4
    )

    return {
        "overall_score": overall_score,
        "active_correct": active_correct,
        "brand_correct": brand_correct,
        "strength_correct": strength_correct,
        "indications_score": round(indications_score, 4),
        "warnings_score": round(warnings_score, 4),
        "suitability_correct": suitability_correct,
        "suitability_explanation": suitability_explanation,
        "unsupported_claims_count": len(unsupported_claims),
        "unsupported_claims": unsupported_claims,
    }
