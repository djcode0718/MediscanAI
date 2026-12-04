import Foundation

// MARK: - Heterogeneous Preview Value

public enum PreviewValue: Codable, Equatable {
    case string(String)
    case stringArray([String])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([String].self) {
            self = .stringArray(array)
        } else {
            throw DecodingError.typeMismatch(
                PreviewValue.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected String or [String] for PreviewValue"
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s):
            try container.encode(s)
        case .stringArray(let arr):
            try container.encode(arr)
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var stringArrayValue: [String]? {
        if case .stringArray(let arr) = self { return arr }
        return nil
    }
}

// MARK: - Heterogeneous Timing Value

public enum TimingValue: Codable, Equatable {
    case integer(Int)
    case boolean(Bool)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self = .integer(intVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .boolean(boolVal)
        } else {
            throw DecodingError.typeMismatch(
                TimingValue.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected Int or Bool for TimingValue"
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .integer(let i):
            try container.encode(i)
        case .boolean(let b):
            try container.encode(b)
        }
    }

    public var intValue: Int? {
        if case .integer(let i) = self { return i }
        return nil
    }

    public var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }
}

// MARK: - Retrieved Entity Item

public struct RetrievedItem: Codable, Equatable {
    public let key: String
    public let score: Double
    public let preview: [String: PreviewValue]?
    public let scoreType: String?
    public let channel: String?
    public let passage: String?

    public init(
        key: String,
        score: Double,
        preview: [String: PreviewValue]? = nil,
        scoreType: String? = nil,
        channel: String? = nil,
        passage: String? = nil
    ) {
        self.key = key
        self.score = score
        self.preview = preview
        self.scoreType = scoreType
        self.channel = channel
        self.passage = passage
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case score
        case preview
        case scoreType = "score_type"
        case channel
        case passage
    }
}

// MARK: - Retrieved Evidence Context Item

public struct RetrievedEvidenceItem: Codable, Equatable {
    public let key: String
    public let score: Double
    public let channel: String?
    public let scoreType: String?
    public let passage: String?
    public let preview: [String: PreviewValue]?

    public init(
        key: String,
        score: Double,
        channel: String? = nil,
        scoreType: String? = nil,
        passage: String? = nil,
        preview: [String: PreviewValue]? = nil
    ) {
        self.key = key
        self.score = score
        self.channel = channel
        self.scoreType = scoreType
        self.passage = passage
        self.preview = preview
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case score
        case channel
        case scoreType = "score_type"
        case passage
        case preview
    }
}

// MARK: - Evidence Grounding & Diagnostics Models

public struct VerifiedIndication: Codable, Equatable {
    public let indication: String
    public let sourceName: String
    public let jurisdiction: String
    public let supportingPassage: String

    public init(
        indication: String,
        sourceName: String,
        jurisdiction: String,
        supportingPassage: String
    ) {
        self.indication = indication
        self.sourceName = sourceName
        self.jurisdiction = jurisdiction
        self.supportingPassage = supportingPassage
    }

    private enum CodingKeys: String, CodingKey {
        case indication
        case sourceName = "source_name"
        case jurisdiction
        case supportingPassage = "supporting_passage"
    }
}

public struct OCRDiagnostics: Codable, Equatable {
    public let engine: String?
    public let location: String?
    public let durationMs: Int?
    public let status: String?
    public let fallbackOccurred: Bool?

    public init(
        engine: String? = nil,
        location: String? = nil,
        durationMs: Int? = nil,
        status: String? = nil,
        fallbackOccurred: Bool? = nil
    ) {
        self.engine = engine
        self.location = location
        self.durationMs = durationMs
        self.status = status
        self.fallbackOccurred = fallbackOccurred
    }

    private enum CodingKeys: String, CodingKey {
        case engine
        case location
        case durationMs = "duration_ms"
        case status
        case fallbackOccurred = "fallback_occurred"
    }
}

// MARK: - Structured Analysis Report

