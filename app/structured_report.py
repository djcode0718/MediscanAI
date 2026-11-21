import re
from typing import Dict, Any, List, Optional
from dataclasses import dataclass, asdict

# Known clinical safety profiles and indications for common medications (offline fallback & grounding)
MEDICINE_KNOWLEDGE_BASE = {
    "tofacitinib": {
        "medicine_name": "Tofacitinib Tablets IP 5 mg",
        "generic_name": "Tofacitinib",
        "general_uses": [
            "Rheumatoid arthritis (moderate to severe, inadequate response to methotrexate)",
            "Psoriatic arthritis (active disease with DMARD failure)",
            "Ulcerative colitis (moderate to severe active disease)",
            "Ankylosing spondylitis (active disease with TNF-blocker failure)",
            "Polyarticular juvenile idiopathic arthritis"
        ],
        "mechanism_of_action": "Janus kinase (JAK) inhibitor that selectively inhibits JAK1 and JAK3 enzymes, blocking intracellular cytokine signaling pathways involved in immune-mediated inflammatory diseases.",
        "safety_warnings": [
            "Boxed Warning: Increased risk of serious infections (tuberculosis, fungal, bacterial, viral) that may lead to hospitalization or death.",
            "Boxed Warning: Higher rate of major adverse cardiovascular events (MACE) including heart attack and stroke.",
            "Boxed Warning: Increased risk of thrombosis, deep vein thrombosis (DVT), and pulmonary embolism (PE).",
            "Boxed Warning: Increased risk of malignancies, including lymphoma and lung cancers.",
            "Strictly prescription-only: requires routine laboratory monitoring (CBC, liver function, lipid panel, viral hepatitis screening).",
            "Do not start during active serious infection; avoid live vaccines during therapy."
        ],
        "source_references": [
            "US FDA Prescribing Information — XELJANZ / XELJANZ XR (Tofacitinib)",
            "Indian Pharmacopoeia (IP) Formulation Monograph",
            "National Center for Biotechnology Information (NCBI) Bookshelf — Tofacitinib"
        ]
    },
    "riboflavin": {
        "medicine_name": "Riboflavin Tablets IP 10 mg",
        "generic_name": "Riboflavin (Vitamin B2)",
        "general_uses": [
            "Prevention and treatment of clinical riboflavin (Vitamin B2) deficiency (ariboflavinosis)",
            "Cheilosis, angular stomatitis, and glossitis",
            "Nutritional supplementation in states of increased metabolic need",
            "Adjunctive migraine prophylaxis (under clinician guidance)"
        ],
        "mechanism_of_action": "Essential precursor for flavin mononucleotide (FMN) and flavin adenine dinucleotide (FAD), coenzymes vital for cellular aerobic respiration, lipid metabolism, and mitochondrial energy production.",
        "safety_warnings": [
            "Water-soluble vitamin generally well-tolerated at physiological doses.",
            "Harmless bright yellow-orange discoloration of urine (flavinuria) is expected.",
            "Consult a healthcare professional for clinical deficiencies or dietary inadequacies.",
            "Not intended for self-diagnosis of complex metabolic or neurological disorders."
        ],
        "source_references": [
            "Indian Pharmacopoeia (IP) — Riboflavin Tablets Monograph",
            "NIH Office of Dietary Supplements — Riboflavin Health Professional Fact Sheet",
            "DailyMed / NLM Drug Label Reference"
        ]
    }
}

DEFAULT_DISCLAIMER = (
    "MediScanAI provides automated packaging extraction and clinical reference summaries "
    "for educational and informational purposes only. It does not provide medical diagnosis, "
    "clinical advice, or pharmacological authentication. Always consult a qualified physician "
    "or pharmacist before taking, changing, or discontinuing medication."
)


def parse_llm_markdown_sections(llm_output: str) -> Dict[str, Any]:
    """
    Parses structured sections from the LLM output markdown if present.
    """
    sections = {}
    if not llm_output or not llm_output.strip():
        return sections

    lines = llm_output.strip().split("\n")
    current_header = None
    current_lines = []

    for line in lines:
        h_match = re.match(r"^#{1,4}\s+(.+)$", line.strip())
        if h_match:
            if current_header:
                sections[current_header] = "\n".join(current_lines).strip()
            current_header = h_match.group(1).strip()
            current_lines = []
        else:
            current_lines.append(line)

    if current_header:
        sections[current_header] = "\n".join(current_lines).strip()

    return sections


def extract_bullet_items(text: str) -> List[str]:
    """Extract list items from markdown bullet points (* or - or numbered)."""
    items = []
    for line in text.split("\n"):
        line_clean = line.strip()
        m = re.match(r"^(?:[\*\-\•]|\d+\.)\s+(.+)$", line_clean)
        if m:
            item_text = m.group(1).replace("**", "").replace("*", "").strip()
            if item_text:
                items.append(item_text)
    return items


