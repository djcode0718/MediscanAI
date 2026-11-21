import sys
import os
import tempfile
import types

sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

# Compatibility shims for paddlex on environments with modern langchain
try:
    import langchain_community.docstore.document
    import langchain_text_splitters
    m1 = types.ModuleType("langchain.docstore")
    m1.document = langchain_community.docstore.document
    sys.modules["langchain.docstore"] = m1
    sys.modules["langchain.docstore.document"] = langchain_community.docstore.document
    sys.modules["langchain.text_splitter"] = langchain_text_splitters
except ImportError:
    pass

import cv2
import numpy as np
from app import ocr


def generate_synthetic_medicine_label(output_path: str) -> str:
    """
    Generates a deterministic, fictitious medicine label image for testing OCR ingestion.
    Contains strictly fictional test text; contains no real patient data or commercial branding.
    """
    img = np.full((400, 800, 3), 255, dtype=np.uint8)

    # Blue header border
    cv2.rectangle(img, (10, 10), (790, 390), (0, 0, 150), 3)
    cv2.putText(img, "FICTIONAL PHARMA - RX SPECIMEN", (40, 60), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (150, 0, 0), 2)
    cv2.putText(img, "MEDISCAN SYNTHETIC RX 500MG", (40, 130), cv2.FONT_HERSHEY_SIMPLEX, 1.1, (0, 0, 0), 3)
    cv2.putText(img, "ACTIVE: FICTITIOUS HYDROCHLORIDE 500 MG", (40, 190), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 0, 0), 2)
    cv2.putText(img, "DOSAGE: TAKE 1 TABLET DAILY WITH WATER", (40, 240), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 0, 0), 2)
    cv2.putText(img, "CAUTION: FOR TESTING PURPOSES ONLY", (40, 300), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 0, 180), 2)
    cv2.putText(img, "LOT: SYN-2026-TEST  EXP: 12/2099", (40, 350), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (80, 80, 80), 1)

    cv2.imwrite(output_path, img)
    return output_path


def run_test(image_path: str, show_preview: bool = False):
    """Runs OCR extraction on the provided image and asserts text was successfully extracted."""
    texts, preview_img = ocr.extract_with_preview(image_path)

    print("\n=== OCR Extracted Texts ===")
    for t in texts:
        print(t)

    assert len(texts) > 0, "OCR extraction failed: 0 text lines extracted from image."
    full_extracted = " ".join(texts).upper()
    assert "MEDISCAN" in full_extracted or "SYNTHETIC" in full_extracted or "500MG" in full_extracted, (
        f"OCR extraction failed to find expected synthetic label tokens: {texts}"
    )

    if show_preview:
        save_path = os.path.join(tempfile.gettempdir(), "ocr_preview_debug.jpg")
        cv2.imwrite(save_path, preview_img)
        print(f"\nPreview with bounding boxes saved to: {save_path}")

    return texts


def test_ocr_synthetic_extraction():
    """Pytest test case verifying OCR extraction on a deterministic synthetic image."""
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = tmp.name

    try:
        generate_synthetic_medicine_label(tmp_path)
        texts = run_test(tmp_path, show_preview=False)
        assert len(texts) >= 3, f"Expected at least 3 extracted text lines, got {len(texts)}"
    finally:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)


# --- Focused OCR Resolution & Safety Regression Tests ---

def test_resize_image_below_threshold():
    """Images below OCR_MAX_DIMENSION (1024px) must not be resized or modified."""
    img = np.zeros((600, 800, 3), dtype=np.uint8)
    resized, scale = ocr.resize_image_for_ocr(img, max_dim=1024)
    assert scale == 1.0
    assert resized.shape == (600, 800, 3)
    assert np.array_equal(resized, img)


def test_resize_image_exactly_at_threshold():
    """Images exactly at OCR_MAX_DIMENSION (1024px) must remain untouched with scale 1.0."""
    img = np.zeros((768, 1024, 3), dtype=np.uint8)
    resized, scale = ocr.resize_image_for_ocr(img, max_dim=1024)
    assert scale == 1.0
    assert resized.shape == (768, 1024, 3)


