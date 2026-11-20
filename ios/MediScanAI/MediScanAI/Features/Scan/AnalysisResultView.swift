import SwiftUI

// MARK: - Live Analysis Result View (Phase 7 OLED Design System)

public struct AnalysisResultView: View {
    public let result: AnalysisResultResponse
    public let onDismiss: () -> Void

    @State private var isOCRTextExpanded: Bool = false
    @State private var isRetrievedExpanded: Bool = false

    public init(
        result: AnalysisResultResponse,
        onDismiss: @escaping () -> Void
    ) {
        self.result = result
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            AppColors.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Navigation Bar
                topNavBar

                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.large) {
                        // Status & Metadata Badges Bar
                        statusBadgesSection

                        // Primary Clinical Assessment Card (Markdown Rendered)
                        assessmentCard

                        // Raw OCR Text Drawer
                        if let ocrText = result.card.ocrText, !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            collapsibleOCRDrawer(ocrText: ocrText)
                        }

                        // Reference Matches Drawer (Diseases & Drugs)
                        if hasRetrievedEntities {
                            collapsibleRetrievedDrawer
                        }

                        // Execution & Timing Metrics
                        if let timings = result.timings, !timings.isEmpty {
                            timingMetricsSection(timings: timings)
                        }

                        // Mandatory Medical Disclaimer
                        medicalDisclaimerCard

