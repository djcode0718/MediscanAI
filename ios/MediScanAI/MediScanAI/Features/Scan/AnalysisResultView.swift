import SwiftUI

// MARK: - Native Share Presenter (Prevents sheet-in-sheet presentation blanking)

@MainActor
public enum SharePresenter {
    public static func present(items: [Any]) {
        guard let windowScene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = topVC.view
            popover.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        topVC.present(activityVC, animated: true)
    }
}

// MARK: - Native Analysis Result View (Phase 7 Monochromatic OLED Design System)

public struct AnalysisResultView: View {
    public let result: AnalysisResultResponse
    public let onDismiss: () -> Void

    @State private var isDiagnosticsExpanded: Bool = false
    @State private var exportFileUrl: URL? = nil

    public var isSymptomOnly: Bool {
        if let intent = result.analysisIntent?.lowercased(), intent == "symptom_only" {
            return true
        }
        if let metaIntent = result.meta?.analysisIntent?.lowercased(), metaIntent == "symptom_only" {
            return true
        }
        if let m = result.modality?.lowercased(), m == "text" || m == "symptom" || m == "symptom_only" {
            return true
        }
        if let metaModality = result.meta?.modality?.lowercased(), metaModality == "text" || metaModality == "symptom" {
            return true
        }
        let hasNoOcr = (result.card.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasUserText = !(result.card.userText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let ocrStatus = result.meta?.ocrStatus
        let isOcrFailure = (ocrStatus == "FAILED" || ocrStatus == "EMPTY" || result.meta?.ocrErrorType != nil)
        return hasNoOcr && hasUserText && !isOcrFailure
    }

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
                        // Status Badges (Neutral, no false verification)
                        statusBadgesSection

                        // 1. Primary Medicine Identification Card
                        medicineIdentificationCard

                        // 2. Personal Clinical Suitability Card
                        clinicalSuitabilityCard

                        // 3. Approved Clinical Indications / Possible Considerations
                        approvedUsesCard

                        // 4. Mechanism of Action (Omitted for symptom-only analysis)
                        if !isSymptomOnly {
                            mechanismOfActionCard
                        }

                        // 5. Important Safety Warnings & Precautions
                        safetyWarningsCard

                        // 6. Developer Diagnostics Drawer (Collapsed by default)
                        developerDiagnosticsDrawer

                        // 8. Execution Timing Metrics
                        if let timings = result.timings, !timings.isEmpty {
                            timingMetricsSection(timings: timings)
                        }

                        // 9. Single Mandatory Medical Disclaimer
                        medicalDisclaimerCard

                        // 10. Bottom Action Button
                        AppButton(
                            isSymptomOnly ? "New Symptom Analysis" : "Scan Another Medicine",
                            icon: isSymptomOnly ? "text.badge.plus" : "camera.viewfinder",
                            variant: .primary,
                            fullWidth: true
                        ) {
                            onDismiss()
                        }
                        .accessibilityIdentifier(isSymptomOnly ? "NewSymptomAnalysisButton" : "ScanAnotherMedicineButton")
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

    // MARK: - Top Navigation Bar

    private var topNavBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(isSymptomOnly ? "Symptom Analysis" : "Analysis Result")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                if let id = result.analysisId {
                    Text(isSymptomOnly ? "ID #\(id) · Symptom Triaging" : "ID #\(id) · Packaging Inspection")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                        .monospacedDigit()
                }
            }

            Spacer()

            HStack(spacing: AppSpacing.compact) {
                // Native Plain Text Export Button
                Button {
                    exportReport()
                } label: {
                    HStack(spacing: AppSpacing.micro) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption)
                        Text("Export")
                            .font(.appSubheadline)
                            .fontWeight(.medium)
                    }
                    .foregroundColor(AppColors.textPrimary)
                    .padding(.horizontal, AppSpacing.compact)
                    .padding(.vertical, AppSpacing.micro)
                    .background(AppColors.surfaceSecondary)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(AppColors.borderSubtle, lineWidth: 1)
                    )
                }
                .accessibilityIdentifier("AnalysisResultExportButton")

                // Done Dismiss Button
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
                            Capsule().stroke(AppColors.borderSubtle, lineWidth: 1)
                        )
                }
                .accessibilityIdentifier("AnalysisResultDoneButton")
            }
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

    // MARK: - Status Badges (Neutral, No "Packaging Verified")

    private var statusBadgesSection: some View {
        HStack(spacing: AppSpacing.compact) {
            if isSymptomOnly {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "text.bubble.fill")
                        .font(.caption)
                    Text("Symptom Input")
                        .font(.appCaption2)
                        .fontWeight(.medium)
                }
                .foregroundColor(AppColors.textPrimary)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.surfaceSecondary)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(AppColors.borderSubtle, lineWidth: 1)
                )
            } else {
                // OCR Status Badge
                ocrStatusBadge

                // Mismatch Badge if detected
                if let mismatch = result.meta?.mismatch, !mismatch.isEmpty {
                    HStack(spacing: AppSpacing.micro) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .font(.caption)
                        Text("Packaging Discrepancy")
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
                }
            }

            // Identification Confidence Badge
            if let conf = report?.identificationConfidence {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption)
                    Text("\(conf) CONFIDENCE")
                        .font(.appCaption2)
                        .fontWeight(.medium)
                }
                .foregroundColor(AppColors.textSecondary)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.surfaceTertiary)
                .clipShape(Capsule())
            }

            Spacer()
        }
    }

    private var ocrStatusBadge: some View {
        let status = result.meta?.ocrStatus ?? "SUCCESS"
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
                "Label Text Extracted",
                AppColors.textPrimary,
                AppColors.surfaceSecondary,
                AppColors.borderSubtle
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
        default:
            return (
                "doc.text",
                "Scanned",
                AppColors.textSecondary,
                AppColors.surfaceSecondary,
                AppColors.borderSubtle
            )
        }
    }

    // MARK: - 1. Medicine Identification Card

    private var report: StructuredAnalysisReport? {
        result.structuredReport ?? result.card.structuredReport
    }

    private var medicineIdentificationCard: some View {
        Group {
            if isSymptomOnly {
                symptomInputCard
            } else {
                packagingMedicineCard
            }
        }
    }

    private var symptomInputCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("REPORTED SYMPTOMS")
                        .font(.appCaption2)
                        .fontWeight(.bold)
                        .foregroundColor(AppColors.textTertiary)
                        .tracking(1.0)

                    Text("Clinical Symptom Assessment")
                        .font(.appTitle3)
                        .fontWeight(.bold)
                        .foregroundColor(AppColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: "stethoscope")
                    .font(.title3)
                    .foregroundColor(AppColors.textSecondary)
            }

            AppDivider()

            if let userText = result.card.userText, !userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(userText)
                    .font(.appBody)
                    .foregroundColor(AppColors.textPrimary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ReportedSymptomsText")
            } else {
                Text("Clinical symptom input evaluated against pharmacopoeia monographs.")
                    .font(.appBody)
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

    private var packagingMedicineCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IDENTIFIED MEDICATION")
                        .font(.appCaption2)
                        .fontWeight(.bold)
                        .foregroundColor(AppColors.textTertiary)
                        .tracking(1.0)

                    Text(report?.medicineName ?? fallbackTitle)
                        .font(.appTitle3)
                        .fontWeight(.bold)
                        .foregroundColor(AppColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: "pills.fill")
                    .font(.title3)
                    .foregroundColor(AppColors.textSecondary)
            }

            AppDivider()

            // Key attributes grid
            VStack(spacing: AppSpacing.compact) {
                if let active = report?.activeIngredient, !active.isEmpty {
                    attributeRow(label: "Active Ingredient", value: active)
                }
                if let strength = report?.strength, !strength.isEmpty {
                    attributeRow(label: "Strength", value: strength)
                }
                if let form = report?.dosageForm, !form.isEmpty {
                    attributeRow(label: "Dosage Form", value: form)
                }
                if let brand = report?.brandName, !brand.isEmpty {
                    attributeRow(label: "Brand Label", value: brand)
                }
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

    private func attributeRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.appSubheadline)
                .foregroundColor(AppColors.textSecondary)
            Spacer()
            Text(value)
                .font(.appSubheadline)
                .fontWeight(.semibold)
                .foregroundColor(AppColors.textPrimary)
        }
    }

    // MARK: - 2. Personal Clinical Suitability Card

    private var clinicalSuitabilityCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Image(systemName: isSymptomOnly ? "stethoscope" : "person.crop.circle.badge.questionmark")
                    .foregroundColor(AppColors.textSecondary)

                Text(isSymptomOnly ? "Clinical Evaluation" : "Personal Clinical Suitability")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()

                Text(suitabilityBadgeLabel)
                    .font(.appCaption2)
                    .fontWeight(.bold)
                    .foregroundColor(AppColors.textPrimary)
                    .padding(.horizontal, AppSpacing.compact)
                    .padding(.vertical, AppSpacing.micro)
                    .background(AppColors.surfaceTertiary)
                    .clipShape(Capsule())
            }

            AppDivider()

            Text(suitabilityExplanationText)
                .font(.appBody)
                .foregroundColor(AppColors.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("SuitabilityExplanationText")
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private var suitabilityExplanationText: String {
        if isSymptomOnly {
            return report?.suitabilityExplanation ?? "Reported symptoms evaluated against verified clinical reference data. No medication packaging was provided."
        }
        return report?.suitabilityExplanation ?? "Only medicine packaging was provided. Personal suitability cannot be assessed without relevant clinical information and a qualified healthcare professional's evaluation."
    }

    private var suitabilityBadgeLabel: String {
        if isSymptomOnly {
            return "Symptom Assessment"
        }
        guard let state = report?.suitabilityState else { return "Not assessed" }
        switch state {
        case "NOT_ASSESSED":
            return "Not assessed"
        case "ASSESSED_WITH_LIMITATIONS":
            return "Assessed with limitations"
        case "SUITABLE":
            return "Suitable"
        case "CONTRAINDICATED":
            return "Contraindicated"
        default:
            return state.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    // MARK: - 3. Approved Clinical Indications

    private var approvedUsesCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Image(systemName: isSymptomOnly ? "cross.case.fill" : "cross.case.fill")
                    .foregroundColor(AppColors.textPrimary)

                Text(isSymptomOnly ? "Possible Clinical Considerations" : "What This Medicine Is Used For")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()
            }

            AppDivider()

            if isSymptomOnly {
                let conditions = report?.possibleConditions ?? report?.generalUses ?? []
                if !conditions.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.compact) {
                        ForEach(conditions, id: \.self) { item in
                            HStack(alignment: .top, spacing: AppSpacing.compact) {
                                Text("•")
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textSecondary)
                                Text(item)
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    Text("Symptoms may stem from multiple etiologies. Clinical history and physical examination by a healthcare provider are recommended.")
                        .font(.appBody)
                        .foregroundColor(AppColors.textSecondary)
                }
            } else if let indications = report?.verifiedIndications, !indications.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.standard) {
                    ForEach(indications, id: \.indication) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: AppSpacing.compact) {
                                Text("•")
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textSecondary)
                                Text(item.indication)
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            HStack(spacing: AppSpacing.micro) {
                                Text("Source: \(item.sourceName) (\(item.jurisdiction))")
                                    .font(.appCaption2)
                                    .foregroundColor(AppColors.textTertiary)
                            }
                            .padding(.leading, AppSpacing.standard)
                        }
                    }
                }
            } else {
                let uses = report?.generalUses ?? []
                if !uses.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.compact) {
                        ForEach(uses, id: \.self) { item in
                            HStack(alignment: .top, spacing: AppSpacing.compact) {
                                Text("•")
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textSecondary)
                                Text(item)
                                    .font(.appBody)
                                    .foregroundColor(AppColors.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    Text("Standard therapeutic indications governed by official pharmacopoeia prescribing monographs.")
                        .font(.appBody)
                        .foregroundColor(AppColors.textSecondary)
                }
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

    // MARK: - 4. Mechanism of Action

    private var mechanismOfActionCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Image(systemName: "waveform.path.ecg")
                    .foregroundColor(AppColors.textPrimary)

                Text("How It Works")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()
            }

            AppDivider()

            Text(report?.mechanismOfAction ?? "Acts pharmacologically to regulate biological pathways matching the verified active formulation.")
                .font(.appBody)
                .foregroundColor(AppColors.textPrimary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - 5. Important Safety Warnings

    private var safetyWarningsCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(AppColors.statusWarning)

                Text("Important Safety Information")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()
            }

            AppDivider()

            let warnings = report?.safetyWarnings ?? []
            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.compact) {
                    ForEach(warnings, id: \.self) { item in
                        HStack(alignment: .top, spacing: AppSpacing.compact) {
                            Image(systemName: "exclamationmark.circle")
                                .font(.caption)
                                .foregroundColor(AppColors.statusWarning)
                                .padding(.top, 2)

                            Text(item)
                                .font(.appFootnote)
                                .foregroundColor(AppColors.textPrimary)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else {
                Text("Prescription-only medication. Requires physician evaluation and routine clinical monitoring.")
                    .font(.appFootnote)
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

    // MARK: - 6. Developer Diagnostics Drawer (Collapsed by default)

    private var developerDiagnosticsDrawer: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isDiagnosticsExpanded.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "wrench.and.screwdriver")
                        .foregroundColor(AppColors.textSecondary)

                    Text("Developer Diagnostics")
                        .font(.appSubheadline)
                        .fontWeight(.medium)
                        .foregroundColor(AppColors.textPrimary)

                    Spacer()

                    Image(systemName: isDiagnosticsExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
            .accessibilityIdentifier("DeveloperDiagnosticsToggleButton")

            if isDiagnosticsExpanded {
                VStack(alignment: .leading, spacing: AppSpacing.standard) {
                    // A. OCR Pipeline Diagnostics
                    ocrDiagnosticsSection

                    // B. Extracted Packaging Text
                    if let ocrText = result.card.ocrText, !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        rawOCRTextSection(ocrText: ocrText)
                    }

                    // C. Knowledge Base Retrieval Channels & Logits
                    retrievalChannelsDiagnosticsSection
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

    private var ocrDiagnosticsSection: some View {
        if isSymptomOnly {
            return AnyView(
                VStack(alignment: .leading, spacing: 4) {
                    Text("OCR Inference Pipeline")
                        .font(.appCaption1)
                        .fontWeight(.semibold)
                        .foregroundColor(AppColors.textSecondary)

                    Text("Bypassed — Direct clinical symptom text input (No packaging OCR required).")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                }
                .padding(AppSpacing.compact)
                .background(AppColors.surfaceSecondary)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
            )
        }

        let diag = result.card.ocrDiagnostics ?? report?.ocrDiagnostics
        let engine = diag?.engine ?? "apple_vision"
        let location = diag?.location ?? "on_device"
        let duration = diag?.durationMs ?? result.timings?["ocr_total_ms"]?.intValue ?? 0

        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                Text("OCR Inference Pipeline")
                    .font(.appCaption1)
                    .fontWeight(.semibold)
                    .foregroundColor(AppColors.textSecondary)

                HStack {
                    Text("Engine: \(engine == "apple_vision" ? "Apple Vision" : "PaddleOCR")")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textPrimary)
                    Spacer()
                    Text("Location: \(location == "on_device" ? "On-Device" : "Backend Server")")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                    Spacer()
                    Text("\(duration) ms")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(AppColors.textTertiary)
                }
            }
            .padding(AppSpacing.compact)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
        )
    }

    private func rawOCRTextSection(ocrText: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Extracted Raw Packaging Text")
                .font(.appCaption1)
                .fontWeight(.semibold)
                .foregroundColor(AppColors.textSecondary)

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
    }

    private var retrievalChannelsDiagnosticsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            Text("Knowledge Base Retrieval Channels")
                .font(.appCaption1)
                .fontWeight(.semibold)
                .foregroundColor(AppColors.textSecondary)

            if let dictDrugs = result.card.retrieved?.drugDict, !dictDrugs.isEmpty {
                retrievalChannelSection(title: "Drug Dictionary Index (OCR Match)", items: dictDrugs)
            }

            if let ocrDrugs = result.card.retrieved?.drugsFromOcr, !ocrDrugs.isEmpty {
                retrievalChannelSection(title: "Drug Formulary Index (OCR Match)", items: ocrDrugs)
            }

            if (result.card.retrieved?.diseases?.isEmpty ?? true) && (result.card.retrieved?.drugs?.isEmpty ?? true) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clinical Disease & Symptom Drug Channels:")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                    Text("Skipped — Image-only scan with no clinical symptoms provided.")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textSecondary)
                }
                .padding(.vertical, 2)
            } else {
                if let diseases = result.card.retrieved?.diseases, !diseases.isEmpty {
                    retrievalChannelSection(title: "Clinical Disease Index (Symptom Match)", items: diseases)
                }
                if let drugs = result.card.retrieved?.drugs, !drugs.isEmpty {
                    retrievalChannelSection(title: "Drug Formulary Index (Symptom Match)", items: drugs)
                }
            }
        }
    }

    private func retrievalChannelSection(title: String, items: [RetrievedItem]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.micro) {
            Text(title)
                .font(.appCaption1)
                .fontWeight(.semibold)
                .foregroundColor(AppColors.textSecondary)

            ForEach(items, id: \.key) { item in
                HStack {
                    let displayName = item.preview?["drug_name"]?.stringValue ??
                        item.preview?["generic_name"]?.stringValue ??
                        item.preview?["brand_name"]?.stringValue ??
                        item.preview?["disease"]?.stringValue ?? item.key

                    Text(displayName)
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textPrimary)

                    Spacer()

                    Text(String(format: "Logit: %.2f", item.score))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(AppColors.textTertiary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - 8. Execution Timing Metrics

    private func timingMetricsSection(timings: [String: TimingValue]) -> some View {
        HStack(spacing: AppSpacing.standard) {
            if let total = timings["total_duration_ms"]?.intValue {
                metricItem(title: "Total Time", value: "\(total) ms")
            }
            if let ocr = timings["ocr_total_ms"]?.intValue {
                metricItem(title: "OCR", value: "\(ocr) ms")
            }
            if let rag = timings["rag_pipeline_ms"]?.intValue {
                metricItem(title: "RAG Core", value: "\(rag) ms")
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

    // MARK: - 9. Medical Disclaimer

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

                Text(report?.disclaimer ?? "MediScanAI provides automated packaging extraction and clinical reference summaries for educational purposes only. It does not provide medical diagnosis, clinical advice, or pharmacological verification. Always consult a qualified physician or pharmacist.")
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

    // MARK: - Actions

    private func exportReport() {
        let text = AnalysisReportExporter.generateTextReport(
            analysisId: result.analysisId,
            createdAt: nil,
            modality: isSymptomOnly ? "TEXT" : (result.modality ?? "IMAGE"),
            card: result.card,
            meta: result.meta,
            timings: result.timings
        )
        if let fileUrl = AnalysisReportExporter.exportReportToFile(reportText: text, analysisId: result.analysisId) {
            self.exportFileUrl = fileUrl
            SharePresenter.present(items: [fileUrl])
        }
    }

    private var fallbackTitle: String {
        if let llmOutput = result.card.llmOutput, !llmOutput.isEmpty {
            let firstLine = llmOutput.split(separator: "\n").first.map(String.init) ?? "Medicine Packaging"
            return firstLine.replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
        }
        return "Medicine Packaging"
    }
}