public struct StructuredAnalysisReport: Codable, Equatable {
    public let medicineName: String?
    public let brandName: String?
    public let activeIngredient: String?
    public let strength: String?
    public let dosageForm: String?
    public let identificationConfidence: String?
    public let identificationEvidence: String?
    public let generalUses: [String]?
    public let verifiedIndications: [VerifiedIndication]?
    public let possibleConditions: [String]?
    public let mechanismOfAction: String?
    public let safetyWarnings: [String]?
    public let suitabilityState: String?
    public let suitabilityExplanation: String?
    public let disclaimer: String?
    public let sourceReferences: [String]?
    public let normalizedOcrText: String?
    public let llmProvider: String?
    public let assembledContext: [RetrievedEvidenceItem]?
    public let ocrDiagnostics: OCRDiagnostics?

    public init(
        medicineName: String? = nil,
        brandName: String? = nil,
        activeIngredient: String? = nil,
        strength: String? = nil,
        dosageForm: String? = nil,
        identificationConfidence: String? = nil,
        identificationEvidence: String? = nil,
        generalUses: [String]? = nil,
        verifiedIndications: [VerifiedIndication]? = nil,
        possibleConditions: [String]? = nil,
        mechanismOfAction: String? = nil,
        safetyWarnings: [String]? = nil,
        suitabilityState: String? = nil,
        suitabilityExplanation: String? = nil,
        disclaimer: String? = nil,
        sourceReferences: [String]? = nil,
        normalizedOcrText: String? = nil,
        llmProvider: String? = nil,
        assembledContext: [RetrievedEvidenceItem]? = nil,
        ocrDiagnostics: OCRDiagnostics? = nil
    ) {
        self.medicineName = medicineName
        self.brandName = brandName
        self.activeIngredient = activeIngredient
        self.strength = strength
        self.dosageForm = dosageForm
        self.identificationConfidence = identificationConfidence
        self.identificationEvidence = identificationEvidence
        self.generalUses = generalUses
        self.verifiedIndications = verifiedIndications
        self.possibleConditions = possibleConditions
        self.mechanismOfAction = mechanismOfAction
        self.safetyWarnings = safetyWarnings
        self.suitabilityState = suitabilityState
        self.suitabilityExplanation = suitabilityExplanation
        self.disclaimer = disclaimer
        self.sourceReferences = sourceReferences
        self.normalizedOcrText = normalizedOcrText
        self.llmProvider = llmProvider
        self.assembledContext = assembledContext
        self.ocrDiagnostics = ocrDiagnostics
    }

    private enum CodingKeys: String, CodingKey {
        case medicineName = "medicine_name"
        case brandName = "brand_name"
        case activeIngredient = "active_ingredient"
        case strength
        case dosageForm = "dosage_form"
        case identificationConfidence = "identification_confidence"
        case identificationEvidence = "identification_evidence"
        case generalUses = "general_uses"
        case verifiedIndications = "verified_indications"
        case possibleConditions = "possible_conditions"
        case mechanismOfAction = "mechanism_of_action"
        case safetyWarnings = "safety_warnings"
        case suitabilityState = "suitability_state"
        case suitabilityExplanation = "suitability_explanation"
        case disclaimer
        case sourceReferences = "source_references"
        case normalizedOcrText = "normalized_ocr_text"
        case llmProvider = "llm_provider"
        case assembledContext = "assembled_context"
        case ocrDiagnostics = "ocr_diagnostics"
    }
}

// MARK: - Retrieved Entities Container

public struct RetrievedEntities: Codable, Equatable {
    public let diseases: [RetrievedItem]?
    public let drugs: [RetrievedItem]?
    public let drugDict: [RetrievedItem]?
    public let drugsFromOcr: [RetrievedItem]?
    public let graphDiseases: [RetrievedItem]?
    public let graphDrugs: [RetrievedItem]?

