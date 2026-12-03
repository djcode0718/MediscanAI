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

# Known brand names mapping to their generic active ingredients
KNOWN_BRAND_TO_GENERIC = {
    "facitinib": "Tofacitinib",
    "xeljanz": "Tofacitinib",
    "tylenol": "Paracetamol",
    "panadol": "Paracetamol",
    "crocin": "Paracetamol",
    "calpol": "Paracetamol",
    "advil": "Ibuprofen",
    "motrin": "Ibuprofen",
    "brufen": "Ibuprofen",
    "augmentin": "Amoxicillin",
    "zithromax": "Azithromycin",
    "azithral": "Azithromycin",
    "lipitor": "Atorvastatin",
    "crestor": "Rosuvastatin",
    "prilosec": "Omeprazole",
    "pantocid": "Pantoprazole",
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


def _preprocess_packaging_text(text: str) -> str:
    """Preprocesses raw OCR text to resolve split tokens and common OCR noise."""
    cleaned = text
    # Join split pharmaceutical tokens
    cleaned = re.sub(r"\btofacit\s+nib\b", "Tofacitinib", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\bfacit\s+nib\b", "Facitinib", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\btofacilinib\b", "Tofacitinib", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\bribo\s+flavin\b", "Riboflavin", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\bpibo\s*flavin\b", "Riboflavin", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\bpara\s+cetamol\b", "Paracetamol", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"\bdextro\s+methorphan\b", "Dextromethorphan", cleaned, flags=re.IGNORECASE)
    return cleaned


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
    - evidence: summary of corroborating evidence

    Confidence rules:
    - HIGH: Corroborated active ingredient (known medicine or explicit formulation with
            strength/dosage form/pharmacopoeia). Never assigned on pharmaceutical suffix alone.
    - MEDIUM: Active ingredient matched by INN stem or dictionary but lacking full corroboration,
              or identified via brand match.
    - LOW: Isolated suffix match or weak uncorroborated single token.
    - UNCONFIRMED: No valid medicine entity detected.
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

    raw = _preprocess_packaging_text(ocr_text.strip())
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
    if pharma_match:
        pharmacopoeia = pharma_match.group(1).replace(".", "").upper()
    else:
        # Check OCR noise for IP (e.g. "Tablets 1P", "Tablets LP", "Tablets P 5mg")
        ip_noise_match = re.search(r"\b(?:Tablets?|Capsules?)\s+(?:1P|LP|P)\s+\d", raw, re.IGNORECASE)
        if ip_noise_match:
            pharmacopoeia = "IP"
        else:
            pharmacopoeia = None

    if pharmacopoeia:
        evidence_pieces.append(f"Pharmacopoeia: {pharmacopoeia}")

    # 4. Check for explicit composition statement ("Each coated tablet contains...", "equivalent to...")
    has_composition_clause = bool(re.search(r"\b(?:contains|equivalent\s+to|each\s+uncoated|each\s+film)\b", raw, re.IGNORECASE))
    if has_composition_clause:
        evidence_pieces.append("Explicit formulation/composition clause present")

    # 5. Active Ingredient & Brand Name Extraction
    active_ingredient = None
    brand_name = None
    matched_via_dict = False
    matched_via_inn_suffix = False

    # Extract all candidate alphabetic tokens (>= 4 chars)
    all_tokens = [t.capitalize() for t in re.findall(r"\b[A-Za-z]{4,}\b", raw)]

    # Check for registered trademark symbol (®) or brand indicator
    registered_brand_match = re.search(r"\b([A-Za-z]{4,})\s*[®™]", raw)
    if registered_brand_match:
        cand_brand = registered_brand_match.group(1).capitalize()
        if cand_brand.lower() not in PACKAGING_STOPWORDS:
            brand_name = cand_brand
            evidence_pieces.append(f"Brand identified via trademark: {brand_name}")

    # Check for known brand names from dictionary
    for t in all_tokens:
        if t.lower() in KNOWN_BRAND_TO_GENERIC:
            if not brand_name:
                brand_name = t
            if not active_ingredient:
                active_ingredient = KNOWN_BRAND_TO_GENERIC[t.lower()]
                matched_via_dict = True
                evidence_pieces.append(f"Brand '{t}' mapped to active ingredient: {active_ingredient}")
            break

    # Check for "equivalent to <Ingredient>"
    equiv_match = re.search(r"equivalent\s+to\s+([A-Za-z]{4,}(?:\s+[A-Za-z]{4,})?)", raw, re.IGNORECASE)
    if equiv_match:
        cand = equiv_match.group(1).strip().capitalize()
        cand_tokens = cand.split()
        cand_word = cand_tokens[0] if cand_tokens else cand
        if cand_word.lower() not in PACKAGING_STOPWORDS:
            active_ingredient = cand_word
            matched_via_dict = (cand_word.lower() in KNOWN_MEDICINES)
            evidence_pieces.append(f"Equivalent active ingredient declared: {active_ingredient}")

    # Check for KNOWN_MEDICINES in packaging text
    if not active_ingredient:
        known_found = [t for t in all_tokens if t.lower() in KNOWN_MEDICINES]
        if known_found:
            active_ingredient = Counter(known_found).most_common(1)[0][0]
            matched_via_dict = True
            evidence_pieces.append(f"Confirmed pharmacopoeia active ingredient: {active_ingredient}")

    # Check for INN suffix matches
    if not active_ingredient:
        inn_found = [
            t for t in all_tokens
            if any(t.lower().endswith(s) for s in INN_STEMS) and t.lower() not in PACKAGING_STOPWORDS
        ]
        if inn_found:
            active_ingredient = Counter(inn_found).most_common(1)[0][0]
            matched_via_inn_suffix = True
            evidence_pieces.append(f"INN pharmaceutical suffix match: {active_ingredient}")

    # Check primary label title pattern: "<Ingredient> Tablets IP <Strength>" or "<Ingredient> Citrate"
    if not active_ingredient:
        title_match = re.search(
            r"\b([A-Za-z]{4,})\s+(?:Tablets?|Capsules?|Syrup|Injection|Suspension|Citrate|Hydrochloride|HCL|Sulphate|Sulfate|Phosphate)\s*(?:I\.?P\.?|B\.?P\.?|U\.?S\.?P\.?|1P|LP)?\s*(?:\d+(?:\.\d+)?\s*(?:mg|mcg|g|ml))?",
            raw,
            re.IGNORECASE
        )
        if title_match:
            cand = title_match.group(1).strip().capitalize()
            if cand.lower() not in PACKAGING_STOPWORDS:
                active_ingredient = cand
                evidence_pieces.append(f"Primary label title candidate: {active_ingredient}")

    # Extract distinct brand name if not yet assigned
    if not brand_name:
        lines = [line.strip() for line in raw.split("\n") if line.strip()]
        for line in lines[:5]:
            words = line.split()
            if len(words) == 1 and words[0].isalpha() and len(words[0]) >= 4:
                cand_brand = words[0].capitalize()
                if cand_brand.lower() not in PACKAGING_STOPWORDS:
                    if active_ingredient and cand_brand.lower() != active_ingredient.lower():
                        brand_name = cand_brand
                        evidence_pieces.append(f"Prominent trade brand candidate: {brand_name}")
                        break

    # If brand_name matches active_ingredient, avoid redundancy
    if brand_name and active_ingredient and brand_name.lower() == active_ingredient.lower():
        brand_name = None

    # Corroboration score calculation
    # Suffix match alone must NEVER grant HIGH confidence!
    corroboration_points = 0
    if strength:
        corroboration_points += 1
    if dosage_form:
        corroboration_points += 1
    if pharmacopoeia:
        corroboration_points += 1
    if has_composition_clause:
        corroboration_points += 1

    # Confidence assignment
    if not active_ingredient and not brand_name:
        confidence = "UNCONFIRMED"
    elif matched_via_dict:
        # Known medicine in dictionary
        if corroboration_points >= 1:
            confidence = "HIGH"
        else:
            confidence = "MEDIUM"
    elif matched_via_inn_suffix:
        # Pharmaceutical suffix alone: requires strong corroboration for HIGH
        if corroboration_points >= 2:
            confidence = "HIGH"
        elif corroboration_points == 1:
            confidence = "MEDIUM"
        else:
            confidence = "LOW"
    else:
        # Generic title or unclassified match
        if corroboration_points >= 2:
            confidence = "MEDIUM"
        elif corroboration_points == 1:
            confidence = "LOW"
        else:
            confidence = "UNCONFIRMED"

    # Build clean targeted retrieval query
    query_parts = []
    if active_ingredient:
        query_parts.append(active_ingredient)
    elif brand_name:
        query_parts.append(brand_name)
    else:
        clean_tokens = [t for t in all_tokens if t.lower() not in PACKAGING_STOPWORDS]
        query_parts.extend(clean_tokens[:3])

    if dosage_form and dosage_form.lower() not in [q.lower() for q in query_parts]:
        query_parts.append(dosage_form)

    clean_query = " ".join(query_parts).strip()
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