def test_resize_image_above_threshold_landscape():
    """Landscape image above threshold (e.g. 2048x1536) must scale to 1024 max dimension preserving aspect ratio."""
    img = np.zeros((1536, 2048, 3), dtype=np.uint8)
    resized, scale = ocr.resize_image_for_ocr(img, max_dim=1024)
    assert scale == 0.5
    assert resized.shape[1] == 1024
    assert resized.shape[0] == 768
    orig_aspect = 2048.0 / 1536.0
    new_aspect = float(resized.shape[1]) / float(resized.shape[0])
    assert abs(orig_aspect - new_aspect) < 0.01


def test_resize_image_above_threshold_portrait():
    """Portrait image above threshold (e.g. 1536x2048) must scale to 1024 max dimension preserving aspect ratio."""
    img = np.zeros((2048, 1536, 3), dtype=np.uint8)
    resized, scale = ocr.resize_image_for_ocr(img, max_dim=1024)
    assert scale == 0.5
    assert resized.shape[0] == 1024
    assert resized.shape[1] == 768
    orig_aspect = 1536.0 / 2048.0
    new_aspect = float(resized.shape[1]) / float(resized.shape[0])
    assert abs(orig_aspect - new_aspect) < 0.01


def test_resize_image_never_upscales():
    """Small image must never be upscaled even with larger max_dim."""
    img = np.zeros((200, 300, 3), dtype=np.uint8)
    resized, scale = ocr.resize_image_for_ocr(img, max_dim=1024)
    assert scale == 1.0
    assert resized.shape == (200, 300, 3)


def test_resize_image_invalid_and_empty():
    """Empty or None image arrays must raise ValueError."""
    import pytest
    with pytest.raises(ValueError, match="Cannot resize an empty or invalid image array"):
        ocr.resize_image_for_ocr(None, max_dim=1024)

    empty_img = np.zeros((0, 0, 3), dtype=np.uint8)
    with pytest.raises(ValueError, match="Cannot resize an empty or invalid image array"):
        ocr.resize_image_for_ocr(empty_img, max_dim=1024)


def test_extract_text_missing_image_path():
    """Non-existent image paths must raise FileNotFoundError."""
    import pytest
    with pytest.raises(FileNotFoundError):
        ocr.extract_text_from_image("/non/existent/path/image.jpg")

    with pytest.raises(FileNotFoundError):
        ocr.extract_with_preview("/non/existent/path/image.jpg")


def test_ocr_bounding_box_rescaling():
    """Verify that bounding boxes on a downscaled image are mapped back to original coordinate space."""
    # Create a 2000x1000 structured label with text extending past pixel x=1500
    img = np.full((1000, 2000, 3), 255, dtype=np.uint8)
    cv2.rectangle(img, (20, 20), (1980, 980), (0, 0, 150), 4)
    cv2.putText(img, "MEDISCAN SYNTHETIC RX 500MG", (100, 300), cv2.FONT_HERSHEY_SIMPLEX, 2.0, (0, 0, 0), 4)
    cv2.putText(img, "ACTIVE: HYDROCHLORIDE 500MG SPECIMEN", (100, 500), cv2.FONT_HERSHEY_SIMPLEX, 1.5, (0, 0, 0), 3)
    cv2.putText(img, "RIGHT SIDE PACKAGING DETAIL PAST 1500PX", (1000, 700), cv2.FONT_HERSHEY_SIMPLEX, 1.5, (0, 0, 0), 3)

    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = tmp.name

    try:
        cv2.imwrite(tmp_path, img)
        res = ocr.extract_text_from_image(tmp_path)
        assert len(res["texts"]) > 0
        all_text = " ".join(res["texts"]).upper()
        assert "MEDISCAN" in all_text or "SYNTHETIC" in all_text

        # At least one bounding box must have x coordinates > 1200 (original 2000px space, proving rescale from <= 1024)
        boxes = res["boxes"]
        assert len(boxes) > 0
        max_x = max(box[:, 0].max() for box in boxes)
        assert max_x > 1200, f"Expected box in original coordinate space (> 1200), got max_x={max_x}"

        # Preview image must retain original full resolution
        assert res["preview_image"].shape == (1000, 2000, 3)
    finally:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)


if __name__ == "__main__":
    print("--- Running OCR Test with Synthetic Fictitious Label ---")
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_path = tmp.name

    try:
        generate_synthetic_medicine_label(tmp_path)
        print(f"Created temporary synthetic label at: {tmp_path}")
        extracted = run_test(tmp_path, show_preview=False)
        print(f"\n✅ OCR Test Successfully Extracted {len(extracted)} lines.")
    finally:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)
            print(f"Cleaned up temporary synthetic label at: {tmp_path}")


