import XCTest
import SwiftUI
@testable import MediScanAI

final class AnalysisResultViewTests: XCTestCase {

    private func createTestResult(
        ocrStatus: String = "SUCCESS",
        mismatch: String? = nil,
        fastPath: Bool = false
    ) -> AnalysisResultResponse {
        AnalysisResultResponse(
            card: AnalysisSummaryCard(
                userText: "Headache",
                ocrText: "IBUPROFEN 200MG",
                llmOutput: "### AI Health Information\nIbuprofen NSAID assessment.",
                retrieved: RetrievedEntities(
                    diseases: [
                        RetrievedItem(key: "D001", score: 0.92, preview: ["disease": .string("Migraine")])
                    ],
                    drugs: [
                        RetrievedItem(key: "DRUG01", score: 0.98, preview: ["generic_name": .string("Ibuprofen")])
                    ],
                    drugDict: []
                )
            ),
            meta: AnalysisMetadata(
                mismatch: mismatch,
                mismatchDetails: mismatch != nil ? "Packaging mismatch detail" : "Verified packaging",
                ocrStatus: ocrStatus,
                fastPath: fastPath
            ),
            analysisId: 42,
            timings: [
                "total_duration_ms": .integer(1450),
                "ocr_total_ms": .integer(320)
            ]
        )
    }

    func testAnalysisResultViewInitialization() {
        let result = createTestResult()
        var dismissed = false
        let view = AnalysisResultView(result: result) {
            dismissed = true
        }

        XCTAssertNotNil(view.body)
        view.onDismiss()
        XCTAssertTrue(dismissed)
    }

    func testAnalysisResultViewWithPackagingMismatch() {
        let result = createTestResult(ocrStatus: "SUCCESS", mismatch: "Brand mismatch detected")
        let view = AnalysisResultView(result: result, onDismiss: {})
        XCTAssertNotNil(view.body)
        XCTAssertEqual(view.result.meta?.mismatch, "Brand mismatch detected")
    }

    func testAnalysisResultViewWithFailedOCR() {
        let result = createTestResult(ocrStatus: "FAILED")
        let view = AnalysisResultView(result: result, onDismiss: {})
        XCTAssertNotNil(view.body)
        XCTAssertEqual(view.result.meta?.ocrStatus, "FAILED")
    }

    func testStructuredAnalysisReportDecoding() throws {
        let json = """
        {
            "medicine_name": "Tofacitinib Tablets IP 5 mg",
            "brand_name": "Facitinib",
            "active_ingredient": "Tofacitinib",
            "strength": "5 mg",
            "dosage_form": "Tablets",
            "identification_confidence": "HIGH",
            "identification_evidence": "Declared on strip",
            "general_uses": ["Rheumatoid arthritis", "Ulcerative colitis"],
            "mechanism_of_action": "JAK inhibitor",
            "safety_warnings": ["Serious infection risk", "Cardiovascular events"],
            "suitability_state": "NOT_ASSESSED",
            "suitability_explanation": "No symptoms were described.",
            "disclaimer": "Informational only.",
            "source_references": ["US FDA", "IP Monograph"]
        }
        """.data(using: .utf8)!

        let report = try JSONDecoder().decode(StructuredAnalysisReport.self, from: json)
        XCTAssertEqual(report.medicineName, "Tofacitinib Tablets IP 5 mg")
        XCTAssertEqual(report.activeIngredient, "Tofacitinib")
        XCTAssertEqual(report.suitabilityState, "NOT_ASSESSED")
        XCTAssertEqual(report.generalUses?.count, 2)
        XCTAssertEqual(report.safetyWarnings?.count, 2)
    }

    func testAnalysisReportExporterGeneratesPart1AndPart2() {
        let structured = StructuredAnalysisReport(
            medicineName: "Tofacitinib Tablets IP 5 mg",
            brandName: "Facitinib",
            activeIngredient: "Tofacitinib",
            strength: "5 mg",
            dosageForm: "Tablets",
            identificationConfidence: "HIGH",
            identificationEvidence: "Packaging label match",
            generalUses: ["Rheumatoid arthritis", "Psoriatic arthritis"],
            mechanismOfAction: "Janus kinase inhibitor",
            safetyWarnings: ["Serious infections", "Cardiovascular risk"],
            suitabilityState: "NOT_ASSESSED",
            suitabilityExplanation: "No symptoms provided; suitability not assessed.",
            disclaimer: "Medical disclaimer text.",
            sourceReferences: ["US FDA", "IP Monograph"]
        )

        let card = AnalysisSummaryCard(
            userText: nil,
            ocrText: "Tofacitinib Tablets IP 5 mg Facitinib",
            llmOutput: "Output",
            retrieved: RetrievedEntities(
                drugDict: [
                    RetrievedItem(key: "drug_123", score: -1.24, preview: ["drug_name": .string("Tofacitinib")], scoreType: "cross_encoder_logit", channel: "drug_dict")
                ]
            ),
            structuredReport: structured
        )

        let timings: [String: TimingValue] = [
            "total_duration_ms": .integer(12500),
            "ocr_total_ms": .integer(6800),
            "llm_total_ms": .integer(4200)
        ]

        let reportText = AnalysisReportExporter.generateTextReport(
            analysisId: 101,
            createdAt: Date(),
            modality: "IMAGE",
            card: card,
            meta: AnalysisMetadata(ocrStatus: "SUCCESS"),
            timings: timings
        )

        // Part 1 Assertions
        XCTAssertTrue(reportText.contains("PART 1 — USER-FACING MEDICINE ANALYSIS"))
        XCTAssertTrue(reportText.contains("Tofacitinib Tablets IP 5 mg"))
        XCTAssertTrue(reportText.contains("Active Ingredient: Tofacitinib"))
        XCTAssertTrue(reportText.contains("Suitability Status: [NOT_ASSESSED]"))
        XCTAssertTrue(reportText.contains("Rheumatoid arthritis"))
        XCTAssertTrue(reportText.contains("Janus kinase inhibitor"))
        XCTAssertTrue(reportText.contains("Serious infections"))

        // Part 2 Assertions
        XCTAssertTrue(reportText.contains("PART 2 — TECHNICAL ANALYSIS APPENDIX"))
        XCTAssertTrue(reportText.contains("PACKAGING OCR TEXT EXTRACTION"))
        XCTAssertTrue(reportText.contains("Tofacitinib Tablets IP 5 mg Facitinib"))
        XCTAssertTrue(reportText.contains("KNOWLEDGE BASE RETRIEVAL CANDIDATES"))
        XCTAssertTrue(reportText.contains("drug_123"))
        XCTAssertTrue(reportText.contains("INFERENCE & PIPELINE TELEMETRY"))
        XCTAssertTrue(reportText.contains("12500 ms"))
        XCTAssertFalse(reportText.contains("% match")) // Never format logits as % match

        // Part 3 Assertions
        XCTAssertTrue(reportText.contains("PART 3 — ACTUAL RETRIEVED CONTEXT AND EVIDENCE"))
        XCTAssertTrue(reportText.contains("EVIDENCE ITEM"))
        XCTAssertTrue(reportText.contains("DATA PRIVACY & CREDENTIAL AUDIT GUARANTEE"))
        XCTAssertTrue(reportText.contains("Zero private credentials"))
    }

