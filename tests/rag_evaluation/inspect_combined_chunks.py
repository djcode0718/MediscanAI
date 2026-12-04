"""
Diagnostic script to inspect retrieved chunks and safety warnings for COMBINED cases.
Separates Retrieval Recall (is warning in retrieved chunks?) from LLM Generation Inclusion.
"""

from app.ocr import prewarm_ocr
prewarm_ocr()

from app.retriever import MultiRetriever
from tests.rag_evaluation.dataset import EVALUATION_DATASET

def main():
    ret = MultiRetriever()
    combined_cases = [c for c in EVALUATION_DATASET if c.scenario == "COMBINED"]
    
    print(f"Total combined cases: {len(combined_cases)}")
    for tc in combined_cases:
        print("\n" + "=" * 80)
        print(f"CASE {tc.case_id} ({tc.category}):")
        print(f"User Text: \"{tc.user_text}\"")
        print(f"Expected Safety Warnings: {tc.expected_safety_warnings}")
        print(f"Is Indicated: {tc.is_indicated}")
        
        ocr_drg = ret.search_specific("drugs", tc.ocr_text, top_k=5)
        print(f"\n  Top 5 Drugs from OCR (Query: {tc.ocr_text.strip()[:60]}...):")
        for r, (k, s, obj) in enumerate(ocr_drg, 1):
            g_name = obj.get("generic_name", "None")
            b_name = obj.get("brand_name", "None")
            warnings = obj.get("warnings_and_cautions", "")
            boxed = obj.get("boxed_warning", "") or obj.get("black_box_warning", "")
            adverse = obj.get("adverse_reactions", "")
            ind = obj.get("indications_and_usage", "")
            
            # Check presence of expected warnings in this chunk
            found_warns = []
            chunk_full_text = f"{g_name} {b_name} {warnings} {boxed} {adverse} {ind}".lower()
            for w in tc.expected_safety_warnings:
                w_tokens = [t.strip().lower() for t in w.split() if len(t.strip()) > 3]
                if any(t in chunk_full_text for t in w_tokens):
                    found_warns.append(w)
                    
            print(f"    [{r}] (score={s:6.3f}) Generic: {str(g_name):20s} | Brand: {str(b_name):15s}")
            print(f"         Warnings field length: {len(warnings)} chars | Boxed field length: {len(boxed)} chars")
            print(f"         Matched Warnings in this chunk: {found_warns}")
            if warnings:
                print(f"         Warnings snippet: {warnings[:120].replace(chr(10), ' ')}...")
            elif boxed:
                print(f"         Boxed snippet: {boxed[:120].replace(chr(10), ' ')}...")
            elif ind:
                print(f"         Indications snippet: {ind[:120].replace(chr(10), ' ')}...")

if __name__ == "__main__":
    main()
