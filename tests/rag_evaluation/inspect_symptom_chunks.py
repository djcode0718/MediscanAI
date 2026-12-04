"""
Diagnostic script to inspect retrieved disease chunks and drug chunks for all 10 SYMPTOM_ONLY cases.
Shows exact ranks, diseases, and drugs, and checks coverage against expected clinical entities.
"""

from app.ocr import prewarm_ocr
prewarm_ocr()

from app.retriever import MultiRetriever
from tests.rag_evaluation.dataset import EVALUATION_DATASET

def main():
    ret = MultiRetriever()
    symptom_cases = [c for c in EVALUATION_DATASET if c.scenario == "SYMPTOM_ONLY"]
    
    print(f"Total symptom cases: {len(symptom_cases)}")
    for tc in symptom_cases:
        print("\n" + "=" * 80)
        print(f"CASE {tc.case_id}: \"{tc.user_text}\"")
        print(f"Expected Differential Entities: {tc.expected_clinical_entities}")
        print(f"Expected Safety Warnings: {tc.expected_safety_warnings}")
        
        dis_res = ret.search_specific("diseases", tc.user_text, top_k=5)
        print("\n  Top 5 Diseases:")
        for r, (k, s, obj) in enumerate(dis_res, 1):
            chunk = obj.get("chunk", {})
            d_name = chunk.get("disease", "Unknown") if isinstance(chunk, dict) else str(chunk)
            syms = chunk.get("symptoms", []) if isinstance(chunk, dict) else []
            sym_str = ", ".join(syms[:3])
            print(f"    [{r}] (score={s:6.3f}) Disease: {d_name:30s} | Symptoms: {sym_str}")
            
        drg_res = ret.search_specific("drugs", tc.user_text, top_k=5)
        print("\n  Top 5 Drugs for Symptoms:")
        for r, (k, s, obj) in enumerate(drg_res, 1):
            g_name = obj.get("generic_name", "None")
            b_name = obj.get("brand_name", "None")
            ind = obj.get("indications_and_usage", "")[:70].replace("\n", " ")
            print(f"    [{r}] (score={s:6.3f}) Generic: {str(g_name):20s} | Brand: {str(b_name):15s} | Ind: {ind}...")

if __name__ == "__main__":
    main()
