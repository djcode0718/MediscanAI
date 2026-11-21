#!/usr/bin/env python3
"""
MediScanAI — BM25 Index Persistence & Build Tool
Builds, validates, and benchmarks persistent BM25 sparse vector indexes
for diseases, drugs, and drug_dict corpora.
"""

import os
import sys
import time
import argparse
import json

# Ensure project root is on PYTHONPATH
BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if BASE_DIR not in sys.path:
    sys.path.insert(0, BASE_DIR)

from app.retriever import (
    JSONL_FILES,
    INDEX_DIR,
    BM25_DIR,
    BM25Index,
    extract_text_for_bm25,
)
from app.utils import load_jsonl_to_dict


def build_or_check_index(name: str, force: bool = False, check_only: bool = False) -> dict:
    if name not in JSONL_FILES:
        raise ValueError(f"Unknown index name '{name}'. Expected one of {list(JSONL_FILES.keys())}")

    jsonl_path = JSONL_FILES[name]
    os.makedirs(BM25_DIR, exist_ok=True)
    is_fresh, reason, meta, pkl_path, meta_path = BM25Index.check_freshness(name, jsonl_path, BM25_DIR)

    if check_only:
        print(f"\n[{name.upper()}] Status:")
        print(f"  Fresh:       {is_fresh} ({reason})")
        print(f"  Pickle Path: {pkl_path} (exists={os.path.exists(pkl_path)})")
        if os.path.exists(pkl_path):
            print(f"  File Size:   {os.path.getsize(pkl_path) / (1024*1024):.2f} MB")
        if meta:
            print(f"  Docs:        {meta.get('doc_count')}")
            print(f"  Vocab Size:  {meta.get('vocab_size')}")
            print(f"  Built At:    {meta.get('built_at')}")
        return {"name": name, "fresh": is_fresh, "reason": reason, "meta": meta}

    if is_fresh and not force:
        print(f"\n[{name.upper()}] Persisted index is up to date (fingerprint matches). Use --force to rebuild.")
        t0 = time.perf_counter()
        idx = BM25Index.load(pkl_path)
        t_load = (time.perf_counter() - t0) * 1000
        size_mb = os.path.getsize(pkl_path) / (1024 * 1024)
        print(f"  Loaded {idx.N} documents in {t_load:.1f}ms ({size_mb:.2f} MB).")
        return {"name": name, "status": "loaded", "load_ms": t_load, "size_mb": size_mb}

    print(f"\n[{name.upper()}] Building persistent BM25 index...")
    print(f"  Loading corpus from {jsonl_path}...")
    t0_load = time.perf_counter()
    corpus_dict = load_jsonl_to_dict(jsonl_path, id_key="id")
    corpus = list(corpus_dict.values())
    t_load_corpus = time.perf_counter() - t0_load
    print(f"  Loaded {len(corpus)} corpus records in {t_load_corpus:.2f}s.")

    print(f"  Tokenizing and building BM25 statistics...")
    t0_build = time.perf_counter()
    extractor = lambda rec, idx_name=name: extract_text_for_bm25(idx_name, rec)
    idx = BM25Index(corpus, extractor)
    t_build = time.perf_counter() - t0_build
    print(f"  Built BM25 in {t_build:.2f}s (avgdl={idx.avgdl:.2f}, vocab={len(idx.df)} terms).")

    print(f"  Computing SHA256 corpus fingerprint...")
    fingerprint = BM25Index.compute_fingerprint(jsonl_path)

    metadata = {
        "index_name": name,
        "corpus_file": jsonl_path,
        "corpus_fingerprint": fingerprint,
        "doc_count": len(corpus),
        "k1": idx.k1,
        "b": idx.b,
        "avgdl": idx.avgdl,
        "vocab_size": len(idx.df),
        "built_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "version": "1.0",
    }

    print(f"  Atomically saving to {pkl_path} and {meta_path}...")
    t0_save = time.perf_counter()
    idx.save(pkl_path, meta_path, metadata)
    t_save = (time.perf_counter() - t0_save) * 1000
    size_mb = os.path.getsize(pkl_path) / (1024 * 1024)
    print(f"  Saved in {t_save:.1f}ms. Size on disk: {size_mb:.2f} MB.")

    # Parity verification
    print(f"  Verifying reload from disk...")
    t0_reload = time.perf_counter()
    loaded_idx = BM25Index.load(pkl_path)
    t_reload = (time.perf_counter() - t0_reload) * 1000
    print(f"  Reloaded successfully in {t_reload:.1f}ms.")

    return {
        "name": name,
        "status": "built_and_saved",
        "docs": len(corpus),
        "build_seconds": t_build,
        "reload_ms": t_reload,
        "size_mb": size_mb,
    }


def main():
    parser = argparse.ArgumentParser(description="MediScanAI BM25 Index Build & Persistence Tool")
    parser.add_argument(
        "--indexes",
        nargs="+",
        default=["diseases", "drugs", "drug_dict"],
        choices=["diseases", "drugs", "drug_dict"],
        help="Indexes to build or inspect (default: all three)"
    )
    parser.add_argument("--force", action="store_true", help="Force rebuild even if valid persisted index exists")
    parser.add_argument("--check", action="store_true", help="Inspect index status and freshness without rebuilding")

    args = parser.parse_args()

    print("=" * 60)
    print("MediScanAI — BM25 Index Persistence Utility")
    print(f"Target Indexes: {args.indexes}")
    print(f"Base Directory: {BASE_DIR}")
    print(f"BM25 Directory: {BM25_DIR}")
    print("=" * 60)

    total_start = time.perf_counter()
    results = []
    for name in args.indexes:
        res = build_or_check_index(name, force=args.force, check_only=args.check)
        results.append(res)

    total_time = time.perf_counter() - total_start
    print("\n" + "=" * 60)
    print(f"Execution complete in {total_time:.2f}s.")
    print("=" * 60)


if __name__ == "__main__":
    main()