    public init(
        diseases: [RetrievedItem]? = nil,
        drugs: [RetrievedItem]? = nil,
        drugDict: [RetrievedItem]? = nil,
        drugsFromOcr: [RetrievedItem]? = nil,
        graphDiseases: [RetrievedItem]? = nil,
        graphDrugs: [RetrievedItem]? = nil
    ) {
        self.diseases = diseases
        self.drugs = drugs
        self.drugDict = drugDict
        self.drugsFromOcr = drugsFromOcr
        self.graphDiseases = graphDiseases
        self.graphDrugs = graphDrugs
    }

    private enum CodingKeys: String, CodingKey {
        case diseases
        case drugs
        case drugDict = "drug_dict"
        case drugsFromOcr = "drugs_from_ocr"
        case graphDiseases = "graph_diseases"
        case graphDrugs = "graph_drugs"
    }
}

// MARK: - Analysis Summary Card

public struct AnalysisSummaryCard: Codable, Equatable {
    public let userText: String?
    public let ocrText: String?
    public let llmOutput: String?
    public let retrieved: RetrievedEntities?
    public let structuredReport: StructuredAnalysisReport?
    public let assembledContext: [RetrievedEvidenceItem]?
    public let ocrDiagnostics: OCRDiagnostics?

    public init(
        userText: String? = nil,
        ocrText: String? = nil,
        llmOutput: String? = nil,
        retrieved: RetrievedEntities? = nil,
        structuredReport: StructuredAnalysisReport? = nil,
        assembledContext: [RetrievedEvidenceItem]? = nil,
        ocrDiagnostics: OCRDiagnostics? = nil
    ) {
        self.userText = userText
        self.ocrText = ocrText
        self.llmOutput = llmOutput
        self.retrieved = retrieved
        self.structuredReport = structuredReport
        self.assembledContext = assembledContext
        self.ocrDiagnostics = ocrDiagnostics
    }

    private enum CodingKeys: String, CodingKey {
        case userText = "user_text"
        case ocrText = "ocr_text"
        case llmOutput = "llm_output"
        case retrieved
        case structuredReport = "structured_report"
        case assembledContext = "assembled_context"
        case ocrDiagnostics = "ocr_diagnostics"
    }
}

// MARK: - Analysis Metadata

public struct AnalysisMetadata: Codable, Equatable {
    public let mismatch: String?
    public let mismatchDetails: String?
    public let ocrStatus: String?
    public let fastPath: Bool?
    public let ocrErrorType: String?
    public let modality: String?
    public let analysisIntent: String?

    public init(
        mismatch: String? = nil,
        mismatchDetails: String? = nil,
        ocrStatus: String? = nil,
        fastPath: Bool? = nil,
        ocrErrorType: String? = nil,
        modality: String? = nil,
        analysisIntent: String? = nil
    ) {
        self.mismatch = mismatch
        self.mismatchDetails = mismatchDetails
        self.ocrStatus = ocrStatus
        self.fastPath = fastPath
        self.ocrErrorType = ocrErrorType
        self.modality = modality
        self.analysisIntent = analysisIntent
    }

    private enum CodingKeys: String, CodingKey {
        case mismatch
        case mismatchDetails = "mismatch_details"
        case ocrStatus = "ocr_status"
        case fastPath = "fast_path"
        case ocrErrorType = "ocr_error_type"
        case modality
        case analysisIntent = "analysis_intent"
    }
}

// MARK: - Live Analysis Result Response (POST /api/analyze)

public struct AnalysisResultResponse: Codable, Equatable {
    public let card: AnalysisSummaryCard
    public let meta: AnalysisMetadata?
    public let analysisId: Int?
    public let timings: [String: TimingValue]?
    public let structuredReport: StructuredAnalysisReport?
    public let modality: String?
    public let analysisIntent: String?