    func testAnalysisReportExporterExportToFile() {
        let text = "Test Report Content"
        let fileUrl = AnalysisReportExporter.exportReportToFile(reportText: text, analysisId: 99)
        XCTAssertNotNil(fileUrl)
        XCTAssertTrue(fileUrl?.lastPathComponent == "MediScanAI_Analysis_99.txt")

        if let url = fileUrl {
            let loaded = try? String(contentsOf: url)
            XCTAssertEqual(loaded, text)
            try? FileManager.default.removeItem(at: url)
        }
    }

    func testAnalysisResultResponseConversionFromDetail() {
        let card = AnalysisSummaryCard(
            userText: nil,
            ocrText: "RIBOFLAVIN 10MG",
            llmOutput: "Riboflavin analysis",
            retrieved: nil,
            structuredReport: StructuredAnalysisReport(medicineName: "Riboflavin Tablets IP 10 mg")
        )
        let detail = AnalysisDetailResponse(
            id: 77,
            userId: 20,
            modality: "image",
            status: "completed",
            verdict: "Riboflavin Tablets IP 10 mg — Personal suitability not assessed",
            summaryCard: card,
            processingDurationMs: 450,
            createdAt: Date()
        )

        let result = AnalysisResultResponse(from: detail)
        XCTAssertEqual(result.analysisId, 77)
        XCTAssertEqual(result.card.ocrText, "RIBOFLAVIN 10MG")
        XCTAssertEqual(result.structuredReport?.medicineName, "Riboflavin Tablets IP 10 mg")
        XCTAssertEqual(result.timings?["total_duration_ms"]?.intValue, 450)
    }

    func testAnalysisReportExporterWithVerifiedIndicationsAndDiagnostics() {
        let structured = StructuredAnalysisReport(
            medicineName: "Facitinib (Tofacitinib Tablets IP 5 mg)",
            brandName: "Facitinib",
            activeIngredient: "Tofacitinib",
            strength: "5 mg",
            dosageForm: "Tablets",
            identificationConfidence: "HIGH",
            generalUses: ["Rheumatoid arthritis"],
            verifiedIndications: [
                VerifiedIndication(
                    indication: "Rheumatoid arthritis in adults",
                    sourceName: "Indian Pharmacopoeia Monograph",
                    jurisdiction: "India (CDSCO / IP)",
                    supportingPassage: "Indicated for treatment of adult rheumatoid arthritis."
                )
            ],
            mechanismOfAction: "Janus kinase (JAK) inhibitor",
            safetyWarnings: ["Boxed Warning: Serious infections"],
            suitabilityState: "NOT_ASSESSED",
            suitabilityExplanation: "Only medicine packaging was provided. Personal suitability cannot be assessed without relevant clinical information and a qualified healthcare professional's evaluation.",
            ocrDiagnostics: OCRDiagnostics(engine: "apple_vision", location: "on_device", durationMs: 1120, status: "SUCCESS", fallbackOccurred: false)
        )

        let card = AnalysisSummaryCard(
            userText: nil,
            ocrText: "Facitinib 5 Tofacitinib Tablets IP 5 mg",
            llmOutput: "Sample LLM",
            retrieved: RetrievedEntities(diseases: [], drugs: [], drugDict: []),
            structuredReport: structured,
            ocrDiagnostics: OCRDiagnostics(engine: "apple_vision", location: "on_device", durationMs: 1120, status: "SUCCESS", fallbackOccurred: false)
        )

        let reportText = AnalysisReportExporter.generateTextReport(
            analysisId: 105,
            card: card,
            meta: AnalysisMetadata(mismatch: nil, mismatchDetails: nil, ocrStatus: "SUCCESS", fastPath: false),
            timings: ["total_duration_ms": .integer(1500), "ocr_total_ms": .integer(1120)]
        )

        XCTAssertTrue(reportText.contains("Indian Pharmacopoeia Monograph [India (CDSCO / IP)]"))
        XCTAssertTrue(reportText.contains("Apple Vision (On-device)"))
        XCTAssertTrue(reportText.contains("SKIPPED (Image-only analysis intent)"))
        XCTAssertTrue(reportText.contains("Only medicine packaging was provided"))
    }
}
