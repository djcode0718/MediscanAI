import os
import sys
import time
import subprocess
import json
from app.ocr import extract_text_from_image, ocr_text_join
from app.medicine_extractor import extract_medicine_candidates

GROUND_TRUTH = """Facitinib
Tofacitinib Tablets IP 5mg
Each film coated tablet contains:
Tofacitinib Citrate IP
equivalent to Tofacitinib 5 mg
Precise Biopharma Pvt. Ltd.
Tricos Dermatologics Pvt. Ltd.
BATCH No.: PBT026102
MFG. DATE: 02/2026
EXPIRY DATE: 01/2028
MRP.RS. 182.81 / 10 TABS. INCL. OF ALL TAXES"""

TARGET_FIELDS = {
    "brand_name": "Facitinib",
    "active_ingredient": "Tofacitinib",
    "strength": "5mg",
    "dosage_form": "Tablets",
    "composition": "Each film coated tablet contains: Tofacitinib Citrate IP equivalent to Tofacitinib",
    "manufacturer": "Precise Biopharma Pvt. Ltd.",
    "expiry_date": "01/2028"
}

def levenshtein_chars(s1, s2):
    if len(s1) > len(s2):
        s1, s2 = s2, s1
    distances = range(len(s1) + 1)
    for i2, c2 in enumerate(s2):
        distances_ = [i2+1]
        for i1, c1 in enumerate(s1):
            if c1 == c2:
                distances_.append(distances[i1])
            else:
                distances_.append(1 + min((distances[i1], distances[i1 + 1], distances_[-1])))
        distances = distances_
    return distances[-1]

def levenshtein_words(s1_words, s2_words):
    if len(s1_words) > len(s2_words):
        s1_words, s2_words = s2_words, s1_words
    distances = range(len(s1_words) + 1)
    for i2, w2 in enumerate(s2_words):
        distances_ = [i2+1]
        for i1, w1 in enumerate(s1_words):
            if w1 == w2:
                distances_.append(distances[i1])
            else:
                distances_.append(1 + min((distances[i1], distances[i1 + 1], distances_[-1])))
        distances = distances_
    return distances[-1]

def compute_cer_wer(gt: str, pred: str):
    import re
    # Clean text to alphanumeric + basic punctuation
    def clean(t):
        return re.sub(r'\s+', ' ', t).strip().lower()

    gt_c = clean(gt)
    pred_c = clean(pred)

    char_dist = levenshtein_chars(gt_c, pred_c)
    cer = char_dist / max(len(gt_c), 1)

    gt_words = gt_c.split()
    pred_words = pred_c.split()
    word_dist = levenshtein_words(gt_words, pred_words)
    wer = word_dist / max(len(gt_words), 1)

    return cer, wer

def run_apple_vision_on_file(image_path: str):
    swift_script = f"""
import Foundation
import Vision
import AppKit

guard let image = NSImage(contentsOfFile: "{image_path}"),
      let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {{
    fputs("Failed to load image\\n", stderr)
    exit(1)
}}

let startTime = CFAbsoluteTimeGetCurrent()
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false

let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
try? handler.perform([request])
let durationMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)

guard let results = request.results else {{ exit(0) }}
var lines: [String] = []
for obs in results {{
    if let cand = obs.topCandidates(1).first {{
        lines.append(cand.string)
    }}
}}

let output: [String: Any] = [
    "duration_ms": durationMs,
    "lines_count": lines.count,
    "raw_text": lines.joined(separator: "\\n")
]

if let data = try? JSONSerialization.data(withJSONObject: output, options: []),
   let jsonStr = String(data: data, encoding: .utf8) {{
    print(jsonStr)
}}
"""
    t0 = time.perf_counter()
    res = subprocess.run(["swift", "-"], input=swift_script, capture_output=True, text=True, check=True)
    out = json.loads(res.stdout.strip())
    total_latency_ms = int((time.perf_counter() - t0) * 1000)
    out["total_latency_ms"] = total_latency_ms
    return out

