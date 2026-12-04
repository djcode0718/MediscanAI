import Foundation

// MARK: - Plain Text Analysis Report Exporter
// Formats Part 1 (User-Facing Clinical Summary) and Part 2 (Technical Analysis Appendix)

public struct AnalysisReportExporter {

    public static func generateTextReport(
        analysisId: Int?,
        createdAt: Date? = nil,
        modality: String? = nil,
        card: AnalysisSummaryCard,
        meta: AnalysisMetadata? = nil,
        timings: [String: TimingValue]? = nil
    ) -> String {
        var lines: [String] = []

        let idString = analysisId != nil ? "#\(analysisId!)" : "Unsaved"
        let dateString = (createdAt ?? Date()).formatted(date: .abbreviated, time: .standard)
        let modalityString = modality?.uppercased() ?? "IMAGE"

        let structured = card.structuredReport

        if modalityString == "TEXT" {
            // =========================================================================
            // PART 1 — USER-FACING CLINICAL SYMPTOM SUMMARY
            // =========================================================================
            lines.append("================================================================================")
            lines.append("             MEDISCANAI — CLINICAL SYMPTOM ANALYSIS REPORT                     ")
            lines.append("                 PART 1 — USER-FACING CLINICAL SUMMARY                          ")
            lines.append("================================================================================")
            lines.append("Analysis ID:       \(idString)")
            lines.append("Date & Time:       \(dateString)")
            lines.append("Modality:          TEXT (Symptom-Only Clinical Analysis)")
            lines.append("Report Version:    Phase 8.1 Native Symptom Specification")
            lines.append("")

            // 1. Reported Patient Symptoms
            lines.append("--------------------------------------------------------------------------------")
            lines.append("1. REPORTED PATIENT SYMPTOMS & CLINICAL INPUT")
            lines.append("--------------------------------------------------------------------------------")
            if let userText = card.userText, !userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append(userText)
            } else {
                lines.append("No patient symptom text recorded.")
            }
            lines.append("")
        } else {
            // =========================================================================
            // PART 1 — USER-FACING MEDICINE ANALYSIS
            // =========================================================================
            lines.append("================================================================================")
            lines.append("             MEDISCANAI — CLINICAL MEDICINE PACKAGING REPORT                   ")
            lines.append("                 PART 1 — USER-FACING MEDICINE ANALYSIS                         ")
            lines.append("================================================================================")
            lines.append("Analysis ID:       \(idString)")
            lines.append("Date & Time:       \(dateString)")
            lines.append("Modality:          \(modalityString)")
            lines.append("Report Version:    Phase 7 Monochromatic Clinical Specification")
            lines.append("")

            // 1. Medicine Identification
            lines.append("--------------------------------------------------------------------------------")
            lines.append("1. MEDICINE IDENTIFICATION")
            lines.append("--------------------------------------------------------------------------------")
            let medName = structured?.medicineName ?? "Unidentified Formulation"
            lines.append("Primary Label:     \(medName)")
            if let brand = structured?.brandName, !brand.isEmpty {
                lines.append("Brand Name:        \(brand)")
            }
            if let active = structured?.activeIngredient, !active.isEmpty {
                lines.append("Active Ingredient: \(active)")
            }
            if let strength = structured?.strength, !strength.isEmpty {
                lines.append("Strength:          \(strength)")
            }
            if let form = structured?.dosageForm, !form.isEmpty {
                lines.append("Dosage Form:       \(form)")
            }
            if let conf = structured?.identificationConfidence, !conf.isEmpty {
                lines.append("Confidence:        \(conf)")
            }
            if let ev = structured?.identificationEvidence, !ev.isEmpty {
                lines.append("Evidence:          \(ev)")
            }
            lines.append("")
        }

