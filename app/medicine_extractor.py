import re
from typing import Dict, Any, List, Optional
from collections import Counter

# Common pharmaceutical INN stems and suffixes
INN_STEMS = (
    "inib",     # Kinase inhibitors (e.g. tofacitinib, imatinib, erlotinib)
    "mab",      # Monoclonal antibodies
    "flavin",   # B-vitamins (e.g. riboflavin)
    "cillin",   # Penicillins
    "cycline",  # Tetracyclines
    "mycin",    # Macrolides / aminoglycosides
    "micin",    # Aminoglycosides
    "floxacin", # Fluoroquinolones
    "olol",     # Beta-blockers
    "pril",     # ACE inhibitors
    "sartan",   # ARBs
    "statin",   # HMG-CoA reductase inhibitors
    "prazole",  # Proton pump inhibitors
    "tidine",   # H2 receptor antagonists
    "gliptin",  # DPP-4 inhibitors
    "glitazone",# Thiazolidinediones
    "triptan",  # 5-HT1 agonists
    "dronate",  # Bisphosphonates
    "afil",     # PDE-5 inhibitors
    "profen",   # NSAIDs (ibuprofen, ketoprofen)
    "fenac",    # NSAIDs (diclofenac)
    "coxib",    # COX-2 inhibitors
    "dipine",   # Calcium channel blockers
    "zosin",    # Alpha-1 blockers
    "terol",    # Beta-2 agonists
    "sone",     # Corticosteroids
    "nide",     # Steroids/diuretics
    "olone",    # Steroids
    "vir",      # Antivirals
    "caine",    # Local anesthetics
    "zole",     # Azole antifungals/anthelmintics
)

# Common known active ingredients and OTC/Rx medications
KNOWN_MEDICINES = {
    "tofacitinib", "riboflavin", "paracetamol", "acetaminophen", "ibuprofen",
    "aspirin", "metformin", "amoxicillin", "azithromycin", "ciprofloxacin",
    "atorvastatin", "rosuvastatin", "omeprazole", "pantoprazole", "cetirizine",
    "levocetirizine", "montelukast", "losartan", "telmisartan", "amlodipine",
    "metoprolol", "atenolol", "doxycycline", "prednisolone", "dexamethasone",
    "gabapentin", "pregabalin", "metronidazole", "fluconazole", "ranitidine",
    "famotidine", "hydroxychloroquine", "methotrexate", "folic acid",
    "cyanocobalamin", "thiamine", "pyridoxine", "ascorbic acid", "cholecalciferol"
}

# Noise tokens common on packaging strips to ignore
PACKAGING_STOPWORDS = {
    "tablets", "tablet", "capsules", "capsule", "syrup", "suspension", "injection",
    "ointment", "cream", "gel", "solution", "drops", "inhaler", "lotion",
    "each", "film", "coated", "uncoated", "contains", "contains:", "equivalent",
    "to", "ip", "bp", "usp", "ep", "mg", "mcg", "g", "ml", "iu", "%", "w/v", "w/w",
    "dosage", "dosage:", "directed", "by", "the", "physician", "physician.",
    "keep", "out", "of", "reach", "children", "children.", "store", "protected",
    "from", "light", "and", "moisture", "moisture.", "mfg", "lic", "no", "batch",
    "exp", "date", "mrp", "rs", "ltd", "pvt", "sciences", "pharma", "pharmaceuticals",
    "overages", "added", "compensate", "loss", "on", "storage", "for", "use",
    "only", "caution", "schedule", "prescription", "drug", "warning"
}


