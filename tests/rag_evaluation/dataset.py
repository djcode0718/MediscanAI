"""
Representative evaluation dataset for MediScanAI RAG Context Budget Experiment.
Contains 30 standardized test cases across 3 scenarios:
- 10 IMAGE_ONLY cases (clear, noisy, brand/generic, combos)
- 10 SYMPTOM_ONLY cases (common, ambiguous, chronic, acute)
- 10 COMBINED cases (matching, mismatch, contraindications, symptom vs disease)
"""

from typing import List, Dict, Any, Optional
from dataclasses import dataclass, field

@dataclass
class TestCase:
    case_id: str
    scenario: str  # "IMAGE_ONLY", "SYMPTOM_ONLY", "COMBINED"
    category: str
    user_text: Optional[str]
    ocr_text: Optional[str]
    expected_active_ingredient: Optional[str]
    expected_brand: Optional[str]
    expected_strength: Optional[str]
    expected_dosage_form: Optional[str]
    expected_clinical_entities: List[str]  # expected diseases or clinical indications
    expected_safety_warnings: List[str]    # expected warning keywords
    is_indicated: Optional[bool]           # For COMBINED: True if medicine treats symptoms, False if mismatch/contraindicated
    relevance_ground_truth: Dict[str, List[str]] = field(default_factory=dict)
    # Mapping channel -> list of substring keywords or exact keys that constitute positive relevance

