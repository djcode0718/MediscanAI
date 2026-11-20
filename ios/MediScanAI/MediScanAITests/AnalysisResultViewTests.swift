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
}
