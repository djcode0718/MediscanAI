import os
import time
os.environ["KMP_DUPLICATE_LIB_OK"] = "TRUE"
# Note: OMP_NUM_THREADS must NOT be forced to "1" because PaddlePaddle's
# LCNet C++ tensor dispatching crashes with SIGSEGV (code 139) under OMP_NUM_THREADS=1.

import faiss

import math
import json
import pickle
import hashlib
import numpy as np
from typing import Dict, List, Tuple, Any, Optional
from app.utils import load_jsonl_to_dict, normalize_text
from app.embeddings import embed_texts

BASE = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DATA_DIR = os.path.join(BASE, "data")
INDEX_DIR = os.path.join(BASE, "indexes")

INDEX_FILES = {
    "diseases": os.path.join(INDEX_DIR, "diseases_faiss.index"),
    "drugs": os.path.join(INDEX_DIR, "drugs_faiss.index"),
    "drug_dict": os.path.join(INDEX_DIR, "drug_dict_faiss.index"),
}

JSONL_FILES = {
    "diseases": os.path.join(DATA_DIR, "diseases_faiss_data.jsonl"),
    "drugs": os.path.join(DATA_DIR, "drugs_faiss_data.jsonl"),
    "drug_dict": os.path.join(DATA_DIR, "drug_dict_faiss_data.jsonl"),
}
BM25_DIR = os.path.join(INDEX_DIR, "bm25")


def extract_text_for_bm25(index_name: str, record: dict) -> str:
    """
    Extract searchable text string from dynamic index dictionary objects.
    """
    if index_name == "diseases":
        chunk = record.get('chunk', {})
        disease = chunk.get('disease', '')
        symptoms = " ".join(chunk.get('symptoms', []))
        return f"{disease} {symptoms}"
    elif index_name == "drugs":
        brand = record.get('brand_name', '')
        generic = record.get('generic_name', '')
        substances = " ".join(record.get('substance_name', []))
        usage = record.get('indications_and_usage', '')
        return f"{brand} {generic} {substances} {usage}"
    elif index_name == "drug_dict":
        return record.get('drug_name', '')
    return str(record)