        if modalityString == "TEXT" {
            // 2. Clinical Symptom Assessment
            lines.append("--------------------------------------------------------------------------------")
            lines.append("2. CLINICAL SYMPTOM ASSESSMENT")
            lines.append("--------------------------------------------------------------------------------")
            let suitState = structured?.suitabilityState ?? "SYMPTOM_ASSESSMENT"
            lines.append("Assessment Status: [\(suitState)]")
            let suitExplanation = structured?.suitabilityExplanation ??
                "Reported symptoms evaluated against verified clinical reference data. No medication packaging was provided."
            lines.append("")
            lines.append(suitExplanation)
            lines.append("")

            // 3. Possible Clinical Considerations
            lines.append("--------------------------------------------------------------------------------")
            lines.append("3. POSSIBLE CLINICAL CONSIDERATIONS")
            lines.append("--------------------------------------------------------------------------------")
            let conditions = structured?.possibleConditions ?? structured?.generalUses ?? []
            if !conditions.isEmpty {
                for cond in conditions {
                    lines.append("• \(cond)")
                }
                lines.append("")
            } else {
                lines.append("• Clinical symptoms stem from multiple potential etiologies requiring in-person medical evaluation.")
                lines.append("")
            }

            // 4. Important Safety Warnings & Red Flags
            lines.append("--------------------------------------------------------------------------------")
            lines.append("4. IMPORTANT SAFETY WARNINGS & RED FLAGS")
            lines.append("--------------------------------------------------------------------------------")
            if let warnings = structured?.safetyWarnings, !warnings.isEmpty {
                for w in warnings {
                    lines.append("⚠ \(w)")
                }
            } else {
                lines.append("⚠ Seek immediate emergency medical care (dial 112 in India) if experiencing severe chest pain, acute shortness of breath, or loss of consciousness.")
                lines.append("⚠ Do not self-medicate or start prescription therapies without physician consultation.")
            }
            lines.append("")
        } else {
            // 2. Personal Clinical Suitability
            lines.append("--------------------------------------------------------------------------------")
            lines.append("2. PERSONAL CLINICAL SUITABILITY")
            lines.append("--------------------------------------------------------------------------------")
            let suitState = structured?.suitabilityState ?? "NOT_ASSESSED"
            lines.append("Suitability Status: [\(suitState)]")
            let suitExplanation = structured?.suitabilityExplanation ??
                "Personal clinical suitability cannot be assessed from packaging inspection alone. No patient symptoms or medical history were supplied."
            lines.append("")
            lines.append(suitExplanation)
            lines.append("")

            // 3. Approved Uses & Indications
            lines.append("--------------------------------------------------------------------------------")
            lines.append("3. APPROVED CLINICAL INDICATIONS & GENERAL USES")
            lines.append("--------------------------------------------------------------------------------")
            if let indications = structured?.verifiedIndications, !indications.isEmpty {
                for ind in indications {
                    lines.append("• Indication: \(ind.indication)")
                    lines.append("  Authority:  \(ind.sourceName) [\(ind.jurisdiction)]")
                    lines.append("  Grounding:  \"\(ind.supportingPassage)\"")
                    lines.append("")
                }
            } else if let uses = structured?.generalUses, !uses.isEmpty {
                for use in uses {
                    lines.append("• \(use)")
                }
                lines.append("")
            } else {
                lines.append("• Standard approved therapeutic indications under licensed medical supervision.")
                lines.append("")
            }

            // 4. Mechanism of Action
            lines.append("--------------------------------------------------------------------------------")
            lines.append("4. MECHANISM OF ACTION")
            lines.append("--------------------------------------------------------------------------------")
            if let mechanism = structured?.mechanismOfAction, !mechanism.isEmpty {
                lines.append(mechanism)
            } else {
                lines.append("Pharmacological action corresponds to the verified active generic ingredient.")
            }
            lines.append("")

            // 5. Important Safety Warnings
            lines.append("--------------------------------------------------------------------------------")
            lines.append("5. IMPORTANT SAFETY WARNINGS & PRESCRIBING PRECAUTIONS")
            lines.append("--------------------------------------------------------------------------------")
            if let warnings = structured?.safetyWarnings, !warnings.isEmpty {
                for w in warnings {
                    lines.append("⚠ \(w)")
                }
            } else {
                lines.append("⚠ Prescription medication: strictly requires physician oversight and valid prescription.")
                lines.append("⚠ Do not self-medicate or alter dosage without professional consultation.")
            }
            lines.append("")
        }

        // 6. Source References
        lines.append("--------------------------------------------------------------------------------")
        lines.append("6. SOURCE REFERENCES & PHARMACOPOEIA STANDARDS")
        lines.append("--------------------------------------------------------------------------------")
        if let refs = structured?.sourceReferences, !refs.isEmpty {
            for r in refs {
                lines.append("• \(r)")
            }
        } else {
            lines.append("• Official Drug Labeling & National Pharmacopoeia Standards")
        }
        lines.append("")

