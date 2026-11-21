from typing import Dict, Any, List, Optional
import json

def build_summary_card(
    user_text: str,
    ocr_text: str,
    retrievals: Dict[str, List],
    llm_output: str,
    structured_report: Optional[Dict[str, Any]] = None
) -> Dict[str, Any]:
    card = {
        "user_text": user_text,
        "ocr_text": ocr_text,
        "llm_output": llm_output,
        "retrieved": {}
    }
    if structured_report is not None:
        card["structured_report"] = structured_report

    assembled_context = []
    for idx_name, items in retrievals.items():
        card["retrieved"][idx_name] = []
        for item in items:
            if len(item) == 3:
                key, score, obj = item
                score_type = "cross_encoder_logit"
            elif len(item) >= 4:
                key, score, obj, score_type = item[:4]
            else:
                continue

            preview = {}
            passage = ""
            data_source = obj.get('chunk', obj) if isinstance(obj, dict) else obj
            if isinstance(data_source, dict):
                for candidate in ("disease", "symptoms", "brand_name", "generic_name", "drug_name", "indications_and_usage"):
                    if candidate in data_source:
                        preview[candidate] = data_source[candidate]
                if "indications_and_usage" in data_source:
                    brand = data_source.get("brand_name", "")
                    generic = data_source.get("generic_name", "")
                    usage = data_source.get("indications_and_usage", "")
                    passage = f"{brand} ({generic}): {usage}".strip()
                elif "disease" in data_source:
                    d = data_source.get("disease", "")
                    syms = data_source.get("symptoms", [])
                    s_str = ", ".join(syms) if isinstance(syms, list) else str(syms)
                    passage = f"Condition: {d}. Symptoms: {s_str}".strip()
                elif "drug_name" in data_source:
                    passage = f"Formulary Entry: {data_source.get('drug_name', '')}".strip()
                else:
                    passage = str(data_source)
            else:
                passage = str(data_source)

            item_dict = {
                "key": str(key),
                "score": float(score),
                "preview": preview,
                "score_type": score_type,
                "channel": idx_name,
                "passage": passage
            }
            card["retrieved"][idx_name].append(item_dict)
            assembled_context.append(item_dict)

    card["assembled_context"] = assembled_context
    if structured_report is not None:
        structured_report["assembled_context"] = assembled_context
        card["structured_report"] = structured_report
    return card

def pretty_print_card(card: Dict[str, Any]) -> str:
    s = []
    s.append("=== MediScanAI Result ===")
    if card.get("ocr_text"):
        s.append(f"OCR: {card['ocr_text']}")
    s.append(f"User: {card['user_text']}")
    
    s.append("\n-- LLM RESPONSE --\n")
    llm_output = card.get("llm_output", "")
    if isinstance(llm_output, dict) and "error" in llm_output:
        s.append(f"Error: {llm_output['error']}")
        s.append(f"Raw Text: {llm_output.get('raw_text', '')}")
    elif isinstance(llm_output, dict):
        s.append(json.dumps(llm_output, indent=2))
    else:
        s.append(str(llm_output))

    s.append("\n-- Retrieved (short) --\n")
    for idx, items in card.get("retrieved", {}).items():
        s.append(f"[{idx}]")
        for it in items:
            s.append(f" - {it['key']} (score: {it['score']:.4f}) preview: {it['preview']}")
    return "\n".join(s)