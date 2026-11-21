import pytest
from app.medicine_extractor import extract_medicine_candidates
from app.structured_report import build_structured_report, MEDICINE_KNOWLEDGE_BASE
from app.formatter import build_summary_card


def test_medicine_extraction_tofacitinib():
    ocr_text = """
    Facitinib
    Tofacitinib Tablets IP 5 mg
    Each film coated tablet contains:
    Tofacitinib Citrate IP
    equivalent to Tofacitinib ... 5 mg
    Dosage: As directed by the Physician.
    Keep out of reach of children.
    Mfg. Lic. No.: M/755/2016
    Batch No.: BT24019
    """
    extracted = extract_medicine_candidates(ocr_text)
    assert extracted["active_ingredient"] == "Tofacitinib"
    assert extracted["brand_name"] == "Facitinib"
    assert extracted["strength"] == "5 mg"
    assert extracted["dosage_form"] == "Tablets"
    assert extracted["pharmacopoeia"] == "IP"
    assert extracted["confidence"] == "HIGH"
    assert "Tofacitinib" in extracted["clean_query"]


def test_medicine_extraction_riboflavin():
    ocr_text = """
    FLAVIN RIBOFLAVIN RIBOFLAVIN TABLETS:I.P. 10 mg Each uncoated tablet contains
    DOSAGE : As directed by the physician. SHREYA LIFE SCIENCES PVT. LTD
    """
    extracted = extract_medicine_candidates(ocr_text)
    assert extracted["active_ingredient"] == "Riboflavin"
    assert extracted["strength"] == "10 mg"
    assert extracted["dosage_form"] == "Tablets"
    assert extracted["pharmacopoeia"] == "IP"
    assert extracted["confidence"] == "HIGH"


def test_image_only_analysis_semantics_not_assessed():
    extracted = {
        "active_ingredient": "Tofacitinib",
        "brand_name": "Facitinib",
        "strength": "5 mg",
        "dosage_form": "Tablets",
        "pharmacopoeia": "IP",
        "confidence": "HIGH",
        "evidence": "Declared on label",
        "clean_query": "Tofacitinib Tablets"
    }

    # Simulate an image-only scan where user_text is empty or None
    report = build_structured_report(
        extracted_medicine=extracted,
        user_text="",
        ocr_text="Tofacitinib Tablets IP 5 mg",
        llm_output="### Approved Uses\n* Rheumatoid arthritis\n\n### Mechanism of Action\nInhibits Janus kinase.",
        retrievals={},
        llm_provider="Groq (openai/gpt-oss-120b)"
    )

    # Must be NOT_ASSESSED
    assert report["suitability_state"] == "NOT_ASSESSED"
    assert "Personal clinical suitability cannot be assessed" in report["suitability_explanation"]
    assert "not suitable for treating your symptoms" not in report["suitability_explanation"]
    assert len(report["general_uses"]) > 0
    assert report["mechanism_of_action"] is not None
    assert len(report["safety_warnings"]) > 0
    assert any("infection" in w.lower() or "warning" in w.lower() for w in report["safety_warnings"])


def test_summary_card_score_semantics():
    retrievals = {
        "drug_dict": [
            ("drug_dict_123", -1.2456, {"drug_name": "Tofacitinib"})
        ],
        "diseases": []
    }
    card = build_summary_card(
        user_text="",
        ocr_text="Tofacitinib",
        retrievals=retrievals,
        llm_output="Output",
        structured_report={"medicine_name": "Tofacitinib"}
    )

    assert "structured_report" in card
    items = card["retrieved"]["drug_dict"]
    assert len(items) == 1
    assert items[0]["score_type"] == "cross_encoder_logit"
    assert items[0]["channel"] == "drug_dict"
    assert items[0]["score"] == pytest.approx(-1.2456, rel=1e-3)