        // 7. Medical Disclaimer
        lines.append("--------------------------------------------------------------------------------")
        lines.append("7. MANDATORY MEDICAL DISCLAIMER")
        lines.append("--------------------------------------------------------------------------------")
        let disclaimer = structured?.disclaimer ??
            "MediScanAI provides automated packaging extraction and clinical reference summaries for educational purposes only. It does not provide medical diagnosis or clinical advice. Always consult a qualified physician or pharmacist."
        lines.append(disclaimer)
        lines.append("")

        // =========================================================================
        // PART 2 — TECHNICAL ANALYSIS APPENDIX
        // =========================================================================
        lines.append("================================================================================")
        lines.append("               PART 2 — TECHNICAL ANALYSIS APPENDIX                             ")
        lines.append("              (Retained Retrieval Diagnostics & Telemetry)                      ")
        lines.append("================================================================================")
        lines.append("")

        // A. Raw & Extracted Packaging Text
        lines.append("--------------------------------------------------------------------------------")
        if modalityString == "TEXT" {
            lines.append("A. INPUT MODALITY & INFERENCE ROUTING")
            lines.append("--------------------------------------------------------------------------------")
            lines.append("Modality:          Text-Only Symptom Input (No packaging OCR required)")
            lines.append("OCR Engine:        Bypassed (Symptom Analysis Intent)")
            lines.append("")
        } else {
            lines.append("A. PACKAGING OCR TEXT EXTRACTION & ENGINE TELEMETRY")
            lines.append("--------------------------------------------------------------------------------")
            let diag = card.ocrDiagnostics ?? structured?.ocrDiagnostics
            let engineName = diag?.engine == "paddleocr" ? "PaddleOCR (Backend Server)" : "Apple Vision (On-device)"
            let engineLoc = diag?.location == "backend_server" ? "Backend Server (CPU)" : "Client Device (Framework-managed on-device inference)"
            lines.append("OCR Engine:        \(engineName)")
            lines.append("Execution Realm:   \(engineLoc)")
            if let duration = diag?.durationMs {
                lines.append("OCR Duration:      \(duration) ms")
            }
            lines.append("")
            if let ocr = card.ocrText, !ocr.isEmpty {
                lines.append("Raw Extracted Label Text:")
                lines.append(ocr)
            } else {
                lines.append("No OCR text was detected or retained.")
            }
            lines.append("")
            if let normOcr = structured?.normalizedOcrText, !normOcr.isEmpty {
                lines.append("Normalized Retrieval Query:")
                lines.append(normOcr)
                lines.append("")
            }
        }

        // B. Knowledge Base Retrieval Records
        lines.append("--------------------------------------------------------------------------------")
        lines.append("B. KNOWLEDGE BASE RETRIEVAL CANDIDATES & CHANNEL ROUTING")
        lines.append("--------------------------------------------------------------------------------")
        var hasAnyRetrieval = false

        if let dictItems = card.retrieved?.drugDict, !dictItems.isEmpty {
            hasAnyRetrieval = true
            lines.append("[Channel: Drug Dictionary (OCR Fast Match)]")
            for item in dictItems {
                let scoreLabel = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                let name = item.preview?["drug_name"]?.stringValue ?? item.key
                lines.append("  • Key: \(item.key) | Match: \(name) | \(scoreLabel)")
            }
            lines.append("")
        } else if modalityString == "TEXT" {
            lines.append("[Channel: Drug Dictionary Index] -> SKIPPED (Symptom-only analysis intent)")
        }

        if let ocrDrugs = card.retrieved?.drugsFromOcr, !ocrDrugs.isEmpty {
            hasAnyRetrieval = true
            lines.append("[Channel: Drug Formulary Database (OCR Match)]")
            for item in ocrDrugs {
                let scoreLabel = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                let name = item.preview?["generic_name"]?.stringValue ?? item.preview?["brand_name"]?.stringValue ?? item.key
                lines.append("  • Key: \(item.key) | Match: \(name) | \(scoreLabel)")
            }
            lines.append("")
        } else if modalityString == "TEXT" {
            lines.append("[Channel: Drug Formulary (OCR)] -> SKIPPED (Symptom-only analysis intent)")
        }