class BM25Index:
    def __init__(self, corpus: List[Dict[str, Any]], text_field_extractor, k1: float = 1.5, b: float = 0.75):
        """
        Pure-Python, self-contained implementation of the BM25 sparse vector scoring algorithm.
        """
        self.corpus = corpus
        self.k1 = k1
        self.b = b
        self.N = len(corpus)

        self.doc_lengths = []
        self.doc_term_freqs = []  # list of Dict[str, int]

        self.df = {}
        for doc in corpus:
            text = text_field_extractor(doc) or ""
            tokens = self._tokenize(text)
            self.doc_lengths.append(len(tokens))

            tf = {}
            for t in tokens:
                tf[t] = tf.get(t, 0) + 1
            self.doc_term_freqs.append(tf)

            for t in tf.keys():
                self.df[t] = self.df.get(t, 0) + 1

        self.avgdl = sum(self.doc_lengths) / self.N if self.N > 0 else 1.0

        # Calculate IDF values
        self.idf = {}
        for term, freq in self.df.items():
            self.idf[term] = math.log(1.0 + (self.N - freq + 0.5) / (freq + 0.5))

    def _tokenize(self, text: str) -> List[str]:
        from app.utils import normalize_text
        normalized = normalize_text(text)
        return [w for w in normalized.split() if w]

    def search(self, query: str, top_k: int = 5) -> List[Tuple[int, float]]:
        query_tokens = self._tokenize(query)
        if not query_tokens:
            return []

        scores = []
        for idx in range(self.N):
            score = 0.0
            tf_dict = self.doc_term_freqs[idx]
            doc_len = self.doc_lengths[idx]

            for token in query_tokens:
                if token not in tf_dict:
                    continue
                tf = tf_dict[token]
                idf = self.idf.get(token, 0.0)

                numerator = tf * (self.k1 + 1)
                denominator = tf + self.k1 * (1.0 - self.b + self.b * (doc_len / self.avgdl))
                score += idf * (numerator / denominator)

            scores.append((idx, score))

        scores.sort(key=lambda x: x[1], reverse=True)
        return scores[:top_k]

    def save(self, pkl_path: str, meta_path: str, metadata: dict) -> None:
        """
        Atomically saves the BM25 index and associated metadata to disk.
        Corpus dicts are cleared prior to serialization to avoid redundant disk storage.
        """
        os.makedirs(os.path.dirname(pkl_path), exist_ok=True)
        os.makedirs(os.path.dirname(meta_path), exist_ok=True)

        prev_corpus = self.corpus
        self.corpus = None
        try:
            tmp_pkl = pkl_path + ".tmp"
            with open(tmp_pkl, "wb") as f:
                pickle.dump(self, f, protocol=pickle.HIGHEST_PROTOCOL)
            os.replace(tmp_pkl, pkl_path)

            tmp_meta = meta_path + ".tmp"
            with open(tmp_meta, "w", encoding="utf-8") as f:
                json.dump(metadata, f, indent=2)
            os.replace(tmp_meta, meta_path)
        finally:
            self.corpus = prev_corpus

    @classmethod
    def load(cls, pkl_path: str) -> "BM25Index":
        """Loads a persisted BM25Index from a pickle file."""
        with open(pkl_path, "rb") as f:
            return pickle.load(f)

    @staticmethod
    def compute_fingerprint(jsonl_path: str) -> str:
        """Computes SHA256 hash of the corpus JSONL file for staleness and tamper detection."""
        if not os.path.exists(jsonl_path):
            raise FileNotFoundError(f"JSONL file not found for fingerprinting: {jsonl_path}")
        h = hashlib.sha256()
        with open(jsonl_path, "rb") as f:
            while chunk := f.read(1024 * 1024):
                h.update(chunk)
        return h.hexdigest()

    @staticmethod
    def check_freshness(name: str, jsonl_path: str, bm25_dir: str = None) -> Tuple[bool, str, Optional[Dict[str, Any]], str, str]:
        """
        Checks whether the persisted BM25 index matches the underlying JSONL file.
        Returns: (is_fresh, reason, metadata, pkl_path, meta_path)
        """
        if bm25_dir is None:
            bm25_dir = BM25_DIR
        pkl_path = os.path.join(bm25_dir, f"{name}_bm25.pkl")
        meta_path = os.path.join(bm25_dir, f"{name}_bm25_meta.json")

        if not os.path.exists(pkl_path):
            return False, f"Persisted index file '{pkl_path}' does not exist.", None, pkl_path, meta_path
        if not os.path.exists(meta_path):
            return False, f"Persisted metadata file '{meta_path}' does not exist.", None, pkl_path, meta_path

        try:
            with open(meta_path, "r", encoding="utf-8") as f:
                meta = json.load(f)
        except Exception as e:
            return False, f"Failed to parse metadata: {e}", None, pkl_path, meta_path

        stored_fingerprint = meta.get("corpus_fingerprint")
        if not stored_fingerprint:
            return False, "Metadata missing corpus_fingerprint.", meta, pkl_path, meta_path

        current_fingerprint = BM25Index.compute_fingerprint(jsonl_path)
        if current_fingerprint != stored_fingerprint:
            return False, f"Corpus changed (stored={stored_fingerprint[:8]}..., current={current_fingerprint[:8]}...).", meta, pkl_path, meta_path

        return True, "Fresh and matches corpus.", meta, pkl_path, meta_path


def rrf_fuse(faiss_results: List[Tuple[str, float, dict]], bm25_results: List[Tuple[str, float, dict]], k: int = 60) -> List[Tuple[str, float, dict]]:
    """
    Fuses rankings from FAISS (Euclidean/cosine distance) and BM25 using Reciprocal Rank Fusion.
    """
    scores = {}

    # Cosine/Euclidean distance from FAISS: lower score is closer (assumed sorted ascending)
    for rank, (key, score, obj) in enumerate(faiss_results, 1):
        if key not in scores:
            scores[key] = {'rrf_score': 0.0, 'obj': obj}
        scores[key]['rrf_score'] += 1.0 / (k + rank)

    # BM25 scores: higher score is better (assumed sorted descending)
    for rank, (key, score, obj) in enumerate(bm25_results, 1):
        if key not in scores:
            scores[key] = {'rrf_score': 0.0, 'obj': obj}
        scores[key]['rrf_score'] += 1.0 / (k + rank)

    fused_results = []
    for key, val in scores.items():
        fused_results.append((key, val['rrf_score'], val['obj']))

    fused_results.sort(key=lambda x: x[1], reverse=True)
    return fused_results


import threading

class CrossEncoderReranker:
    def __init__(self, model_name: str = "cross-encoder/ms-marco-MiniLM-L-6-v2"):
        self.model = None
        self.model_name = model_name
        self._lock = threading.Lock()

    def load_model(self):
        with self._lock:
            if self.model is None:
                from sentence_transformers import CrossEncoder
                print(f"🎙️ Loading Cross-Encoder Model '{self.model_name}'...")
                self.model = CrossEncoder(self.model_name, device="cpu")

    def rerank(self, query: str, candidates: List[Tuple[str, float, dict]], index_name: str, top_k: int = 5) -> List[Tuple[str, float, dict]]:
        if not candidates:
            return []

        self.load_model()
        pairs = []
        for key, score, obj in candidates:
            doc_text = extract_text_for_bm25(index_name, obj)
            pairs.append((query, doc_text))

        with self._lock:
            scores = self.model.predict(pairs)

        reranked = []
        for idx, (key, score, obj) in enumerate(candidates):
            reranked.append((key, float(scores[idx]), obj))

        reranked.sort(key=lambda x: x[1], reverse=True)
        return reranked[:top_k]