def extract_medicine_candidates(ocr_text: str) -> Dict[str, Any]:
    """
    Extracts structured medicine information from OCR-extracted packaging text:
    - active_ingredient
    - strength
    - dosage_form
    - pharmacopoeia
    - brand_name (if distinguishable)
    - clean_query (for targeted dense/sparse retrieval)
    - confidence (HIGH, MEDIUM, LOW, UNCONFIRMED)
    """
    if not ocr_text or not ocr_text.strip():
        return {
            "active_ingredient": None,
            "brand_name": None,
            "strength": None,
            "dosage_form": None,
            "pharmacopoeia": None,
            "clean_query": "",
            "confidence": "UNCONFIRMED",
            "evidence": "No text detected."
        }

    raw = ocr_text.strip()
    evidence_pieces = []

    # 1. Strength extraction (e.g. 5 mg, 10 mg, 500 mg, 0.5 ml)
    strength_match = re.search(r"\b(\d+(?:\.\d+)?\s*(?:mg|mcg|g|ml|iu|%))\b", raw, re.IGNORECASE)
    strength = strength_match.group(1).strip() if strength_match else None
    if strength:
        evidence_pieces.append(f"Strength: {strength}")

    # 2. Dosage Form extraction
    form_match = re.search(
        r"\b(tablets?|capsules?|syrup|injection|suspension|ointment|cream|gel|solution|drops|inhaler|lotion|pills?)\b",
        raw,
        re.IGNORECASE
    )
    dosage_form = form_match.group(1).capitalize() if form_match else None
    if dosage_form:
        evidence_pieces.append(f"Form: {dosage_form}")

    # 3. Pharmacopoeia standard
    pharma_match = re.search(r"\b(I\.?P\.?|B\.?P\.?|U\.?S\.?P\.?|E\.?P\.?)\b", raw)
    pharmacopoeia = pharma_match.group(1).replace(".", "").upper() if pharma_match else None

    # 4. Active Ingredient Extraction
    active_ingredient = None
    brand_name = None
    confidence = "LOW"

    # Pattern A: Check for KNOWN_MEDICINES or INN matches first across all tokens
    all_tokens = [t.capitalize() for t in re.findall(r"\b[A-Za-z]{4,}\b", raw)]
    inn_matches = [
        t for t in all_tokens
        if (t.lower() in KNOWN_MEDICINES or any(t.lower().endswith(s) for s in INN_STEMS))
        and t.lower() not in PACKAGING_STOPWORDS
    ]
    # Prefer exact matches from KNOWN_MEDICINES if available
    known_matches = [t for t in inn_matches if t.lower() in KNOWN_MEDICINES]
    if known_matches:
        active_ingredient = Counter(known_matches).most_common(1)[0][0]
        confidence = "HIGH"
        evidence_pieces.append(f"Confirmed pharmacopoeia active ingredient: {active_ingredient}")
    elif inn_matches:
        active_ingredient = Counter(inn_matches).most_common(1)[0][0]
        confidence = "HIGH"
        evidence_pieces.append(f"INN pharmaceutical match: {active_ingredient}")

    # Pattern B: "equivalent to <Ingredient> ... <Strength>" overrides if explicit
    equiv_match = re.search(r"equivalent\s+to\s+([A-Za-z]{3,}(?:\s+[A-Za-z]{3,})?)", raw, re.IGNORECASE)
    if equiv_match:
        cand = equiv_match.group(1).strip().capitalize()
        if cand.lower() not in PACKAGING_STOPWORDS:
            active_ingredient = cand
            confidence = "HIGH"
            evidence_pieces.append(f"Equivalent active ingredient declared: {active_ingredient}")

    # Pattern C: "<Ingredient> Tablets IP <Strength>" or "<Ingredient> Citrate IP"
    if not active_ingredient:
        title_match = re.search(
            r"\b([A-Za-z]{4,})\s+(?:Tablets?|Capsules?|Syrup|Injection|Suspension|Citrate|Hydrochloride|HCL|Sulphate|Sulfate|Phosphate)?\s*(?:I\.?P\.?|B\.?P\.?|U\.?S\.?P\.?)?\s*(?:\d+(?:\.\d+)?\s*(?:mg|mcg|g|ml))?",
            raw,
            re.IGNORECASE
        )
        if title_match:
            cand = title_match.group(1).strip().capitalize()
            if cand.lower() not in PACKAGING_STOPWORDS:
                active_ingredient = cand
                confidence = "HIGH" if any(cand.lower().endswith(s) for s in INN_STEMS) or cand.lower() in KNOWN_MEDICINES else "MEDIUM"
                evidence_pieces.append(f"Primary label title candidate: {active_ingredient}")

    # Pattern D: Extract distinct brand name if present on strip
    # Look for standalone capitalized names before the active ingredient statement
    lines = [line.strip() for line in raw.split("\n") if line.strip()]
    for line in lines[:5]:
        words = line.split()
        if len(words) == 1 and words[0].isalpha() and len(words[0]) >= 4:
            cand_brand = words[0].capitalize()
            if cand_brand.lower() not in PACKAGING_STOPWORDS:
                if active_ingredient and cand_brand.lower() != active_ingredient.lower():
                    brand_name = cand_brand
                    break

    # Build clean targeted retrieval query
    query_parts = []
    if active_ingredient:
        query_parts.append(active_ingredient)
    elif brand_name:
        query_parts.append(brand_name)
    else:
        # Fall back to top non-stopword tokens
        clean_tokens = [t for t in all_tokens if t.lower() not in PACKAGING_STOPWORDS]
        query_parts.extend(clean_tokens[:3])

    if dosage_form and dosage_form.lower() not in [q.lower() for q in query_parts]:
        query_parts.append(dosage_form)

    clean_query = " ".join(query_parts).strip()

    if not active_ingredient and not brand_name:
        confidence = "UNCONFIRMED"

    evidence_summary = "; ".join(evidence_pieces) if evidence_pieces else "Label text parsed."

    return {
        "active_ingredient": active_ingredient,
        "brand_name": brand_name,
        "strength": strength,
        "dosage_form": dosage_form,
        "pharmacopoeia": pharmacopoeia,
        "clean_query": clean_query,
        "confidence": confidence,
        "evidence": evidence_summary,
    }