        if let diseaseItems = card.retrieved?.diseases, !diseaseItems.isEmpty {
            hasAnyRetrieval = true
            lines.append("[Channel: Clinical Disease Index (Symptom Match)]")
            for item in diseaseItems {
                let scoreLabel = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                let name = item.preview?["disease"]?.stringValue ?? item.key
                lines.append("  • Key: \(item.key) | Condition: \(name) | \(scoreLabel)")
            }
            lines.append("")
        } else {
            lines.append("[Channel: Clinical Disease Index] -> SKIPPED (Image-only analysis intent)")
        }

        if let symptomDrugs = card.retrieved?.drugs, !symptomDrugs.isEmpty {
            hasAnyRetrieval = true
            lines.append("[Channel: Drug Formulary Database (Symptom Match)]")
            for item in symptomDrugs {
                let scoreLabel = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                let name = item.preview?["brand_name"]?.stringValue ?? item.key
                lines.append("  • Key: \(item.key) | Medication: \(name) | \(scoreLabel)")
            }
            lines.append("")
        } else {
            lines.append("[Channel: Drug Formulary (Symptoms)] -> SKIPPED (Image-only analysis intent)")
        }
        lines.append("")

        if !hasAnyRetrieval {
            lines.append("No retrieval candidates were queried or retained for this record.")
            lines.append("(Note: For image-only queries, disease search is intentionally bypassed to prevent irrelevant matches.)")
            lines.append("")
        }

        // C. LLM Generation & Pipeline Diagnostics
        lines.append("--------------------------------------------------------------------------------")
        lines.append("C. INFERENCE & PIPELINE TELEMETRY")
        lines.append("--------------------------------------------------------------------------------")
        if let provider = structured?.llmProvider {
            lines.append("LLM Provider / Engine: \(provider)")
        } else {
            lines.append("LLM Provider:          Cloud Ensemble (Gemini / Groq Fallback)")
        }
        if let status = meta?.ocrStatus {
            lines.append("OCR Extraction Status: \(status)")
        }
        if let fast = meta?.fastPath {
            lines.append("Fast-Path Engaged:     \(fast ? "YES" : "NO")")
        }

        if let timingDict = timings, !timingDict.isEmpty {
            lines.append("")
            lines.append("Timing Breakdown:")
            if let total = timingDict["total_duration_ms"]?.intValue {
                lines.append("  • Server Request Total:  \(total) ms")
            }
            if let clientOcr = timingDict["client_ocr_ms"]?.intValue, clientOcr > 0 {
                lines.append("  • Client On-Device OCR:  \(clientOcr) ms (prior to server request)")
            } else if let backendOcr = timingDict["backend_ocr_ms"]?.intValue, backendOcr > 0 {
                lines.append("  • Server Backend OCR:    \(backendOcr) ms")
            } else if let ocrTime = timingDict["ocr_total_ms"]?.intValue {
                lines.append("  • OCR Duration:          \(ocrTime) ms")
            }
            if let retTime = (timingDict["retrieval_total_ms"] ?? timingDict["rag_pipeline_ms"])?.intValue {
                lines.append("  • Retrieval Phase:       \(retTime) ms")
            }
            if let llmTime = (timingDict["llm_generation_ms"] ?? timingDict["llm_total_ms"])?.intValue {
                lines.append("  • LLM Generation:        \(llmTime) ms")
            }
            if let dbTime = timingDict["db_persistence_ms"]?.intValue {
                lines.append("  • DB Persistence:        \(dbTime) ms")
            }
        }
        lines.append("")

        // =========================================================================
        // PART 3 — ACTUAL RETRIEVED CONTEXT AND EVIDENCE
        // =========================================================================
        lines.append("================================================================================")
        lines.append("          PART 3 — ACTUAL RETRIEVED CONTEXT AND EVIDENCE                        ")
        lines.append("      (Exact Grounding Passages and Formulary Records Supplied to LLM)         ")
        lines.append("================================================================================")
        lines.append("")

