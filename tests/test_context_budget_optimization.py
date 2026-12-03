"""
Unit tests for Scenario-Specific RAG Context Budget Optimization and Structured Safety Prompt.
Validates production budget allocations, semantic channel isolation, and fallback handling.
"""

import pytest
from unittest.mock import MagicMock
from app.core import (
    Pipeline,
    RETRIEVAL_BUDGET_IMAGE_ONLY,
    RETRIEVAL_BUDGET_SYMPTOM_ONLY,
    RETRIEVAL_BUDGET_COMBINED,
    SCENARIO_RETRIEVAL_BUDGETS,
)
from app.prompt import ANALYSIS_PROMPT_TEMPLATE, IMAGE_ONLY_PROMPT_TEMPLATE


class TestRetrievalBudgetConstants:
    """Verifies that production retrieval budget constants match approved specifications."""

    def test_image_only_budget(self):
        assert RETRIEVAL_BUDGET_IMAGE_ONLY == {
            "drug_dict": 2,
            "drugs_from_ocr": 2,
        }
        assert sum(RETRIEVAL_BUDGET_IMAGE_ONLY.values()) == 4
        assert "diseases" not in RETRIEVAL_BUDGET_IMAGE_ONLY
        assert "drugs" not in RETRIEVAL_BUDGET_IMAGE_ONLY

    def test_symptom_only_budget(self):
        assert RETRIEVAL_BUDGET_SYMPTOM_ONLY == {
            "diseases": 5,
            "drugs": 5,
        }
        assert sum(RETRIEVAL_BUDGET_SYMPTOM_ONLY.values()) == 10
        assert "drug_dict" not in RETRIEVAL_BUDGET_SYMPTOM_ONLY
        assert "drugs_from_ocr" not in RETRIEVAL_BUDGET_SYMPTOM_ONLY

    def test_combined_budget(self):
        assert RETRIEVAL_BUDGET_COMBINED == {
            "diseases": 2,
            "drugs": 1,
            "drug_dict": 1,
            "drugs_from_ocr": 2,
        }
        assert sum(RETRIEVAL_BUDGET_COMBINED.values()) == 6

    def test_scenario_registry(self):
        assert SCENARIO_RETRIEVAL_BUDGETS["IMAGE_ONLY"] == RETRIEVAL_BUDGET_IMAGE_ONLY
        assert SCENARIO_RETRIEVAL_BUDGETS["SYMPTOM_ONLY"] == RETRIEVAL_BUDGET_SYMPTOM_ONLY
        assert SCENARIO_RETRIEVAL_BUDGETS["COMBINED"] == RETRIEVAL_BUDGET_COMBINED