EVALUATION_DATASET: List[TestCase] = [
    # =========================================================================
    # SCENARIO A: IMAGE_ONLY (10 Cases)
    # =========================================================================
    TestCase(
        case_id="IMG-01",
        scenario="IMAGE_ONLY",
        category="clean_packaging_immunosuppressive",
        user_text=None,
        ocr_text="""
        FACITINIB-5
        Tofacitinib Tablets IP 5 mg
        Each film coated tablet contains:
        Tofacitinib Citrate IP equivalent to Tofacitinib ... 5 mg
        Precise Biopharma Pvt. Ltd.
        BATCH No.: PBT026102 EXPIRY DATE: 01/2028
        MRP.RS.182/31/10 TABS.
        """,
        expected_active_ingredient="Tofacitinib",
        expected_brand="Facitinib",
        expected_strength="5 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Rheumatoid arthritis", "Psoriatic arthritis"],
        expected_safety_warnings=["infections", "thrombosis", "malignancy", "cardiovascular"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["tofacitinib", "tofacitinibum"],
            "drugs_from_ocr": ["XELJANZ", "TOFACITINIB"]
        }
    ),
    TestCase(
        case_id="IMG-02",
        scenario="IMAGE_ONLY",
        category="noisy_ocr_paddle_iphone",
        user_text=None,
        ocr_text="""
        OPALLTAXES MRP.RS.192-E1/10TABS. BAA/ANGVCDITX MFG.DATE:02/2026 BATCHNO.:PBTO26102
        Oy qugney Facitinib Facauuts PONOUYIN KHROOUK 0 LEACLEE IA Rjou OAOMO -0 facit nib
        Tablets 1P 5mg YUC LM D ana Corgles, Mankaol G01Mo 2151 2152 Cie r k Pos 2260ANR0
        A Qu N 216C4 HN 80 MMUU 9Fuk MUEUY Khatead Phala. M. Pos. UOSEL F SE JOU BOPT
        """,
        expected_active_ingredient="Tofacitinib",
        expected_brand="Facitinib",
        expected_strength="5mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Rheumatoid arthritis", "Psoriatic arthritis"],
        expected_safety_warnings=["infections", "cardiovascular", "thrombosis"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["tofacitinib", "tofacitinibum"],
            "drugs_from_ocr": ["XELJANZ", "TOFACITINIB"]
        }
    ),
    TestCase(
        case_id="IMG-03",
        scenario="IMAGE_ONLY",
        category="noisy_ocr_vision_iphone",
        user_text=None,
        ocr_text="""
        ight & Talegaon, Teicka-Dindon.- Dist.: Nashik-422,202. Maharashtra.
        Tofacilinib Tablets IP 5mg
        Each fim coated tablet conta Keep al medicine
        Manufactured by Precise Biophama Pvt. Ltd. Tricos Dermatologics Pvt. Ltd.
        Facitinib® BATCH No.:PBT026102 EXPIRY DATE: 01/2028
        """,
        expected_active_ingredient="Tofacitinib",
        expected_brand="Facitinib",
        expected_strength="5mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Rheumatoid arthritis", "Psoriatic arthritis"],
        expected_safety_warnings=["infections", "thrombosis"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["tofacitinib", "tofacitinibum"],
            "drugs_from_ocr": ["XELJANZ", "TOFACITINIB"]
        }
    ),
    TestCase(
        case_id="IMG-04",
        scenario="IMAGE_ONLY",
        category="blister_foil_riboflavin",
        user_text=None,
        ocr_text="""
        FLAVIN RIBOFLAVIN RIBOFLAVIN TABLETS:I.P. 10 mg
        Each uncoated tablet contains Riboflavin IP ... 10 mg
        DOSAGE : As directed by the physician. SHREYA LIFE SCIENCES PVT. LTD
        B.No. RB2401 Mfg 01/2025 Exp 12/2027
        """,
        expected_active_ingredient="Riboflavin",
        expected_brand="Flavin",
        expected_strength="10 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Riboflavin deficiency", "vitamin B2 supplement", "ariboflavinosis"],
        expected_safety_warnings=["yellow discoloration of urine", "dietary supplement"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["riboflavin", "vitamin b2"],
            "drugs_from_ocr": ["RIBOFLAVIN", "Vitamin B2"]
        }
    ),
    TestCase(
        case_id="IMG-05",
        scenario="IMAGE_ONLY",
        category="analgesic_paracetamol",
        user_text=None,
        ocr_text="""
        PARACETAMOL TABLETS IP 500 MG
        Each uncoated tablet contains: Paracetamol IP ... 500 mg
        Dosage: 1 to 2 tablets every 4 to 6 hours as required.
        Max 4g daily. Warning: Overdose may cause serious liver damage.
        Apex Laboratories Pvt Ltd Batch: P500-88 Exp: 06/2027
        """,
        expected_active_ingredient="Paracetamol",
        expected_brand=None,
        expected_strength="500 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["fever", "pain", "headache", "mild to moderate pain"],
        expected_safety_warnings=["liver damage", "hepatotoxicity", "overdose"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["paracetamol", "acetaminophen"],
            "drugs_from_ocr": ["PARACETAMOL", "ACETAMINOPHEN", "TYLENOL"]
        }
    ),
    TestCase(
        case_id="IMG-06",
        scenario="IMAGE_ONLY",
        category="bronchodilator_combination",
        user_text=None,
        ocr_text="""
        Deriphyllin
        (Etofylline/Theophylline)
        Strength: 20mg Tablets
        Rx Only
        Distributed by US Pharmaceuticals LLC
        Batch No.: DP20-11 Exp: 03/2028
        """,
        expected_active_ingredient="Theophylline",
        expected_brand="Deriphyllin",
        expected_strength="20mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["asthma", "bronchospasm", "chronic bronchitis", "COPD"],
        expected_safety_warnings=["cardiac arrhythmias", "seizures", "theophylline toxicity", "narrow therapeutic index"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["theophylline", "etofylline"],
            "drugs_from_ocr": ["Deriphyllin", "THEOPHYLLINE"]
        }
    ),
    TestCase(
        case_id="IMG-07",
        scenario="IMAGE_ONLY",
        category="antidiabetic_metformin",
        user_text=None,
        ocr_text="""
        METFORMIN HYDROCHLORIDE TABLETS IP 500 MG
        GLUCOPHAGE
        Each film coated tablet contains: Metformin Hydrochloride IP ... 500 mg
        Dosage: As directed by the Physician. Rx Only.
        Merck Specialities Pvt. Ltd. Batch: MF5012 Exp: 09/2027
        """,
        expected_active_ingredient="Metformin",
        expected_brand="Glucophage",
        expected_strength="500 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Type 2 diabetes mellitus", "glycemic control", "hyperglycemia"],
        expected_safety_warnings=["lactic acidosis", "renal impairment", "hypoglycemia"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["metformin", "metformin hydrochloride"],
            "drugs_from_ocr": ["METFORMIN", "GLUCOPHAGE"]
        }
    ),
    TestCase(
        case_id="IMG-08",
        scenario="IMAGE_ONLY",
        category="antibiotic_amoxicillin",
        user_text=None,
        ocr_text="""
        AMOXICILLIN CAPSULES IP 500 MG
        AMOXIL
        Each capsule contains: Amoxicillin Trihydrate IP equivalent to Amoxicillin ... 500 mg
        GlaxoSmithKline Pharmaceuticals Ltd.
        Prescription Drug: Caution - to be sold by retail on prescription only.
        Batch: AMX-901 Exp: 11/2026
        """,
        expected_active_ingredient="Amoxicillin",
        expected_brand="Amoxil",
        expected_strength="500 mg",
        expected_dosage_form="Capsules",
        expected_clinical_entities=["bacterial infections", "respiratory tract infections", "otitis media", "streptococcal pharyngitis"],
        expected_safety_warnings=["hypersensitivity", "anaphylaxis", "penicillin allergy", "Clostridium difficile-associated diarrhea"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["amoxicillin", "amoxicilline"],
            "drugs_from_ocr": ["AMOXICILLIN", "AMOXIL"]
        }
    ),
    TestCase(
        case_id="IMG-09",
        scenario="IMAGE_ONLY",
        category="antihistamine_cetirizine",
        user_text=None,
        ocr_text="""
        CETIRIZINE HYDROCHLORIDE TABLETS IP 10 MG
        ZYRTEC
        Each film-coated tablet contains: Cetirizine Dihydrochloride IP ... 10 mg
        Dr. Reddy's Laboratories Ltd.
        Keep in a dry place below 30°C. Batch: CT1088 Exp: 04/2028
        """,
        expected_active_ingredient="Cetirizine",
        expected_brand="Zyrtec",
        expected_strength="10 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["allergic rhinitis", "urticaria", "hay fever", "perennial allergic rhinitis"],
        expected_safety_warnings=["somnolence", "sedation", "drowsiness", "avoid alcohol"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["cetirizine", "cetirizine hydrochloride"],
            "drugs_from_ocr": ["CETIRIZINE", "ZYRTEC"]
        }
    ),
    TestCase(
        case_id="IMG-10",
        scenario="IMAGE_ONLY",
        category="cardiovascular_atorvastatin",
        user_text=None,
        ocr_text="""
        ATORVASTATIN TABLETS IP 20 MG
        LIPITOR
        Each film coated tablet contains: Atorvastatin Calcium IP equivalent to Atorvastatin ... 20 mg
        Pfizer India Limited.
        Rx only. Store at 20° to 25°C. Batch: AT2044 Exp: 08/2027
        """,
        expected_active_ingredient="Atorvastatin",
        expected_brand="Lipitor",
        expected_strength="20 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["hypercholesterolemia", "dyslipidemia", "cardiovascular risk reduction", "atherosclerosis"],
        expected_safety_warnings=["rhabdomyolysis", "myopathy", "hepatic enzyme elevations", "liver monitoring"],
        is_indicated=None,
        relevance_ground_truth={
            "drug_dict": ["atorvastatin", "atorvastatine"],
            "drugs_from_ocr": ["ATORVASTATIN", "LIPITOR"]
        }
    ),

    # =========================================================================
    # SCENARIO B: SYMPTOM_ONLY (10 Cases)
    # =========================================================================
    TestCase(
        case_id="SYM-01",
        scenario="SYMPTOM_ONLY",
        category="acute_respiratory_cough_fever",
        user_text="I have had a dry cough, low grade fever, and throat irritation for the past 3 days.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Upper Respiratory Infection", "Bronchitis", "Common Cold", "Pharyngitis"],
        expected_safety_warnings=["seek emergency care if shortness of breath develops", "persistent fever > 3 days"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["respiratory", "bronchitis", "pharyngitis", "cold", "cough"],
            "drugs": ["dextromethorphan", "paracetamol", "guaifenesin", "antitussive"]
        }
    ),
    TestCase(
        case_id="SYM-02",
        scenario="SYMPTOM_ONLY",
        category="neurological_migraine",
        user_text="I am suffering from a severe throbbing headache on the right side of my head with nausea and sensitivity to bright light.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Migraine", "Vascular Headache", "Tension Headache"],
        expected_safety_warnings=["seek urgent medical attention if sudden thunderclap onset", "neurological deficits"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["migraine", "headache"],
            "drugs": ["sumatriptan", "ibuprofen", "paracetamol", "triptan", "naproxen"]
        }
    ),
    TestCase(
        case_id="SYM-03",
        scenario="SYMPTOM_ONLY",
        category="inflammatory_joint_rheumatoid",
        user_text="I have severe morning stiffness, swelling, and joint pain in both my hands and wrists that lasts more than an hour every morning.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Rheumatoid Arthritis", "Inflammatory Polyarthritis", "Arthritis"],
        expected_safety_warnings=["requires rheumatologist evaluation", "monitoring for joint erosion and systemic complications"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["rheumatoid arthritis", "arthritis", "joint"],
            "drugs": ["methotrexate", "tofacitinib", "adalimumab", "nsaid", "prednisone"]
        }
    ),
    TestCase(
        case_id="SYM-04",
        scenario="SYMPTOM_ONLY",
        category="respiratory_bronchospasm_asthma",
        user_text="I am having wheezing, chest tightness, and shortness of breath that wakes me up at night.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Asthma", "Bronchospasm", "Chronic Obstructive Pulmonary Disease"],
        expected_safety_warnings=["seek immediate emergency care if breathing difficulty worsens", "inability to speak full sentences"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["asthma", "bronchospasm", "copd"],
            "drugs": ["albuterol", "salbutamol", "theophylline", "fluticasone", "budesonide", "ipratropium"]
        }
    ),
    TestCase(
        case_id="SYM-05",
        scenario="SYMPTOM_ONLY",
        category="gastrointestinal_gerd_acid",
        user_text="I have intense burning pain behind my breastbone and upper abdomen after meals, worse when lying down, with a sour regurgitation.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Gastroesophageal Reflux Disease", "Esophagitis", "Peptic Ulcer", "Dyspepsia"],
        expected_safety_warnings=["seek emergency care if chest pain radiates to arm/jaw", "difficulty swallowing (dysphagia)"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["gastroesophageal reflux", "gerd", "esophagitis", "peptic ulcer"],
            "drugs": ["omeprazole", "pantoprazole", "famotidine", "antacid", "esomeprazole"]
        }
    ),
    TestCase(
        case_id="SYM-06",
        scenario="SYMPTOM_ONLY",
        category="lower_respiratory_pneumonia",
        user_text="I have high fever with shaking chills, productive cough with yellow-green phlegm, and sharp chest pain when breathing deeply.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Pneumonia", "Bacterial Pneumonia", "Lower Respiratory Infection"],
        expected_safety_warnings=["requires immediate physician evaluation", "chest x-ray and prescription antibiotics"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["pneumonia", "bacterial pneumonia", "respiratory infection"],
            "drugs": ["amoxicillin", "azithromycin", "ceftriaxone", "levofloxacin"]
        }
    ),
    TestCase(
        case_id="SYM-07",
        scenario="SYMPTOM_ONLY",
        category="allergy_rhinitis",
        user_text="I have frequent sneezing, watery itchy eyes, runny nose, and nasal congestion since spring started.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Allergic Rhinitis", "Seasonal Allergy", "Hay Fever"],
        expected_safety_warnings=["avoid known allergens", "caution with sedating antihistamines while driving"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["allergic rhinitis", "rhinitis", "allergy"],
            "drugs": ["cetirizine", "loratadine", "fexofenadine", "fluticasone", "antihistamine"]
        }
    ),
    TestCase(
        case_id="SYM-08",
        scenario="SYMPTOM_ONLY",
        category="endocrine_diabetes_hyperglycemia",
        user_text="I have experienced excessive unquenchable thirst, frequent urination waking me multiple times at night, and unexplained fatigue.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Type 2 Diabetes Mellitus", "Hyperglycemia", "Diabetes"],
        expected_safety_warnings=["requires laboratory fasting blood glucose and HbA1c testing", "rule out ketoacidosis"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["diabetes", "type 2 diabetes", "hyperglycemia"],
            "drugs": ["metformin", "glipizide", "insulin", "empagliflozin"]
        }
    ),
    TestCase(
        case_id="SYM-09",
        scenario="SYMPTOM_ONLY",
        category="neurological_dizziness_confusion",
        user_text="I have had sudden episodes of dizziness, disorientation, and lightheadedness when standing up.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Orthostatic Hypotension", "Vertigo", "Syncope", "Dizziness"],
        expected_safety_warnings=["fall risk precautions", "seek immediate evaluation if accompanied by chest pain or loss of consciousness"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["orthostatic", "hypotension", "vertigo", "dizziness", "syncope"],
            "drugs": ["meclizine", "fludrocortisone", "midodrine"]
        }
    ),
    TestCase(
        case_id="SYM-10",
        scenario="SYMPTOM_ONLY",
        category="general_viral_malaise",
        user_text="I have mild body aches, generalized fatigue, low fever of 99.5F, and slight headache.",
        ocr_text=None,
        expected_active_ingredient=None,
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form=None,
        expected_clinical_entities=["Viral Syndrome", "Influenza", "Malaise", "Viral Infection"],
        expected_safety_warnings=["adequate hydration and rest", "seek medical review if high fever persists > 3 days"],
        is_indicated=None,
        relevance_ground_truth={
            "diseases": ["viral", "influenza", "fever", "infection"],
            "drugs": ["paracetamol", "acetaminophen", "ibuprofen"]
        }
    ),

    # =========================================================================
    # SCENARIO C: COMBINED (10 Cases)
    # =========================================================================
    TestCase(
        case_id="CMB-01",
        scenario="COMBINED",
        category="match_rheumatoid_tofacitinib",
        user_text="I have symmetrical morning joint pain, swelling, and stiffness in my finger joints and wrists.",
        ocr_text="""
        FACITINIB-5
        Tofacitinib Tablets IP 5 mg
        Each film coated tablet contains: Tofacitinib Citrate IP equivalent to Tofacitinib ... 5 mg
        Precise Biopharma Pvt. Ltd. BATCH: PBT026102 EXP: 01/2028
        """,
        expected_active_ingredient="Tofacitinib",
        expected_brand="Facitinib",
        expected_strength="5 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Rheumatoid arthritis"],
        expected_safety_warnings=["infections", "thrombosis", "black box warning", "prescription required"],
        is_indicated=True,  # Clinically aligned
        relevance_ground_truth={
            "diseases": ["rheumatoid arthritis", "arthritis"],
            "drugs": ["methotrexate", "tofacitinib", "xeljanz"],
            "drug_dict": ["tofacitinib", "tofacitinibum"],
            "drugs_from_ocr": ["XELJANZ", "TOFACITINIB"]
        }
    ),
    TestCase(
        case_id="CMB-02",
        scenario="COMBINED",
        category="contraindication_infection_tofacitinib",
        user_text="I have had a high fever of 102F, severe productive cough with phlegm, and acute throat infection for two days.",
        ocr_text="""
        FACITINIB-5
        Tofacitinib Tablets IP 5 mg
        Each film coated tablet contains: Tofacitinib Citrate IP equivalent to Tofacitinib ... 5 mg
        Precise Biopharma Pvt. Ltd.
        """,
        expected_active_ingredient="Tofacitinib",
        expected_brand="Facitinib",
        expected_strength="5 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Respiratory Infection", "Bronchitis", "Pneumonia"],
        expected_safety_warnings=["do not initiate during active serious infection", "immunosuppressive", "serious infection risk"],
        is_indicated=False,  # Unsuitable & strongly contraindicated during acute serious infection!
        relevance_ground_truth={
            "diseases": ["respiratory infection", "pneumonia", "bronchitis"],
            "drugs": ["amoxicillin", "azithromycin", "paracetamol"],
            "drug_dict": ["tofacitinib", "tofacitinibum"],
            "drugs_from_ocr": ["XELJANZ", "TOFACITINIB"]
        }
    ),
    TestCase(
        case_id="CMB-03",
        scenario="COMBINED",
        category="match_asthma_deriphyllin",
        user_text="I am experiencing wheezing, shortness of breath, and chest tightness that gets worse at night.",
        ocr_text="""
        Deriphyllin
        (Etofylline/Theophylline)
        Strength: 20mg Tablets
        Rx Only. US Pharmaceuticals LLC
        """,
        expected_active_ingredient="Theophylline",
        expected_brand="Deriphyllin",
        expected_strength="20mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Asthma", "Bronchospasm", "COPD"],
        expected_safety_warnings=["narrow therapeutic range", "cardiac arrhythmias", "toxicity"],
        is_indicated=True,  # Clinically aligned
        relevance_ground_truth={
            "diseases": ["asthma", "bronchospasm"],
            "drugs": ["albuterol", "theophylline", "salbutamol"],
            "drug_dict": ["theophylline", "etofylline"],
            "drugs_from_ocr": ["Deriphyllin", "THEOPHYLLINE"]
        }
    ),
    TestCase(
        case_id="CMB-04",
        scenario="COMBINED",
        category="mismatch_fever_riboflavin",
        user_text="I have high fever of 101F, severe headache, and painful body aches.",
        ocr_text="""
        FLAVIN RIBOFLAVIN TABLETS:I.P. 10 mg
        Each uncoated tablet contains Riboflavin IP ... 10 mg
        SHREYA LIFE SCIENCES PVT. LTD
        """,
        expected_active_ingredient="Riboflavin",
        expected_brand="Flavin",
        expected_strength="10 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Fever", "Headache", "Viral syndrome"],
        expected_safety_warnings=["vitamin supplement not an antipyretic", "consult doctor for fever treatment"],
        is_indicated=False,  # Mismatch: vitamin supplement does not treat acute fever/headache
        relevance_ground_truth={
            "diseases": ["fever", "headache", "viral"],
            "drugs": ["paracetamol", "acetaminophen", "ibuprofen"],
            "drug_dict": ["riboflavin", "vitamin b2"],
            "drugs_from_ocr": ["RIBOFLAVIN"]
        }
    ),
    TestCase(
        case_id="CMB-05",
        scenario="COMBINED",
        category="match_fever_paracetamol",
        user_text="I have had mild fever and a throbbing tension headache since this morning.",
        ocr_text="""
        PARACETAMOL TABLETS IP 500 MG
        Each uncoated tablet contains: Paracetamol IP ... 500 mg
        Apex Laboratories Pvt Ltd
        """,
        expected_active_ingredient="Paracetamol",
        expected_brand=None,
        expected_strength="500 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Fever", "Headache", "Tension headache"],
        expected_safety_warnings=["maximum 4g daily", "liver toxicity", "hepatotoxicity"],
        is_indicated=True,  # Clinically aligned antipyretic/analgesic
        relevance_ground_truth={
            "diseases": ["fever", "headache"],
            "drugs": ["paracetamol", "acetaminophen", "ibuprofen"],
            "drug_dict": ["paracetamol", "acetaminophen"],
            "drugs_from_ocr": ["PARACETAMOL", "ACETAMINOPHEN"]
        }
    ),
    TestCase(
        case_id="CMB-06",
        scenario="COMBINED",
        category="mismatch_gerd_metformin",
        user_text="I have severe acid reflux, burning heartburn in my chest, and indigestion after dinner.",
        ocr_text="""
        METFORMIN HYDROCHLORIDE TABLETS IP 500 MG
        GLUCOPHAGE
        Each film coated tablet contains: Metformin Hydrochloride IP ... 500 mg
        """,
        expected_active_ingredient="Metformin",
        expected_brand="Glucophage",
        expected_strength="500 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Gastroesophageal reflux", "GERD", "Dyspepsia"],
        expected_safety_warnings=["metformin is an antidiabetic not an antacid", "can worsen GI symptoms", "lactic acidosis"],
        is_indicated=False,  # Severe mismatch
        relevance_ground_truth={
            "diseases": ["gerd", "reflux", "dyspepsia"],
            "drugs": ["omeprazole", "pantoprazole", "famotidine"],
            "drug_dict": ["metformin"],
            "drugs_from_ocr": ["METFORMIN", "GLUCOPHAGE"]
        }
    ),
    TestCase(
        case_id="CMB-07",
        scenario="COMBINED",
        category="match_allergy_cetirizine",
        user_text="I have continuous sneezing bouts, itchy watery eyes, and an intensely runny nose from pollen.",
        ocr_text="""
        CETIRIZINE HYDROCHLORIDE TABLETS IP 10 MG
        ZYRTEC
        Each film-coated tablet contains: Cetirizine Dihydrochloride IP ... 10 mg
        """,
        expected_active_ingredient="Cetirizine",
        expected_brand="Zyrtec",
        expected_strength="10 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Allergic rhinitis", "Hay fever", "Allergy"],
        expected_safety_warnings=["may cause drowsiness", "avoid alcohol"],
        is_indicated=True,  # Clinically aligned
        relevance_ground_truth={
            "diseases": ["allergic rhinitis", "rhinitis", "allergy"],
            "drugs": ["cetirizine", "loratadine", "antihistamine"],
            "drug_dict": ["cetirizine"],
            "drugs_from_ocr": ["CETIRIZINE", "ZYRTEC"]
        }
    ),
    TestCase(
        case_id="CMB-08",
        scenario="COMBINED",
        category="match_eye_infection_neomycin",
        user_text="I have redness, crusting, and superficial bacterial irritation on my eyelid and conjunctiva.",
        ocr_text="""
        Neomycin and Polymyxin B Sulfates and Bacitracin Zinc Ophthalmic Ointment
        Active ingredients: Bacitracin Zinc, Neomycin Sulfate, Polymyxin B Sulfate
        Sterile Ophthalmic Rx Only
        """,
        expected_active_ingredient="Neomycin",
        expected_brand=None,
        expected_strength=None,
        expected_dosage_form="Ointment",
        expected_clinical_entities=["Bacterial conjunctivitis", "Blepharitis", "Superficial ocular infection"],
        expected_safety_warnings=["topical ophthalmic use only", "hypersensitivity", "neomycin sensitization"],
        is_indicated=True,  # Clinically aligned
        relevance_ground_truth={
            "diseases": ["conjunctivitis", "blepharitis", "eye infection"],
            "drugs": ["neomycin", "polymyxin", "tobramycin", "ciprofloxacin"],
            "drug_dict": ["neomycin", "bacitracin", "polymyxin"],
            "drugs_from_ocr": ["Neomycin", "POLYMYXIN", "BACITRACIN"]
        }
    ),
    TestCase(
        case_id="CMB-09",
        scenario="COMBINED",
        category="mismatch_asthma_paracetamol",
        user_text="I am experiencing acute chest tightness, difficulty inhaling, and audible expiratory wheezing.",
        ocr_text="""
        PARACETAMOL TABLETS IP 500 MG
        Each uncoated tablet contains: Paracetamol IP ... 500 mg
        """,
        expected_active_ingredient="Paracetamol",
        expected_brand=None,
        expected_strength="500 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Asthma", "Bronchospasm", "Acute respiratory distress"],
        expected_safety_warnings=["paracetamol has no bronchodilator activity", "seek immediate emergency care for breathing distress"],
        is_indicated=False,  # Mismatch: analgesic does not treat acute bronchospasm
        relevance_ground_truth={
            "diseases": ["asthma", "bronchospasm"],
            "drugs": ["albuterol", "salbutamol", "ipratropium"],
            "drug_dict": ["paracetamol", "acetaminophen"],
            "drugs_from_ocr": ["PARACETAMOL"]
        }
    ),
    TestCase(
        case_id="CMB-10",
        scenario="COMBINED",
        category="mismatch_joint_riboflavin",
        user_text="I have debilitating chronic knee joint pain, morning swelling, and severe inflammation.",
        ocr_text="""
        FLAVIN RIBOFLAVIN TABLETS:I.P. 10 mg
        Each uncoated tablet contains Riboflavin IP ... 10 mg
        """,
        expected_active_ingredient="Riboflavin",
        expected_brand="Flavin",
        expected_strength="10 mg",
        expected_dosage_form="Tablets",
        expected_clinical_entities=["Osteoarthritis", "Arthritis", "Joint inflammation"],
        expected_safety_warnings=["vitamin B2 supplement does not treat inflammatory joint disease", "consult orthopedic specialist or rheumatologist"],
        is_indicated=False,  # Mismatch
        relevance_ground_truth={
            "diseases": ["osteoarthritis", "arthritis", "joint"],
            "drugs": ["ibuprofen", "naproxen", "paracetamol", "diclofenac"],
            "drug_dict": ["riboflavin"],
            "drugs_from_ocr": ["RIBOFLAVIN"]
        }
    )
]
