import os
import tempfile
import json
import pytest
from app.retriever import (
    JSONL_FILES,
    INDEX_DIR,
    BM25_DIR,
    BM25Index,
    extract_text_for_bm25,
)
from app.utils import load_jsonl_to_dict


def test_bm25_fingerprint_consistency():
    """Verify that SHA256 fingerprint computation is deterministic and reproducible."""
    fp1 = BM25Index.compute_fingerprint(JSONL_FILES["diseases"])
    fp2 = BM25Index.compute_fingerprint(JSONL_FILES["diseases"])
    assert fp1 == fp2
    assert len(fp1) == 64


def test_bm25_freshness_detection():
    """Verify that check_freshness recognizes fresh persisted indexes and detects stale/missing files."""
    # Diseases index should be fresh
    is_fresh, reason, meta, pkl_path, meta_path = BM25Index.check_freshness("diseases", JSONL_FILES["diseases"])
    assert is_fresh is True
    assert meta is not None
    assert meta["doc_count"] == 3411

    # Non-existent index name should report missing
    is_fresh_fake, reason_fake, _, _, _ = BM25Index.check_freshness("nonexistent_index", JSONL_FILES["diseases"])
    assert is_fresh_fake is False
    assert "does not exist" in reason_fake


def test_bm25_atomic_save_and_load():
    """Verify atomic persistence and reload from disk."""
    records = list(load_jsonl_to_dict(JSONL_FILES["diseases"], id_key="id").values())[:100]
    idx = BM25Index(records, lambda r: extract_text_for_bm25("diseases", r))

    with tempfile.TemporaryDirectory() as tmpdir:
        pkl_path = os.path.join(tmpdir, "test_bm25.pkl")
        meta_path = os.path.join(tmpdir, "test_bm25_meta.json")

        meta = {"doc_count": len(records), "test": True}
        idx.save(pkl_path, meta_path, meta)

        assert os.path.exists(pkl_path)
        assert os.path.exists(meta_path)
        assert not os.path.exists(pkl_path + ".tmp")
        assert not os.path.exists(meta_path + ".tmp")

        loaded = BM25Index.load(pkl_path)
        assert loaded.N == len(records)
        assert loaded.avgdl == idx.avgdl
        assert loaded.idf == idx.idf


def test_bm25_query_parity_persisted_vs_inmemory():
    """Verify exact parity in ranking and scores between in-memory and persisted BM25."""
    records = list(load_jsonl_to_dict(JSONL_FILES["diseases"], id_key="id").values())[:200]
    in_memory = BM25Index(records, lambda r: extract_text_for_bm25("diseases", r))

    with tempfile.TemporaryDirectory() as tmpdir:
        pkl_path = os.path.join(tmpdir, "parity_test.pkl")
        meta_path = os.path.join(tmpdir, "parity_meta.json")
        in_memory.save(pkl_path, meta_path, {"count": 200})

        persisted = BM25Index.load(pkl_path)

        queries = ["fever and sore throat", "headache nausea", "chest pain shortness of breath"]
        for q in queries:
            res_mem = in_memory.search(q, top_k=5)
            res_disk = persisted.search(q, top_k=5)
            assert len(res_mem) == len(res_disk)
            for (idx_m, score_m), (idx_d, score_d) in zip(res_mem, res_disk):
                assert idx_m == idx_d
                assert abs(score_m - score_d) < 1e-6