    public init(
        card: AnalysisSummaryCard,
        meta: AnalysisMetadata? = nil,
        analysisId: Int? = nil,
        timings: [String: TimingValue]? = nil,
        structuredReport: StructuredAnalysisReport? = nil,
        modality: String? = nil,
        analysisIntent: String? = nil
    ) {
        self.card = card
        self.meta = meta
        self.analysisId = analysisId
        self.timings = timings
        self.structuredReport = structuredReport ?? card.structuredReport
        self.modality = modality
        self.analysisIntent = analysisIntent
    }

    private enum CodingKeys: String, CodingKey {
        case card
        case meta
        case analysisId = "analysis_id"
        case timings
        case structuredReport = "structured_report"
        case modality
        case analysisIntent = "analysis_intent"
    }
}

// MARK: - Analysis List Item (GET /api/analyses item)

public struct AnalysisListItem: Codable, Equatable, Identifiable {
    public let id: Int
    public let modality: String
    public let status: String
    public let verdict: String?
    public let processingDurationMs: Int?
    public let createdAt: Date

    public init(
        id: Int,
        modality: String,
        status: String,
        verdict: String? = nil,
        processingDurationMs: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.modality = modality
        self.status = status
        self.verdict = verdict
        self.processingDurationMs = processingDurationMs
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case modality
        case status
        case verdict
        case processingDurationMs = "processing_duration_ms"
        case createdAt = "created_at"
    }
}

// MARK: - Paginated Analysis List Response (GET /api/analyses)

public struct AnalysisListResponse: Codable, Equatable {
    public let items: [AnalysisListItem]
    public let total: Int
    public let limit: Int
    public let offset: Int

    public init(items: [AnalysisListItem], total: Int, limit: Int, offset: Int) {
        self.items = items
        self.total = total
        self.limit = limit
        self.offset = offset
    }
}

// MARK: - Detailed Persisted Analysis Response (GET /api/analyses/{id})

public struct AnalysisDetailResponse: Codable, Equatable, Identifiable {
    public let id: Int
    public let userId: Int
    public let modality: String
    public let status: String
    public let verdict: String?
    public let summaryCard: AnalysisSummaryCard
    public let processingDurationMs: Int?
    public let createdAt: Date

    public init(
        id: Int,
        userId: Int,
        modality: String,
        status: String,
        verdict: String? = nil,
        summaryCard: AnalysisSummaryCard,
        processingDurationMs: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.userId = userId
        self.modality = modality
        self.status = status
        self.verdict = verdict
        self.summaryCard = summaryCard
        self.processingDurationMs = processingDurationMs
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case modality
        case status
        case verdict
        case summaryCard = "summary_card"
        case processingDurationMs = "processing_duration_ms"
        case createdAt = "created_at"
    }
}

// MARK: - Analysis Deletion Response (DELETE /api/analyses/{id})

public struct AnalysisDeleteResponse: Codable, Equatable {
    public let status: String
    public let id: Int

    public init(status: String = "deleted", id: Int) {
        self.status = status
        self.id = id
    }
}

// MARK: - Voice Transcription Response (POST /api/transcribe)

public struct TranscriptionResponse: Codable, Equatable, Sendable {
    public let text: String
    public let language: String
    public let durationMs: Int
    public let inferenceMs: Int

    public init(
        text: String,
        language: String = "en",
        durationMs: Int = 0,
        inferenceMs: Int = 0
    ) {
        self.text = text
        self.language = language
        self.durationMs = durationMs
        self.inferenceMs = inferenceMs
    }

    enum CodingKeys: String, CodingKey {
        case text
        case language
        case durationMs = "duration_ms"
        case inferenceMs = "inference_ms"
    }
}


extension AnalysisResultResponse {
    public init(from detail: AnalysisDetailResponse) {
        self.init(
            card: detail.summaryCard,
            meta: AnalysisMetadata(ocrStatus: "SUCCESS", modality: detail.modality),
            analysisId: detail.id,
            timings: detail.processingDurationMs != nil ? ["total_duration_ms": .integer(detail.processingDurationMs!)] : nil,
            structuredReport: detail.summaryCard.structuredReport,
            modality: detail.modality
        )
    }
}