class FaissIndexWrapper:
    def __init__(self, index_path: str, jsonl_path: str, id_key: str = None):
        """
        Loads FAISS index + JSONL mapping.
        """
        self.index_path = index_path
        self.jsonl_path = jsonl_path
        self.id_key = id_key

        if not os.path.exists(index_path):
            raise FileNotFoundError(f"FAISS index not found: {index_path}")
        if not os.path.exists(jsonl_path):
            raise FileNotFoundError(f"JSONL file not found: {jsonl_path}")

        self.id_to_obj = load_jsonl_to_dict(jsonl_path, id_key=id_key)
        self.index = faiss.read_index(index_path)
        self.dim = getattr(self.index, "d", None)

    def search(self, query_embedding: np.ndarray, top_k: int = 3) -> List[Tuple[str, float, dict]]:
        """
        Search the index using a single query embedding (1D array).
        Returns list of (obj_key, score, obj_dict)
        """
        if query_embedding.ndim == 1:
            q = query_embedding.reshape(1, -1).astype("float32")
        else:
            q = query_embedding.astype("float32")

        distances, indices = self.index.search(q, top_k)
        results = []
        for dist, idx in zip(distances[0], indices[0]):
            if idx < 0:
                continue
            try:
                keys = list(self.id_to_obj.keys())
                key = keys[idx] if idx < len(keys) else f"line_{idx}"
                obj = self.id_to_obj.get(key, {})
            except Exception:
                key = f"line_{idx}"
                obj = self.id_to_obj.get(key, {})
            results.append((key, float(dist), obj))
        return results


