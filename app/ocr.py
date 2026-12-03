# backend/ocr.py
import os
import time
from typing import List, Dict, Tuple
import numpy as np
import cv2

# PaddleOCR import - lazily imported inside get_ocr_model to prevent startup dependency failure
import threading

_ocr_model = None
_ocr_lock = threading.Lock()

# Maximum dimension (width or height) allowed for OCR inference to prevent
# native OpenMP / C++ tensor buffer crashes (SIGBUS / SIGSEGV) on macOS Apple Silicon.
OCR_MAX_DIMENSION = 1024


def resize_image_for_ocr(image_bgr: np.ndarray, max_dim: int = OCR_MAX_DIMENSION) -> Tuple[np.ndarray, float]:
    """
    Safely rescales an input image so its longest dimension does not exceed max_dim.
    Preserves exact aspect ratio and avoids zero-sized dimensions.
    Returns:
        (infer_image, scale_factor)
        - scale_factor == 1.0 means the image was below or equal to max_dim (no resize applied).
        - scale_factor < 1.0 means the image was downscaled.
        - Never upscales (scale_factor is never > 1.0).
    """
    if image_bgr is None or image_bgr.size == 0:
        raise ValueError("Cannot resize an empty or invalid image array.")

    h, w = image_bgr.shape[:2]
    if h <= 0 or w <= 0:
        raise ValueError(f"Invalid image dimensions: {w}x{h}")

    longest_side = max(h, w)
    if longest_side <= max_dim:
        return image_bgr, 1.0

    scale = float(max_dim) / float(longest_side)
    new_w = max(1, int(round(w * scale)))
    new_h = max(1, int(round(h * scale)))

    resized = cv2.resize(image_bgr, (new_w, new_h), interpolation=cv2.INTER_AREA)
    return resized, scale


def get_ocr_model():
    """Lazy initializer for PaddleOCR model. Reports initialization time on first call."""
    global _ocr_model
    if _ocr_model is None:
        with _ocr_lock:
            if _ocr_model is None:
                _t = time.perf_counter()
                from paddleocr import PaddleOCR
                _ocr_model = PaddleOCR(use_textline_orientation=True, lang='en')
                print(f"[OCR] PaddleOCR initialization: {time.perf_counter()-_t:.2f}s")
    return _ocr_model


def prewarm_ocr() -> bool:
    """
    Mandatory startup pre-warming for PaddleOCR.
    Executes a synthetic in-memory prediction to prime OpenMP thread pools
    and verify native C++ inference stability before Faster-Whisper is initialized.
    Does NOT perform disk I/O or create persistent artifacts.
    Raises RuntimeError if initialization or inference fails.
    """
    model = get_ocr_model()
    dummy = np.ones((64, 128, 3), dtype=np.uint8) * 255
    with _ocr_lock:
        res = model.predict(dummy)
    if res is None or len(res) == 0:
        raise RuntimeError("PaddleOCR synthetic pre-warm inference returned empty result.")
    return True


def extract_with_preview(img_path: str):
    """Run OCR on image and return (texts, preview_image_with_boxes)."""
    if not img_path or not os.path.exists(img_path):
        raise FileNotFoundError(f"Image not found: {img_path}")

    image = cv2.imread(img_path)
    if image is None or image.size == 0:
        raise FileNotFoundError(f"Image not found or can't be read: {img_path}")

    infer_image, scale = resize_image_for_ocr(image, max_dim=OCR_MAX_DIMENSION)

    model = get_ocr_model()
    with _ocr_lock:
        result = model.predict(infer_image)

    res = result[0] if (result and len(result) > 0) else {}
    dt_polys = res.get("dt_polys", [])
    rec_texts = res.get("rec_texts", [])

    image_rgb = cv2.cvtColor(image, cv2.COLOR_BGR2RGB)
    extracted_texts = []

    for box, text in zip(dt_polys, rec_texts):
        b_arr = np.array(box, dtype=np.float32)
        if scale != 1.0:
            b_arr = b_arr / scale
        pts = b_arr.astype(np.int32).reshape((-1, 1, 2))
        cv2.polylines(image_rgb, [pts], isClosed=True, color=(255, 0, 0), thickness=2)
        cv2.putText(image_rgb, text, tuple(pts[0][0]), cv2.FONT_HERSHEY_SIMPLEX,
                    0.5, (0, 255, 0), 1, cv2.LINE_AA)
        extracted_texts.append(text)

    return extracted_texts, cv2.cvtColor(image_rgb, cv2.COLOR_RGB2BGR)


def extract_text_from_image(image_path: str) -> Dict:
    """
    Extracts text and bounding boxes from an image using PaddleOCR.
    Downscales large images (longest side > 1024px) for C++ buffer stability on macOS ARM64,
    while scaling bounding boxes back to original image dimensions.
    Returns a dict: {
      "texts": [str, ...],
      "boxes": [np.ndarray(...), ...],
      "preview_image": np.ndarray (RGB)  # original resolution
    }
    """
    if not image_path or not os.path.exists(image_path):
        raise FileNotFoundError(f"Image not found: {image_path}")

    # Load original image for preview and resolution check
    image_bgr = cv2.imread(image_path)
    if image_bgr is None or image_bgr.size == 0:
        raise FileNotFoundError(f"Image not found or can't be read: {image_path}")

    infer_image, scale = resize_image_for_ocr(image_bgr, max_dim=OCR_MAX_DIMENSION)

    already_initialized = _ocr_model is not None
    model = get_ocr_model()
    if already_initialized:
        print("[OCR] PaddleOCR initialization: 0.00s (already initialized)")

    _t_infer = time.perf_counter()
    with _ocr_lock:
        result = model.predict(infer_image)
    _infer_ms = int((time.perf_counter() - _t_infer) * 1000)
    print(f"[OCR] PaddleOCR inference: {_infer_ms}ms (scale: {scale:.3f})")

    # result is typically a list per-image; we assume single image input
    res = result[0] if (result and len(result) > 0) else {}

    # rec_texts and dt_polys are keys in result element
    rec_texts = res.get("rec_texts", [])
    dt_polys = res.get("dt_polys", [])

    # Map bounding boxes back to the original full-resolution coordinate space
    boxes = []
    for b in dt_polys:
        b_arr = np.array(b, dtype=np.float32)
        if scale != 1.0:
            b_arr = b_arr / scale
        boxes.append(b_arr.astype(np.int32))

    # Keep original full-resolution image for preview (RGB)
    image_rgb = cv2.cvtColor(image_bgr, cv2.COLOR_BGR2RGB)

    print(f"[OCR] Text regions extracted: {len(rec_texts)}")
    output = {
        "texts": rec_texts,
        "boxes": boxes,
        "preview_image": image_rgb
    }
    if "rec_scores" in res:
        output["scores"] = [float(s) for s in res["rec_scores"]]
    return output


def ocr_text_join(texts: List[str]) -> str:
    """
    Join OCR texts into a single cleaned string for downstream embedding/retrieval.
    """
    # Basic join; keep order.
    return " ".join([t.strip() for t in texts if t and t.strip()])