                        // Bottom Action Button
                        AppButton(
                            "Scan Another Medicine",
                            icon: "camera.viewfinder",
                            variant: .primary,
                            fullWidth: true
                        ) {
                            onDismiss()
                        }
                        .accessibilityIdentifier("ScanAnotherMedicineButton")
                        .padding(.top, AppSpacing.compact)
                    }
                    .padding(.horizontal, AppSpacing.standard)
                    .padding(.top, AppSpacing.standard)
                    .padding(.bottom, AppSpacing.extraLarge)
                }
            }
        }
        .accessibilityIdentifier("AnalysisResultView")
    }

    // MARK: - Subviews

    private var topNavBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Analysis Result")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                if let id = result.analysisId {
                    Text("ID #\(id) · AI Packaging Inspection")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                        .monospacedDigit()
                }
            }

            Spacer()

            Button {
                onDismiss()
            } label: {
                Text("Done")
                    .font(.appSubheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(AppColors.textPrimary)
                    .padding(.horizontal, AppSpacing.standard)
                    .padding(.vertical, AppSpacing.micro)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(AppColors.borderSubtle, lineWidth: 1)
                    )
            }
            .accessibilityIdentifier("AnalysisResultDoneButton")
        }
        .padding(.horizontal, AppSpacing.standard)
        .padding(.vertical, AppSpacing.compact)
        .background(AppColors.surfacePrimary)
        .overlay(
            Rectangle()
                .fill(AppColors.borderSubtle)
                .frame(height: 1),
            alignment: .bottom
        )
    }

    private var statusBadgesSection: some View {
        HStack(spacing: AppSpacing.compact) {
            // OCR Status Badge
            ocrStatusBadge

            // Mismatch Badge
            if let mismatch = result.meta?.mismatch, !mismatch.isEmpty {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .font(.caption)
                    Text("Packaging Mismatch")
                        .font(.appCaption2)
                        .fontWeight(.semibold)
                }
                .foregroundColor(AppColors.statusDanger)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.statusDangerFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(AppColors.statusDangerBorder, lineWidth: 1)
                )
            } else if result.meta?.ocrStatus == "SUCCESS" {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                    Text("Packaging Verified")
                        .font(.appCaption2)
                        .fontWeight(.semibold)
                }
                .foregroundColor(AppColors.statusSuccess)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.statusSuccessFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(AppColors.statusSuccessBorder, lineWidth: 1)
                )
            }

            // Fast path badge
            if result.meta?.fastPath == true {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "bolt.fill")
                        .font(.caption)
                    Text("Fast-Path")
                        .font(.appCaption2)
                }
                .foregroundColor(AppColors.textPrimary)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.surfaceTertiary)
                .clipShape(Capsule())
            }

            Spacer()
        }
    }

    private var ocrStatusBadge: some View {
        let status = result.meta?.ocrStatus ?? "UNKNOWN"
        let (icon, label, textColor, fillColor, borderColor) = ocrBadgeAttributes(status: status)

        return HStack(spacing: AppSpacing.micro) {
            Image(systemName: icon)
                .font(.caption)
            Text(label)
                .font(.appCaption2)
                .fontWeight(.medium)
        }
        .foregroundColor(textColor)
        .padding(.horizontal, AppSpacing.compact)
        .padding(.vertical, AppSpacing.micro)
        .background(fillColor)
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(borderColor, lineWidth: 1)
        )
    }

    private func ocrBadgeAttributes(status: String) -> (String, String, Color, Color, Color) {
        switch status {
        case "SUCCESS":
            return (
                "text.viewfinder",
                "Label Extracted",
                AppColors.statusSuccess,
                AppColors.statusSuccessFill,
                AppColors.statusSuccessBorder
            )
        case "EMPTY":
            return (
                "exclamationmark.triangle.fill",
                "Text Low/Empty",
                AppColors.statusWarning,
                AppColors.statusWarningFill,
                AppColors.statusWarningBorder
            )
        case "FAILED":
            return (
                "xmark.circle.fill",
                "OCR Failed",
                AppColors.statusDanger,
                AppColors.statusDangerFill,
                AppColors.statusDangerBorder
            )
        case "SKIPPED":
            return (
                "bolt.fill",
                "OCR Skipped",
                AppColors.textSecondary,
                AppColors.surfaceSecondary,
                AppColors.borderSubtle
            )
        default:
            return (
                "doc.text",
                status,
                AppColors.textSecondary,
                AppColors.surfaceSecondary,
                AppColors.borderSubtle
            )
        }
    }

    private var assessmentCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Image(systemName: "stethoscope")
                    .foregroundColor(AppColors.textPrimary)

                Text("AI Health Information")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()
            }

            AppDivider()

            if let llmOutput = result.card.llmOutput, !llmOutput.isEmpty {
                Text(LocalizedStringKey(llmOutput))
                    .font(.appBody)
                    .foregroundColor(AppColors.textPrimary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ClinicalAssessmentText")
            } else {
                Text("No assessment text returned for this medicine packaging.")
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)
            }
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private func collapsibleOCRDrawer(ocrText: String) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isOCRTextExpanded.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundColor(AppColors.textSecondary)

                    Text("Extracted Packaging Text")
                        .font(.appSubheadline)
                        .fontWeight(.medium)
                        .foregroundColor(AppColors.textPrimary)

                    Spacer()

                    Image(systemName: isOCRTextExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
            .accessibilityIdentifier("OCRDrawerToggleButton")

            if isOCRTextExpanded {
                VStack(alignment: .leading, spacing: AppSpacing.micro) {
                    Text(ocrText)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(AppColors.textSecondary)
                        .padding(AppSpacing.compact)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.small)
                                .stroke(AppColors.borderSubtle, lineWidth: 1)
                        )
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private var hasRetrievedEntities: Bool {
        guard let retrieved = result.card.retrieved else { return false }
        let dCount = retrieved.diseases?.count ?? 0
        let drugCount = retrieved.drugs?.count ?? 0
        let ocrDrugCount = retrieved.drugsFromOcr?.count ?? 0
        let dictCount = retrieved.drugDict?.count ?? 0
        return (dCount + drugCount + ocrDrugCount + dictCount) > 0
    }

    private var collapsibleRetrievedDrawer: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isRetrievedExpanded.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "books.vertical.fill")
                        .foregroundColor(AppColors.textSecondary)

                    Text("Knowledge Base References")
                        .font(.appSubheadline)
                        .fontWeight(.medium)
                        .foregroundColor(AppColors.textPrimary)

                    Spacer()

                    Image(systemName: isRetrievedExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
            .accessibilityIdentifier("RetrievedDrawerToggleButton")

            if isRetrievedExpanded {
                VStack(alignment: .leading, spacing: AppSpacing.standard) {
                    if let diseases = result.card.retrieved?.diseases, !diseases.isEmpty {
                        VStack(alignment: .leading, spacing: AppSpacing.micro) {
                            Text("Matched Conditions:")
                                .font(.appCaption1)
                                .foregroundColor(AppColors.textSecondary)

                            ForEach(diseases, id: \.key) { item in
                                retrievedRow(key: item.key, score: item.score, preview: item.preview)
                            }
                        }
                    }

                    if let drugs = result.card.retrieved?.drugs, !drugs.isEmpty {
                        VStack(alignment: .leading, spacing: AppSpacing.micro) {
                            Text("Matched Medications:")
                                .font(.appCaption1)
                                .foregroundColor(AppColors.textSecondary)

                            ForEach(drugs, id: \.key) { item in
                                retrievedRow(key: item.key, score: item.score, preview: item.preview)
                            }
                        }
                    }

                    if let ocrDrugs = result.card.retrieved?.drugsFromOcr, !ocrDrugs.isEmpty {
                        VStack(alignment: .leading, spacing: AppSpacing.micro) {
                            Text("OCR Medication Matches:")
                                .font(.appCaption1)
                                .foregroundColor(AppColors.textSecondary)

                            ForEach(ocrDrugs, id: \.key) { item in
                                retrievedRow(key: item.key, score: item.score, preview: item.preview)
                            }
                        }
                    }
                }
                .padding(.top, AppSpacing.micro)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private func retrievedRow(key: String, score: Double, preview: [String: PreviewValue]?) -> some View {
        HStack {
            Text(key)
                .font(.appCaption1)
                .fontWeight(.semibold)
                .foregroundColor(AppColors.textPrimary)

            if let preview = preview {
                if let name = preview["disease"]?.stringValue ?? preview["generic_name"]?.stringValue ?? preview["brand_name"]?.stringValue {
                    Text("· \(name)")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textSecondary)
                }
            }

            Spacer()

            Text(String(format: "%.1f%% match", score * 100))
                .font(.appCaption2)
                .monospacedDigit()
                .foregroundColor(AppColors.textTertiary)
        }
        .padding(.vertical, 2)
    }

    private func timingMetricsSection(timings: [String: TimingValue]) -> some View {
        HStack(spacing: AppSpacing.standard) {
            if let total = timings["total_duration_ms"]?.intValue {
                metricItem(title: "Total Time", value: "\(total) ms")
            }
            if let ocr = timings["ocr_total_ms"]?.intValue {
                metricItem(title: "OCR", value: "\(ocr) ms")
            }
            if let whisper = timings["whisper_ms"]?.intValue {
                metricItem(title: "Whisper", value: "\(whisper) ms")
            }
            Spacer()
        }
        .padding(.horizontal, AppSpacing.standard)
    }

    private func metricItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appCaption2)
                .foregroundColor(AppColors.textTertiary)
            Text(value)
                .font(.appCaption1)
                .foregroundColor(AppColors.textSecondary)
                .monospacedDigit()
        }
    }

    private var medicalDisclaimerCard: some View {
        HStack(alignment: .top, spacing: AppSpacing.compact) {
            Image(systemName: "hand.raised.fill")
                .foregroundColor(AppColors.statusWarning)
                .font(.subheadline)

            VStack(alignment: .leading, spacing: AppSpacing.micro) {
                Text("Important Medical Disclaimer")
                    .font(.appCaption1)
                    .fontWeight(.bold)
                    .foregroundColor(AppColors.textPrimary)

                Text("MediScanAI provides automated AI-generated health information for medicine-packaging inspection and general educational reference only. It is not clinical advice, medical diagnosis, or pharmacological verification. Always consult a qualified physician or pharmacist before taking, changing, or discontinuing medication.")
                    .font(.appCaption2)
                    .foregroundColor(AppColors.textSecondary)
                    .lineSpacing(2)
            }
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .stroke(AppColors.statusWarningBorder, lineWidth: 1)
        )
    }
}