def run_paddleocr_on_file(image_path: str):
    t0 = time.perf_counter()
    ocr_res = extract_text_from_image(image_path)
    total_latency_ms = int((time.perf_counter() - t0) * 1000)
    raw_text = ocr_text_join(ocr_res.get("texts", []))
    return {
        "duration_ms": total_latency_ms,
        "raw_text": raw_text,
        "texts": ocr_res.get("texts", []),
        "scores": ocr_res.get("scores", [])
    }

def evaluate_fields(raw_text: str):
    raw_lower = raw_text.lower()
    med = extract_medicine_candidates(raw_text)

    results = {}
    # 1. Brand name
    results["brand_name"] = {
        "expected": "Facitinib",
        "extracted": med.get("brand_name"),
        "found_in_raw": "facitinib" in raw_lower
    }
    # 2. Active ingredient
    results["active_ingredient"] = {
        "expected": "Tofacitinib",
        "extracted": med.get("active_ingredient"),
        "found_in_raw": "tofacitinib" in raw_lower
    }
    # 3. Strength
    results["strength"] = {
        "expected": "5mg",
        "extracted": med.get("strength"),
        "found_in_raw": "5mg" in raw_lower.replace(" ", "") or "5 mg" in raw_lower
    }
    # 4. Dosage form
    results["dosage_form"] = {
        "expected": "Tablets",
        "extracted": med.get("dosage_form"),
        "found_in_raw": "tablets" in raw_lower or "tablet" in raw_lower
    }
    # 5. Composition clause
    has_comp = ("each film coated" in raw_lower or "citrate ip" in raw_lower or "coated tablet contains" in raw_lower)
    results["composition"] = {
        "expected": "Each film coated tablet contains...",
        "detected": has_comp
    }
    # 6. Manufacturer
    has_mfg = "precise biopharma" in raw_lower
    results["manufacturer"] = {
        "expected": "Precise Biopharma Pvt. Ltd.",
        "detected": has_mfg
    }
    # 7. Expiry
    has_exp = "01/2028" in raw_lower or "2028" in raw_lower
    results["expiry_date"] = {
        "expected": "01/2028",
        "detected": has_exp
    }

    return results

if __name__ == "__main__":
    controlled_image = "tests/fixtures/IMG_4895_1024.jpg"
    print(f"=== Controlled OCR Benchmark on {controlled_image} ===")
    print("Image specifications: 576 x 1024 pixels, AREA downsampling, JPEG Q=95")

    # 1. Apple Vision (Controlled)
    print("\nRunning Apple Vision (Controlled: 576 x 1024)...")
    av_res = run_apple_vision_on_file(controlled_image)
    av_text = av_res["raw_text"]
    av_cer, av_wer = compute_cer_wer(GROUND_TRUTH, av_text)
    av_fields = evaluate_fields(av_text)

    # 2. PaddleOCR (Controlled)
    print("Running PaddleOCR (Controlled: 576 x 1024)...")
    paddle_res = run_paddleocr_on_file(controlled_image)
    paddle_text = paddle_res["raw_text"]
    paddle_cer, paddle_wer = compute_cer_wer(GROUND_TRUTH, paddle_text)
    paddle_fields = evaluate_fields(paddle_text)

    report = {
        "controlled_image": {
            "path": controlled_image,
            "dimensions": "576x1024",
            "interpolation": "cv2.INTER_AREA",
            "format": "JPEG Q=95"
        },
        "apple_vision": {
            "engine": "Apple Vision (VNRecognizeTextRequest, framework-managed on-device inference)",
            "inference_duration_ms": av_res["duration_ms"],
            "total_latency_ms": av_res["total_latency_ms"],
            "cer": round(av_cer, 4),
            "wer": round(av_wer, 4),
            "fields": av_fields,
            "extracted_length": len(av_text)
        },
        "paddle_ocr": {
            "engine": "PaddleOCR 3.2.0 (PP-OCRv4 Server CPU)",
            "duration_ms": paddle_res["duration_ms"],
            "cer": round(paddle_cer, 4),
            "wer": round(paddle_wer, 4),
            "fields": paddle_fields,
            "extracted_length": len(paddle_text)
        }
    }

    with open("tests/benchmark_controlled_report.json", "w") as f:
        json.dump(report, f, indent=2)

    print("\n" + json.dumps(report, indent=2))