class TestScenarioRetrievalExecution:
    """Verifies exact per-channel limits, channel skipping, and safe handling in Pipeline.run."""

    def _setup_mock_pipeline(self, monkeypatch):
        pipeline = Pipeline()
        calls = []

        def mock_search_specific(index_name, text, top_k=5, **kwargs):
            calls.append({"index": index_name, "text": text, "top_k": top_k})
            return [(f"item_{index_name}_1", 0.95, {"name": f"Mock {index_name}"})]

        monkeypatch.setattr(pipeline.retriever, "search_specific", mock_search_specific)
        monkeypatch.setattr("app.core.generate_with_mode", lambda *args, **kwargs: "Mock LLM Response")
        monkeypatch.setattr("app.core.generate_with_mode_meta", lambda *args, **kwargs: ("Mock LLM Response", {"model": "mock"}))
        return pipeline, calls

    def test_image_only_exact_budget_and_channel_isolation(self, monkeypatch):
        """IMAGE_ONLY must retrieve 2 drug_dict + 2 drugs_from_ocr, and NEVER query diseases/drugs."""
        pipeline, calls = self._setup_mock_pipeline(monkeypatch)

        res = pipeline.run(
            user_text="",
            ocr_text_override="Tofacitinib Tablets IP 5 mg",
            analysis_intent="IMAGE_ONLY",
            llm_mode="offline",
        )

        # Verify channels called and their exact top_k
        call_map = {c["index"]: c["top_k"] for c in calls}
        assert "drug_dict" in call_map
        assert call_map["drug_dict"] == 2
        assert "drugs" in call_map  # drugs_from_ocr queries the 'drugs' index
        assert call_map["drugs"] == 2

        # Verify symptom channels were NOT called
        assert "diseases" not in call_map
        assert len(calls) == 2  # exactly 2 retrieval calls

        # Verify NOT_ASSESSED status
        report = res["card"]["structured_report"]
        assert report["suitability_state"] == "NOT_ASSESSED"

    def test_symptom_only_exact_budget_and_channel_isolation(self, monkeypatch):
        """SYMPTOM_ONLY must retrieve 5 diseases + 5 drugs, and NEVER query packaging OCR indexes."""
        pipeline, calls = self._setup_mock_pipeline(monkeypatch)

        res = pipeline.run(
            user_text="persistent dry cough and mild fever",
            ocr_text_override=None,
            analysis_intent="SYMPTOM_ONLY",
            llm_mode="offline",
        )

        call_map = {c["index"]: c["top_k"] for c in calls}
        assert call_map.get("diseases") == 5
        assert call_map.get("drugs") == 5
        assert "drug_dict" not in call_map
        assert len(calls) == 2  # exactly 2 retrieval calls

        report = res["card"]["structured_report"]
        assert report["suitability_state"] == "ASSESSED_WITH_LIMITATIONS"

    def test_combined_exact_budget_allocation(self, monkeypatch):
        """COMBINED must retrieve exactly: diseases=2, drugs=1, drug_dict=1, drugs_from_ocr=2 (total 6)."""
        pipeline, calls = self._setup_mock_pipeline(monkeypatch)

        res = pipeline.run(
            user_text="joint pain and stiffness in morning",
            ocr_text_override="Tofacitinib 5mg",
            llm_mode="offline",
            return_trace=True,
        )

        # Inspect all calls in order
        diseases_calls = [c for c in calls if c["index"] == "diseases"]
        drug_dict_calls = [c for c in calls if c["index"] == "drug_dict"]
        drugs_calls = [c for c in calls if c["index"] == "drugs"]

        assert len(diseases_calls) == 1
        assert diseases_calls[0]["top_k"] == 2

        assert len(drug_dict_calls) == 1
        assert drug_dict_calls[0]["top_k"] == 1

        # Two calls to 'drugs' index: 1 for symptom drugs (top_k=1), 1 for OCR candidate (top_k=2)
        assert len(drugs_calls) == 2
        symptom_drug_call = drugs_calls[0]
        ocr_drug_call = drugs_calls[1]

        assert symptom_drug_call["top_k"] == 1
        assert ocr_drug_call["top_k"] == 2

        total_chunks = diseases_calls[0]["top_k"] + symptom_drug_call["top_k"] + drug_dict_calls[0]["top_k"] + ocr_drug_call["top_k"]
        assert total_chunks == 6

        # Verify trace metadata
        assert res["trace"]["effective_settings"]["scenario"] == "COMBINED"
        assert res["trace"]["effective_settings"]["top_k"] == 6
        assert res["trace"]["effective_settings"]["retrieval_budget"] == RETRIEVAL_BUDGET_COMBINED

    def test_empty_retrieval_results_handled_safely(self, monkeypatch):
        """Verify pipeline handles None or empty retrieval results without exceptions."""
        pipeline = Pipeline()

        # Mock retriever returning empty list or None
        monkeypatch.setattr(pipeline.retriever, "search_specific", lambda *args, **kwargs: [])
        monkeypatch.setattr("app.core.generate_with_mode", lambda *args, **kwargs: "Mock LLM Response")
        monkeypatch.setattr("app.core.generate_with_mode_meta", lambda *args, **kwargs: ("Mock LLM Response", {"model": "mock"}))

        res = pipeline.run(
            user_text="severe fatigue",
            ocr_text_override="Unknown Drug XYZ",
            llm_mode="offline",
        )

        assert res is not None
        assert "card" in res
        assert "structured_report" in res["card"]
        assert res["card"]["structured_report"]["suitability_state"] == "ASSESSED_WITH_LIMITATIONS"

    def test_custom_channel_budgets_override(self, monkeypatch):
        """Verify optional channel_budgets parameter cleanly overrides defaults when supplied."""
        pipeline, calls = self._setup_mock_pipeline(monkeypatch)

        custom_budget = {"diseases": 3, "drugs": 2, "drug_dict": 2, "drugs_from_ocr": 3}
        res = pipeline.run(
            user_text="fever",
            ocr_text_override="Paracetamol 500mg",
            channel_budgets=custom_budget,
            llm_mode="offline",
            return_trace=True,
        )

        assert res["trace"]["effective_settings"]["retrieval_budget"] == custom_budget
        assert res["trace"]["effective_settings"]["top_k"] == 10


class TestStructuredSafetyPromptTemplate:
    """Verifies that ANALYSIS_PROMPT_TEMPLATE complies with all Task 2 & Task 3 requirements."""

    def test_section_header_present(self):
        assert "### Important Safety Warnings & Precautions" in ANALYSIS_PROMPT_TEMPLATE

    def test_mandatory_disclaimer_verbatim(self):
        disclaimer = (
            "No specific safety warnings were identified in the retrieved reference material. "
            "This does not establish that the medicine has no contraindications or adverse effects."
        )
        assert disclaimer in ANALYSIS_PROMPT_TEMPLATE

    def test_contraindication_vs_mismatch_distinction(self):
        assert "explicitly contraindicated" in ANALYSIS_PROMPT_TEMPLATE
        assert "not suitable" in ANALYSIS_PROMPT_TEMPLATE
        assert "suitable" in ANALYSIS_PROMPT_TEMPLATE
        assert "indication mismatch" in ANALYSIS_PROMPT_TEMPLATE

    def test_security_rules_preserved(self):
        assert "<USER_SYMPTOMS_TEXT>" in ANALYSIS_PROMPT_TEMPLATE
        assert "</USER_SYMPTOMS_TEXT>" in ANALYSIS_PROMPT_TEMPLATE
        assert "<OCR_MEDICINE_TEXT>" in ANALYSIS_PROMPT_TEMPLATE
        assert "</OCR_MEDICINE_TEXT>" in ANALYSIS_PROMPT_TEMPLATE
        assert "<CONTEXT_FOR_SYMPTOMS>" in ANALYSIS_PROMPT_TEMPLATE
        assert "</CONTEXT_FOR_SYMPTOMS>" in ANALYSIS_PROMPT_TEMPLATE
        assert "<CONTEXT_FOR_MEDICINE>" in ANALYSIS_PROMPT_TEMPLATE
        assert "</CONTEXT_FOR_MEDICINE>" in ANALYSIS_PROMPT_TEMPLATE
        assert "### ⚠️ Important Warning" in ANALYSIS_PROMPT_TEMPLATE

    def test_format_placeholders_valid(self):
        """Verify template string can be formatted with expected keys without KeyError."""
        formatted = ANALYSIS_PROMPT_TEMPLATE.format(
            user_text="test symptoms",
            ocr_text="test ocr",
            retrievals_for_user_text="user context",
            retrievals_for_ocr_text="ocr context",
        )
        assert "test symptoms" in formatted
        assert "test ocr" in formatted
        assert "### Important Safety Warnings & Precautions" in formatted