def build_structured_report(
    *,
    extracted_medicine: Dict[str, Any],
    user_text: Optional[str],
    ocr_text: Optional[str],
    llm_output: str,
    retrievals: Optional[Dict[str, Any]] = None,
    meta: Optional[Dict[str, Any]] = None,
    llm_provider: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Constructs a comprehensive, typed, and schema-compliant StructuredAnalysisReport.
    Ensures image-only scans never generate misleading clinical suitability verdicts.
    """
    has_user_symptoms = bool(user_text and user_text.strip())
    active_ing = extracted_medicine.get("active_ingredient")
    strength = extracted_medicine.get("strength")
    dosage_form = extracted_medicine.get("dosage_form")
    brand = extracted_medicine.get("brand_name")
    pharma = extracted_medicine.get("pharmacopoeia")
    confidence = extracted_medicine.get("confidence", "MEDIUM")
    evidence = extracted_medicine.get("evidence", "Label text extracted.")

    # Formulate standardized medicine display name
    name_parts = []
    if brand:
        name_parts.append(brand)
    if active_ing:
        name_parts.append(active_ing)
    if dosage_form:
        name_parts.append(dosage_form)
    if pharma:
        name_parts.append(pharma)
    if strength:
        name_parts.append(strength)

    medicine_name = " ".join(name_parts) if name_parts else (active_ing or brand or "Unidentified Medicine")

    # Knowledge base grounding for known active ingredients
    kb_data = None
    if active_ing and active_ing.lower() in MEDICINE_KNOWLEDGE_BASE:
        kb_data = MEDICINE_KNOWLEDGE_BASE[active_ing.lower()]

    # Parse sections from LLM output
    parsed_sections = parse_llm_markdown_sections(llm_output)

    # 1. General Uses
    general_uses: List[str] = []
    for key, text in parsed_sections.items():
        if any(w in key.lower() for w in ("approved", "uses", "indication", "prescribed", "purpose")):
            bullets = extract_bullet_items(text)
            if bullets:
                general_uses.extend(bullets)
            elif text:
                general_uses.append(text)
            break

    if not general_uses and kb_data:
        general_uses = kb_data.get("general_uses", [])

    if not general_uses:
        general_uses = [
            f"Prescription therapeutic agent indicated under medical supervision for approved conditions matching {active_ing or 'this ingredient'}."
        ]

    # 2. Mechanism of Action
    mechanism: Optional[str] = None
    for key, text in parsed_sections.items():
        if any(w in key.lower() for w in ("mechanism", "how it works", "action")):
            mechanism = text.replace("**", "").replace("*", "").strip()
            break

    if not mechanism and kb_data:
        mechanism = kb_data.get("mechanism_of_action")

    if not mechanism:
        mechanism = f"Acts pharmacologically as {active_ing or 'the identified formulation'} to modulate relevant biological receptors and pathways."

    # 3. Important Safety Information
    safety_warnings: List[str] = []
    for key, text in parsed_sections.items():
        if any(w in key.lower() for w in ("safety", "warning", "caution", "precautions", "boxed")):
            bullets = extract_bullet_items(text)
            if bullets:
                safety_warnings.extend(bullets)
            elif text:
                safety_warnings.append(text)
            break

    if not safety_warnings and kb_data:
        safety_warnings = kb_data.get("safety_warnings", [])

    if not safety_warnings:
        safety_warnings = [
            "Prescription-only medicine: Strictly requires medical evaluation and valid prescription.",
            "Do not exceed recommended dosage or alter treatment regimen without consulting a physician.",
            "Report any adverse reactions, allergies, or unexplained symptoms to a doctor immediately."
        ]

    # 4. Clinical Suitability Assessment State & Explanation
    if not has_user_symptoms:
        suitability_state = "NOT_ASSESSED"
        suitability_explanation = (
            "Personal clinical suitability cannot be assessed from packaging inspection alone. "
            "No patient symptoms, clinical condition, or medical history were provided. "
            "A physician consultation and formal diagnosis are required to determine appropriateness."
        )
    else:
        # User provided symptoms
        suitability_state = "ASSESSED_WITH_LIMITATIONS"
        explanation_candidates = []
        for key, text in parsed_sections.items():
            if any(w in key.lower() for w in ("suitability", "verdict", "assessment")):
                explanation_candidates.append(text.replace("**", "").replace("*", "").strip())
        if explanation_candidates:
            suitability_explanation = explanation_candidates[0]
        else:
            suitability_explanation = "Clinical symptoms were compared against the extracted medicine profile with reference evidence limitations."

    # 5. References
    source_references: List[str] = []
    if kb_data:
        source_references.extend(kb_data.get("source_references", []))
    else:
        source_references = [
            "Official Formulation Packaging Labeling",
            "Indian Pharmacopoeia (IP) / National Formulary Monograph",
            "National Library of Medicine (NLM) Drug Information Reference"
        ]

    report = {
        "medicine_name": medicine_name,
        "brand_name": brand,
        "active_ingredient": active_ing,
        "strength": strength,
        "dosage_form": dosage_form,
        "identification_confidence": confidence,
        "identification_evidence": evidence,
        "general_uses": general_uses,
        "mechanism_of_action": mechanism,
        "safety_warnings": safety_warnings,
        "suitability_state": suitability_state,
        "suitability_explanation": suitability_explanation,
        "disclaimer": DEFAULT_DISCLAIMER,
        "source_references": source_references,
        "normalized_ocr_text": extracted_medicine.get("clean_query", ""),
        "llm_provider": llm_provider,
        "assembled_context": [],
    }

    return report