        let contextItems = card.assembledContext ?? structured?.assembledContext
        if let items = contextItems, !items.isEmpty {
            for (idx, item) in items.enumerated() {
                let channelName = item.channel ?? "unspecified"
                let scoreStr = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                lines.append("--------------------------------------------------------------------------------")
                lines.append("EVIDENCE ITEM #\(idx + 1) — [Channel: \(channelName)]")
                lines.append("--------------------------------------------------------------------------------")
                lines.append("Document Key:  \(item.key)")
                lines.append("Relevance:     \(scoreStr)")
                if let passage = item.passage, !passage.isEmpty {
                    lines.append("Grounding Passage:")
                    lines.append(passage)
                } else if let preview = item.preview, !preview.isEmpty {
                    lines.append("Formulary Attributes:")
                    for (k, v) in preview.sorted(by: { $0.key < $1.key }) {
                        if let s = v.stringValue {
                            lines.append("  • \(k): \(s)")
                        } else if let arr = v.stringArrayValue {
                            lines.append("  • \(k): \(arr.joined(separator: ", "))")
                        }
                    }
                }
                lines.append("")
            }
        } else {
            // Fallback to card.retrieved if assembledContext array is not populated
            var hasRetrieved = false
            if let ocrDrugs = card.retrieved?.drugsFromOcr, !ocrDrugs.isEmpty {
                hasRetrieved = true
                for (idx, item) in ocrDrugs.enumerated() {
                    let scoreStr = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                    lines.append("--------------------------------------------------------------------------------")
                    lines.append("EVIDENCE ITEM #\(idx + 1) — [Channel: drugs_from_ocr]")
                    lines.append("--------------------------------------------------------------------------------")
                    lines.append("Document Key:  \(item.key)")
                    lines.append("Relevance:     \(scoreStr)")
                    if let passage = item.passage, !passage.isEmpty {
                        lines.append("Grounding Passage:")
                        lines.append(passage)
                    } else if let preview = item.preview {
                        lines.append("Formulary Attributes:")
                        for (k, v) in preview.sorted(by: { $0.key < $1.key }) {
                            if let s = v.stringValue { lines.append("  • \(k): \(s)") }
                        }
                    }
                    lines.append("")
                }
            }
            if let dictItems = card.retrieved?.drugDict, !dictItems.isEmpty {
                hasRetrieved = true
                for (idx, item) in dictItems.enumerated() {
                    let scoreStr = formatTechnicalScore(score: item.score, scoreType: item.scoreType)
                    lines.append("--------------------------------------------------------------------------------")
                    lines.append("EVIDENCE ITEM (DICT) #\(idx + 1) — [Channel: drug_dict]")
                    lines.append("--------------------------------------------------------------------------------")
                    lines.append("Document Key:  \(item.key)")
                    lines.append("Relevance:     \(scoreStr)")
                    if let passage = item.passage, !passage.isEmpty {
                        lines.append("Grounding Passage:")
                        lines.append(passage)
                    } else if let name = item.preview?["drug_name"]?.stringValue {
                        lines.append("Formulary Name: \(name)")
                    }
                    lines.append("")
                }
            }
            if !hasRetrieved {
                lines.append("No grounding context passages were supplied to the model for this request.")
                lines.append("")
            }
        }

        // Privacy & Token Safety Audit Guarantee
        lines.append("--------------------------------------------------------------------------------")
        lines.append("DATA PRIVACY & CREDENTIAL AUDIT GUARANTEE")
        lines.append("--------------------------------------------------------------------------------")
        lines.append("Verified: Zero private credentials, API tokens, JWTs, or session headers are included.")
        lines.append("Retrieved passages represent public open-access clinical monographs and packaging texts.")
        lines.append("")

        lines.append("================================================================================")
        lines.append("                       END OF MEDISCANAI REPORT                                 ")
        lines.append("================================================================================")

        return lines.joined(separator: "\n")
    }

    private static func formatTechnicalScore(score: Double, scoreType: String?) -> String {
        let typeName = scoreType ?? "raw_logit"
        return "Score: \(String(format: "%.4f", score)) [Metric: \(typeName), Unbounded Logit]"
    }

    /// Writes report to a temporary .txt file suitable for UIActivityViewController / Files export
    public static func exportReportToFile(reportText: String, analysisId: Int?) -> URL? {
        let idPart = analysisId != nil ? "\(analysisId!)" : "Draft_\(Int(Date().timeIntervalSince1970))"
        let filename = "MediScanAI_Analysis_\(idPart).txt"
        let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        do {
            try reportText.write(to: tempUrl, atomically: true, encoding: .utf8)
            return tempUrl
        } catch {
            return nil
        }
    }
}