class MultiRetriever:
    def __init__(self, indexes_config: Dict[str, Dict[str, str]] = None):
        """
        Manages indexes for FAISS and BM25, and coordinates Rank Fusion and Reranking.
        """
        self.idx_wrappers = {}

        if indexes_config is None:
            indexes_config = {
                "diseases": {"index_path": INDEX_FILES["diseases"], "jsonl_path": JSONL_FILES["diseases"], "id_key": "id"},
                "drugs": {"index_path": INDEX_FILES["drugs"], "jsonl_path": JSONL_FILES["drugs"], "id_key": "id"},
                "drug_dict": {"index_path": INDEX_FILES["drug_dict"], "jsonl_path": JSONL_FILES["drug_dict"], "id_key": "id"},
            }

        # --- FAISS index + JSONL loading ---
        _t0 = time.perf_counter()
        for name, cfg in indexes_config.items():
            _ti = time.perf_counter()
            self.idx_wrappers[name] = FaissIndexWrapper(cfg["index_path"], cfg["jsonl_path"], cfg.get("id_key"))
            _records = len(self.idx_wrappers[name].id_to_obj)
            print(f"[STARTUP] FAISS index '{name}': {time.perf_counter()-_ti:.2f}s ({_records} records)")
        print(f"[STARTUP] FAISS total (all indexes): {time.perf_counter()-_t0:.2f}s")

        # --- BM25 index loading / construction ---
        self.bm25_indexes = {}
        _t_bm25 = time.perf_counter()
        os.makedirs(BM25_DIR, exist_ok=True)

        for name, wrapper in self.idx_wrappers.items():
            _ti = time.perf_counter()
            jsonl_path = indexes_config[name]["jsonl_path"]
            is_fresh, reason, meta, pkl_path, meta_path = BM25Index.check_freshness(name, jsonl_path, BM25_DIR)

            if is_fresh:
                self.bm25_indexes[name] = BM25Index.load(pkl_path)
                print(f"[STARTUP] BM25 index '{name}': loaded persisted index in {time.perf_counter()-_ti:.2f}s ({self.bm25_indexes[name].N} docs, persistent)")
            else:
                print(f"[STARTUP] BM25 index '{name}': cache miss ({reason}). Building index...")
                corpus = list(wrapper.id_to_obj.values())
                extractor = lambda rec, idx_name=name: extract_text_for_bm25(idx_name, rec)
                idx = BM25Index(corpus, extractor)
                self.bm25_indexes[name] = idx

                # Persist to disk atomically
                metadata = {
                    "index_name": name,
                    "corpus_file": jsonl_path,
                    "corpus_fingerprint": BM25Index.compute_fingerprint(jsonl_path),
                    "doc_count": len(corpus),
                    "k1": idx.k1,
                    "b": idx.b,
                    "avgdl": idx.avgdl,
                    "vocab_size": len(idx.df),
                    "built_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                    "version": "1.0",
                }
                idx.save(pkl_path, meta_path, metadata)
                print(f"[STARTUP] BM25 index '{name}': built & persisted in {time.perf_counter()-_ti:.2f}s ({len(corpus)} docs)")

        print(f"[STARTUP] BM25 total (all indexes): {time.perf_counter()-_t_bm25:.2f}s")
        print("   ↳ BM25 indexes ready.")

        # --- CrossEncoder model loading ---
        _t_ce = time.perf_counter()
        self.reranker = CrossEncoderReranker()
        self.reranker.load_model()
        print(f"[STARTUP] CrossEncoder model: {time.perf_counter()-_t_ce:.2f}s")

    def search_specific(
        self,
        index_name: str,
        text: str,
        top_k: int = 3,
        *,
        candidate_pool_size: int = None,
        rerank_depth: int = None,
        debug: dict = None,
    ) -> List[Tuple[str, float, dict]]:
        """
        Given text, compute embedding and run search on a single, specific index.

        Optional experiment parameters (defaults reproduce the original behavior exactly):
          candidate_pool_size: depth of the dense and BM25 candidate lists (default max(15, 3*top_k)).
          rerank_depth: number of RRF-fused candidates passed to the cross-encoder
                        (default = candidate_pool_size).
          debug: if a dict is supplied, per-stage (key, score) lists are recorded in it.
        """

        if index_name not in self.idx_wrappers:
            raise ValueError(f"Index '{index_name}' not found in retriever configuration.")

        _t_embed = time.perf_counter()
        norm = normalize_text(text)
        emb = embed_texts([norm])[0].astype("float32")
        _embed_ms = int((time.perf_counter() - _t_embed) * 1000)

        wrapper = self.idx_wrappers[index_name]

        # 1. Retrieve candidates via Dense Vector Search
        if candidate_pool_size is None:
            candidate_pool_size = max(15, top_k * 3)
        _t_faiss = time.perf_counter()
        dense_results = wrapper.search(emb, top_k=candidate_pool_size)
        _faiss_ms = int((time.perf_counter() - _t_faiss) * 1000)

        # 2. Retrieve candidates via Sparse BM25 Search
        bm25_index = self.bm25_indexes[index_name]
        _t_bm25 = time.perf_counter()
        bm25_raw = bm25_index.search(text, top_k=candidate_pool_size)
        _bm25_ms = int((time.perf_counter() - _t_bm25) * 1000)

        bm25_results = []
        keys = list(wrapper.id_to_obj.keys())
        for doc_idx, score in bm25_raw:
            key = keys[doc_idx]
            obj = wrapper.id_to_obj[key]
            bm25_results.append((key, score, obj))

        # 3. Fuse Ranks using RRF
        _t_rrf = time.perf_counter()
        fused_candidates = rrf_fuse(dense_results, bm25_results)
        _rrf_ms = int((time.perf_counter() - _t_rrf) * 1000)

        # 4. Rerank using Cross-Encoder
        rerank_pool = fused_candidates[: (rerank_depth if rerank_depth is not None else candidate_pool_size)]
        _t_rerank = time.perf_counter()
        final_results = self.reranker.rerank(text, rerank_pool, index_name, top_k=top_k)
        _rerank_ms = int((time.perf_counter() - _t_rerank) * 1000)

        if debug is not None:
            debug.update({
                "index": index_name,
                "candidate_pool_size": candidate_pool_size,
                "rerank_depth": len(rerank_pool),
                "top_k": top_k,
                "dense": [(str(k), float(s)) for k, s, _ in dense_results],
                "bm25": [(str(k), float(s)) for k, s, _ in bm25_results],
                "fused": [(str(k), float(s)) for k, s, _ in fused_candidates],
                "reranked": [(str(k), float(s)) for k, s, _ in final_results],
                "timings_ms": {"embed": _embed_ms, "faiss": _faiss_ms, "bm25": _bm25_ms,
                               "rrf": _rrf_ms, "rerank": _rerank_ms},
            })

        print(
            f"[RETRIEVAL] index={index_name!r} "
            f"embed={_embed_ms}ms faiss={_faiss_ms}ms bm25={_bm25_ms}ms "
            f"rrf={_rrf_ms}ms rerank={_rerank_ms}ms "
            f"candidates_in={len(rerank_pool)} results_out={len(final_results)}"
        )

        return final_results

    def search_all(self, text: str, top_k: int = 3) -> Dict[str, List[Tuple[str, float, dict]]]:
        """
        Given text, compute embedding and run search on all indexes.
        """
        out = {}
        for name in self.idx_wrappers.keys():
            out[name] = self.search_specific(name, text, top_k=top_k)
        return out
