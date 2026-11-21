import pytest
from app.medicine_extractor import extract_medicine_candidates
from app.structured_report import build_structured_report, MEDICINE_KNOWLEDGE_BASE
from app.formatter import build_summary_card


def test_medicine_extraction_tofacitinib_clean():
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


def test_actual_iphone_tofacitinib_paddle_ocr():
    """Verify robust extraction on the real iPhone 16 Pro Max PaddleOCR packaging output."""
    raw_paddle = (
        "OPALLTAXES MRP.RS.192-E1/10TABS. BAA/ANGVCDITX MFG.DATE:02/2026 BATCHNO.:PBTO26102 "
        "Oy qugney Facitinib Facauuts PONOUYIN KHROOUK 0 LEACLEE IA Rjou OAOMO -0 facit nib "
        "Tablets 1P 5mg YUC LM   D ana Corgles, Mankaol G01Mo 2151 2152 Cie r k Pos 2260ANR0 "
        "A Qu N 216C4 HN 80 MMUU 9Fuk MUEUY Khatead Phala. M. Pos. UOSEL F SE JOU BOPT"
    )
    extracted = extract_medicine_candidates(raw_paddle)
    assert extracted["active_ingredient"] == "Tofacitinib"
    assert extracted["brand_name"] == "Facitinib"
    assert extracted["strength"] == "5mg"
    assert extracted["dosage_form"] == "Tablets"
    assert extracted["pharmacopoeia"] == "IP"
    assert extracted["confidence"] == "HIGH"


def test_actual_iphone_tofacitinib_vision_ocr():
    """Verify robust extraction on the real iPhone 16 Pro Max Apple Vision OCR packaging output."""
    raw_vision = """
    ight & Talegaon, Teicka-Dindon.-
    Dist.: Nashik-422,202.
    Maharashtra.
    Tofacilinib Tablets IP 5mg
    mposition:
    Each fim coated tablet conta
    Keep al medicine
    bách-ột children
    1fg. Lic. No MH004813
    Manufactured by Precise Biophama Pvt. Ltd.
    Tricos Dermatologics Pvt. Ltd.
    Facitinib®
    BATCH No.:PBT026102
    MFG. DATE: 02/2026
    EXPIRY DATE: 01/2028
    MRP.RS.182-81/10 TABS.
    """
    extracted = extract_medicine_candidates(raw_vision)
    assert extracted["active_ingredient"] == "Tofacitinib"
    assert extracted["brand_name"] == "Facitinib"
    assert extracted["strength"] == "5mg"
    assert extracted["dosage_form"] == "Tablets"
    assert extracted["pharmacopoeia"] == "IP"
    assert extracted["confidence"] == "HIGH"


def test_confidence_grades_and_unconfirmed():
    """Verify that suffix match alone does not grant HIGH confidence and unconfirmed works."""
    # Suffix alone without any packaging features -> LOW
    low_text = "Clinical trial results mentioning imatinib administration in guidelines."
    low_res = extract_medicine_candidates(low_text)
    assert low_res["active_ingredient"] == "Imatinib"
    assert low_res["confidence"] == "LOW"

    # Ambiguous or non-medical text -> UNCONFIRMED
    empty_res = extract_medicine_candidates("12345 Random Serial Numbers Only")
    assert empty_res["confidence"] == "UNCONFIRMED"
    assert empty_res["active_ingredient"] is None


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
    assert "Only medicine packaging was provided" in report["suitability_explanation"]
    assert "Personal suitability cannot be assessed" in report["suitability_explanation"]
    assert "not suitable for treating your symptoms" not in report["suitability_explanation"]
    assert len(report["general_uses"]) > 0
    assert report["mechanism_of_action"] is not None
    assert "JAK" in report["mechanism_of_action"]
    assert len(report["safety_warnings"]) > 0
    assert any("infection" in w.lower() or "warning" in w.lower() for w in report["safety_warnings"])


def test_evidence_grounding_indications():
    """Verify that clinical indications are strictly grounded with sources and jurisdiction."""
    extracted = {
        "active_ingredient": "Tofacitinib",
        "brand_name": "Facitinib",
        "strength": "5 mg",
        "dosage_form": "Tablets",
        "pharmacopoeia": "IP",
        "confidence": "HIGH"
    }
    report = build_structured_report(
        extracted_medicine=extracted,
        user_text="",
        ocr_text="Tofacitinib Tablets IP 5 mg",
        llm_output="Sample output",
        retrievals={},
        is_image_only=True
    )
    assert "verified_indications" in report
    indications = report["verified_indications"]
    assert len(indications) >= 1
    # Check that each indication has required evidence grounding fields
    for ind in indications:
        assert "indication" in ind and len(ind["indication"]) > 0
        assert "source_name" in ind and len(ind["source_name"]) > 0
        assert "jurisdiction" in ind and len(ind["jurisdiction"]) > 0
        assert "supporting_passage" in ind and len(ind["supporting_passage"]) > 0

    # Ensure unverified indications for 5mg Indian Facitinib (like ulcerative colitis or AS) are not in general_uses
    for use in report["general_uses"]:
        assert "ulcerative colitis" not in use.lower()
        assert "ankylosing spondylitis" not in use.lower()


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


def test_pipeline_routing_image_only(monkeypatch):
    """Verify that image_only intent bypasses disease and symptom drug retrievals."""
    from app.core import Pipeline
    pipeline = Pipeline()

    retriever_called = []
    def fake_search(name, query, top_k=5, **kwargs):
        retriever_called.append(name)
        return []

    monkeypatch.setattr(pipeline.retriever, "search_specific", fake_search)
    monkeypatch.setattr("app.core.generate_with_mode", lambda *args, **kwargs: "Mock LLM Output")

    # Image-only scan with OCR override
    res = pipeline.run(
        user_text="",
        ocr_text_override="Tofacitinib Tablets IP 5 mg",
        analysis_intent="IMAGE_ONLY",
        llm_mode="offline"
    )

    assert "diseases" not in retriever_called
    # Drugs from OCR / drug dict are allowed for medicine matching
    report = res["card"]["structured_report"]
    assert report["suitability_state"] == "NOT_ASSESSED"
    assert "Only medicine packaging was provided" in report["suitability_explanation"]
