import SwiftUI
import PhotosUI

// MARK: - Camera Picker Representable

struct CameraPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onImageCaptured: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
        } else {
            picker.sourceType = .photoLibrary
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented, onImageCaptured: onImageCaptured)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        @Binding var isPresented: Bool
        let onImageCaptured: (UIImage) -> Void

        init(isPresented: Binding<Bool>, onImageCaptured: @escaping (UIImage) -> Void) {
            self._isPresented = isPresented
            self.onImageCaptured = onImageCaptured
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let image = info[.originalImage] as? UIImage {
                onImageCaptured(image)
            }
            isPresented = false
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            isPresented = false
        }
    }
}

// MARK: - Native Symptom Composer View (Phase 8.1 Monochromatic OLED Design System)

public struct SymptomComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: SymptomComposerViewModel
    @State private var isContextExpanded: Bool = true
    @State private var isShowingCameraSheet: Bool = false
    private let startWithVoiceRecording: Bool

    public init(viewModel: SymptomComposerViewModel, startWithVoiceRecording: Bool = false) {
        self._viewModel = State(wrappedValue: viewModel)
        self.startWithVoiceRecording = startWithVoiceRecording
    }

    public init(networkClient: NetworkClientProtocol, authManager: AuthManager? = nil, startWithVoiceRecording: Bool = false) {
        let vm = SymptomComposerViewModel(networkClient: networkClient, authManager: authManager)
        self._viewModel = State(wrappedValue: vm)
        self.startWithVoiceRecording = startWithVoiceRecording
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background
                    .ignoresSafeArea()

                switch viewModel.currentStep {
                case .compose:
                    composeScreen
                case .review:
                    reviewScreen
                case .analyzing:
                    analyzingScreen
                case .result(let response):
                    AnalysisResultView(result: response) {
                        viewModel.reset()
                        dismiss()
                    }
                case .error(let message):
                    errorScreen(message: message)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                toolbarContent
            }
        }
        .task {
            if startWithVoiceRecording && !viewModel.isRecordingVoice {
                await viewModel.startVoiceRecording()
            }
        }
        .sheet(isPresented: $isShowingCameraSheet) {
            CameraPicker(isPresented: $isShowingCameraSheet) { image in
                Task { @MainActor in
                    await viewModel.attachImage(image)
                }
            }
        }
        .accessibilityIdentifier("SymptomComposerView")
    }

    // MARK: - Toolbar Content

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text(navigationTitle)
                .font(.appHeadline)
                .foregroundColor(AppColors.textPrimary)
        }

        ToolbarItem(placement: .topBarLeading) {
            if viewModel.currentStep == .review {
                Button {
                    HapticFeedback.shared.impact(.light)
                    viewModel.backToCompose()
                } label: {
                    HStack(spacing: AppSpacing.micro) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Edit")
                            .font(.appSubheadline)
                    }
                    .foregroundColor(AppColors.textPrimary)
                }
                .accessibilityIdentifier("SymptomComposerBackToEditButton")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.currentStep == .compose || viewModel.currentStep == .error("") {
                Button {
                    HapticFeedback.shared.impact(.light)
                    dismiss()
                } label: {
                    Text("Cancel")
                        .font(.appSubheadline)
                        .foregroundColor(AppColors.textSecondary)
                }
                .accessibilityIdentifier("SymptomComposerCancelButton")
            }
        }
    }

    private var navigationTitle: String {
        switch viewModel.currentStep {
        case .compose: return "Describe Symptoms"
        case .review: return "Review Symptoms"
        case .analyzing: return "Analyzing"
        case .result: return "Symptom Analysis"
        case .error: return "Analysis Error"
        }
    }

    // MARK: - 1. Compose Screen

    private var composeScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                // Emergency Notice Banner (Conservative client-side detection)
                if viewModel.hasEmergencyKeywords {
                    NoticeBanner(
                        variant: .emergency,
                        title: "Immediate Emergency Notice",
                        message: "One or more entered symptoms match clinical emergency indicators. MediScanAI is an educational reference tool and does not provide emergency medical triage. If you are experiencing a life-threatening emergency, call 112 immediately or visit an emergency room.",
                        actionTitle: "Emergency Call (112)",
                        action: {
                            if let url = URL(string: "tel://112"), UIApplication.shared.canOpenURL(url) {
                                UIApplication.shared.open(url)
                            }
                        }
                    )
                    .accessibilityIdentifier("SymptomEmergencyNoticeBanner")
                }

                // Section 1: Multiline Symptom Description & Voice Input
                VStack(alignment: .leading, spacing: AppSpacing.compact) {
                    HStack {
                        Text("WHAT ARE YOU EXPERIENCING?")
                            .font(.appCaption1)
                            .fontWeight(.bold)
                            .tracking(1.0)
                            .foregroundColor(AppColors.textTertiary)

                        Spacer()

                        if !viewModel.isRecordingVoice && !viewModel.isTranscribingVoice {
                            Button {
                                HapticFeedback.shared.impact(.light)
                                Task { @MainActor in
                                    await viewModel.startVoiceRecording()
                                }
                            } label: {
                                HStack(spacing: AppSpacing.micro) {
                                    Image(systemName: "mic.fill")
                                        .font(.caption2)
                                    Text("Voice")
                                        .font(.appCaption1)
                                        .fontWeight(.semibold)
                                }
                                .foregroundColor(AppColors.textPrimary)
                                .padding(.horizontal, AppSpacing.compact)
                                .padding(.vertical, 4)
                                .background(AppColors.surfaceSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.small)
                                        .stroke(AppColors.borderSubtle, lineWidth: 1)
                                )
                            }
                            .accessibilityIdentifier("SymptomStartVoiceButton")
                        }

                        // Character limit counter
                        Text("\(viewModel.assembledCharacterCount)/\(SymptomComposerViewModel.maxCharacterLimit)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(viewModel.isPayloadExceedingLimit ? AppColors.statusDanger : AppColors.textTertiary)
                            .accessibilityIdentifier("SymptomCharacterCount")
                    }

                    voiceRecordingSection

                    AppTextEditor(
                        placeholder: "Describe your symptoms in your own words (e.g., throbbing frontal headache for two days with sensitivity to bright light and mild nausea)...",
                        text: $viewModel.symptomText,
                        minHeight: 140,
                        errorMessage: viewModel.validationErrorMessage
                    )
                    .accessibilityIdentifier("SymptomTextEditor")
                }

                // Section 2: Quick-Select Symptom Chips
                VStack(alignment: .leading, spacing: AppSpacing.compact) {
                    Text("COMMON SYMPTOMS")
                        .font(.appCaption1)
                        .fontWeight(.bold)
                        .tracking(1.0)
                        .foregroundColor(AppColors.textTertiary)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 105), spacing: AppSpacing.compact)],
                        spacing: AppSpacing.compact
                    ) {
                        ForEach(SymptomComposerViewModel.standardChips, id: \.self) { chip in
                            symptomChipView(chip: chip)
                        }
                    }
                }

                // Section 3: Clinical Context (Duration, Severity, Age, History)
                VStack(alignment: .leading, spacing: AppSpacing.standard) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isContextExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text("ADDITIONAL CLINICAL CONTEXT")
                                .font(.appCaption1)
                                .fontWeight(.bold)
                                .tracking(1.0)
                                .foregroundColor(AppColors.textTertiary)

                            Spacer()

                            Image(systemName: isContextExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption)
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("SymptomContextToggleButton")

                    if isContextExpanded {
                        clinicalContextContent
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                // Section 4: Optional Medicine Packaging Photo
                medicinePhotoSection

                // Section 5: Action Button
                AppButton(
                    "Review & Submit",
                    icon: "arrow.right",
                    variant: .primary,
                    isEnabled: viewModel.canProceedToReview,
                    fullWidth: true
                ) {
                    HapticFeedback.shared.impact(.medium)
                    viewModel.goToReview()
                }
                .accessibilityIdentifier("SymptomReviewSubmitButton")
                .padding(.top, AppSpacing.compact)
            }
            .padding(.horizontal, AppSpacing.standard)
            .padding(.top, AppSpacing.standard)
            .padding(.bottom, AppSpacing.extraLarge)
        }
    }

    // MARK: - Voice Input & Transcription Section (Phase 8.2)

    @ViewBuilder
    private var voiceRecordingSection: some View {
        if viewModel.isRecordingVoice {
            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                HStack(spacing: AppSpacing.compact) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)

                    Text("RECORDING VOICE SYMPTOMS...")
                        .font(.appCaption1)
                        .fontWeight(.bold)
                        .tracking(1.0)
                        .foregroundColor(AppColors.textPrimary)

                    Spacer()

                    let seconds = Int(viewModel.voiceRecordingDuration)
                    let maxSec = Int(viewModel.audioRecordingService.maxRecordingDuration)
                    Text(String(format: "%02d:%02d / %02d:%02d", seconds / 60, seconds % 60, maxSec / 60, maxSec % 60))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(AppColors.textSecondary)
                }

                Text("Speak clearly about the symptoms you are experiencing, their duration, and any details.")
                    .font(.appCaption2)
                    .foregroundColor(AppColors.textTertiary)

                HStack(spacing: AppSpacing.compact) {
                    Button {
                        HapticFeedback.shared.impact(.medium)
                        Task { @MainActor in
                            await viewModel.stopVoiceRecordingAndTranscribe()
                        }
                    } label: {
                        HStack(spacing: AppSpacing.micro) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Done & Transcribe")
                        }
                        .font(.appSubheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(AppColors.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppSpacing.small)
                        .background(AppColors.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                    }
                    .accessibilityIdentifier("SymptomVoiceDoneButton")

                    Button {
                        HapticFeedback.shared.impact(.light)
                        viewModel.cancelVoiceRecording()
                    } label: {
                        Text("Cancel")
                            .font(.appSubheadline)
                            .foregroundColor(AppColors.textSecondary)
                            .padding(.horizontal, AppSpacing.standard)
                            .padding(.vertical, AppSpacing.small)
                            .background(AppColors.surfaceSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .stroke(AppColors.borderSubtle, lineWidth: 1)
                            )
                    }
                    .accessibilityIdentifier("SymptomVoiceCancelButton")
                }
            }
            .padding(AppSpacing.standard)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(AppColors.borderSubtle, lineWidth: 1)
            )
        } else if viewModel.isTranscribingVoice {
            HStack(spacing: AppSpacing.standard) {
                ProgressView()
                    .tint(AppColors.textPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Transcribing voice recording...")
                        .font(.appSubheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(AppColors.textPrimary)
                    Text("Faster-Whisper speech-to-text inference")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                }
                Spacer()
            }
            .padding(AppSpacing.standard)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(AppColors.borderSubtle, lineWidth: 1)
            )
        } else if let transcript = viewModel.activeTranscript {
            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                HStack {
                    Image(systemName: "waveform")
                        .foregroundColor(AppColors.textPrimary)
                    Text("SPOKEN TRANSCRIPT READY")
                        .font(.appCaption1)
                        .fontWeight(.bold)
                        .tracking(1.0)
                        .foregroundColor(AppColors.textTertiary)
                    Spacer()
                }

                AppTextEditor(
                    placeholder: "Spoken transcript...",
                    text: Binding(
                        get: { viewModel.activeTranscript ?? "" },
                        set: { viewModel.activeTranscript = $0 }
                    ),
                    minHeight: 70
                )

                HStack(spacing: AppSpacing.compact) {
                    Button {
                        HapticFeedback.shared.impact(.light)
                        viewModel.insertTranscript(replace: false)
                    } label: {
                        HStack(spacing: AppSpacing.micro) {
                            Image(systemName: "text.append")
                            Text("Append to Text")
                        }
                        .font(.appCaption1)
                        .fontWeight(.semibold)
                        .foregroundColor(AppColors.background)
                        .padding(.horizontal, AppSpacing.compact)
                        .padding(.vertical, AppSpacing.small)
                        .background(AppColors.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
                    }
                    .accessibilityIdentifier("SymptomTranscriptAppendButton")

                    Button {
                        HapticFeedback.shared.impact(.light)
                        viewModel.insertTranscript(replace: true)
                    } label: {
                        HStack(spacing: AppSpacing.micro) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Replace Text")
                        }
                        .font(.appCaption1)
                        .fontWeight(.semibold)
                        .foregroundColor(AppColors.textPrimary)
                        .padding(.horizontal, AppSpacing.compact)
                        .padding(.vertical, AppSpacing.small)
                        .background(AppColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.small)
                                .stroke(AppColors.borderSubtle, lineWidth: 1)
                        )
                    }
                    .accessibilityIdentifier("SymptomTranscriptReplaceButton")

                    Spacer()

                    Button {
                        HapticFeedback.shared.impact(.light)
                        viewModel.discardTranscript()
                    } label: {
                        Text("Discard")
                            .font(.appCaption1)
                            .foregroundColor(AppColors.textTertiary)
                    }
                    .accessibilityIdentifier("SymptomTranscriptDiscardButton")
                }
            }
            .padding(AppSpacing.standard)
            .background(AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(AppColors.borderSubtle, lineWidth: 1)
            )
        }

        if let voiceError = viewModel.voiceErrorMessage {
            NoticeBanner(
                variant: .warning,
                title: "Voice Recording Notice",
                message: voiceError,
                actionTitle: "Dismiss",
                action: {
                    viewModel.discardTranscript()
                }
            )
        }
    }

    // MARK: - Symptom Chip View

    private func symptomChipView(chip: String) -> some View {
        let isSelected = viewModel.selectedChips.contains(chip)

        return Button {
            HapticFeedback.shared.impact(.light)
            viewModel.toggleChip(chip)
        } label: {
            HStack(spacing: AppSpacing.micro) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
                Text(chip)
                    .font(.appCaption1)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .foregroundColor(isSelected ? AppColors.background : AppColors.textPrimary)
            .padding(.horizontal, AppSpacing.compact)
            .padding(.vertical, AppSpacing.small)
            .frame(maxWidth: .infinity)
            .background(isSelected ? AppColors.textPrimary : AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(isSelected ? AppColors.textPrimary : AppColors.borderSubtle, lineWidth: 1)
            )
        }
        .accessibilityIdentifier("SymptomChip_\(chip.replacingOccurrences(of: " ", with: "_"))")
    }

    // MARK: - Clinical Context Content

    private var clinicalContextContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            // Duration Picker
            VStack(alignment: .leading, spacing: AppSpacing.micro) {
                Text("Duration")
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppSpacing.compact) {
                        ForEach(SymptomDuration.allCases) { item in
                            let isSelected = viewModel.duration == item
                            Button {
                                HapticFeedback.shared.impact(.light)
                                viewModel.duration = isSelected ? nil : item
                            } label: {
                                Text(item.rawValue)
                                    .font(.appCaption1)
                                    .foregroundColor(isSelected ? AppColors.background : AppColors.textPrimary)
                                    .padding(.horizontal, AppSpacing.standard)
                                    .padding(.vertical, AppSpacing.micro + 2)
                                    .background(isSelected ? AppColors.textPrimary : AppColors.surfaceSecondary)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().stroke(isSelected ? AppColors.textPrimary : AppColors.borderSubtle, lineWidth: 1)
                                    )
                            }
                            .accessibilityIdentifier("DurationChip_\(item.rawValue.replacingOccurrences(of: " ", with: "_"))")
                        }
                    }
                }
            }

            // Severity Selector
            VStack(alignment: .leading, spacing: AppSpacing.micro) {
                Text("Severity")
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)

                HStack(spacing: AppSpacing.compact) {
                    ForEach(SymptomSeverity.allCases) { item in
                        let isSelected = viewModel.severity == item
                        Button {
                            HapticFeedback.shared.impact(.light)
                            viewModel.severity = isSelected ? nil : item
                        } label: {
                            Text(item.rawValue)
                                .font(.appCaption1)
                                .fontWeight(isSelected ? .semibold : .regular)
                                .foregroundColor(isSelected ? AppColors.background : AppColors.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, AppSpacing.small)
                                .background(isSelected ? AppColors.textPrimary : AppColors.surfaceSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.medium)
                                        .stroke(isSelected ? AppColors.textPrimary : AppColors.borderSubtle, lineWidth: 1)
                                )
                        }
                        .accessibilityIdentifier("SeverityChip_\(item.rawValue)")
                    }
                }
            }

            // Age Field
            AppTextField(
                title: "Patient Age (Optional)",
                placeholder: "e.g. 35",
                text: $viewModel.ageText
            )
            .keyboardType(.numberPad)
            .accessibilityIdentifier("SymptomAgeField")

            // Additional Context Field
            AppTextField(
                title: "Additional Medical Context (Optional)",
                placeholder: "Pre-existing conditions, current medications, or allergies...",
                text: $viewModel.additionalContext
            )
            .accessibilityIdentifier("SymptomAdditionalContextField")
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfaceSecondary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - 2. Review Screen

    private var reviewScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                // Emergency Notice Banner (Persistent on review screen)
                if viewModel.hasEmergencyKeywords {
                    NoticeBanner(
                        variant: .emergency,
                        title: "Immediate Emergency Notice",
                        message: "One or more entered symptoms match clinical emergency indicators. MediScanAI is an educational reference tool and does not provide emergency medical triage. If you are experiencing a life-threatening emergency, call 112 immediately or visit an emergency room.",
                        actionTitle: "Emergency Call (112)",
                        action: {
                            if let url = URL(string: "tel://112"), UIApplication.shared.canOpenURL(url) {
                                UIApplication.shared.open(url)
                            }
                        }
                    )
                    .accessibilityIdentifier("SymptomReviewEmergencyNoticeBanner")
                }

                VStack(alignment: .leading, spacing: AppSpacing.micro) {
                    Text("Confirm Your Information")
                        .font(.appTitle3)
                        .fontWeight(.bold)
                        .foregroundColor(AppColors.textPrimary)

                    Text("Verify your reported symptoms and clinical context before submitting for AI analysis.")
                        .font(.appSubheadline)
                        .foregroundColor(AppColors.textSecondary)
                }

                // Target Analysis Routing Card (Unified Composer)
                targetRoutingCard

                // Assembled Symptoms Preview Card (if symptoms provided)
                if viewModel.hasMinimumInput {
                    symptomsReviewCard
                }

                // Attached Medicine Packaging Card (if image attached)
                if viewModel.attachedImage != nil {
                    attachedMedicineReviewCard
                }

                // Mandatory Non-Diagnostic Advisory
                NoticeBanner(
                    variant: .disclaimer,
                    title: "Clinical Analysis Notice",
                    message: "MediScanAI matches reported symptoms against official medical pharmacopoeia monographs for educational guidance. It does not replace a clinical consultation with a licensed physician."
                )

                // Action Buttons
                VStack(spacing: AppSpacing.standard) {
                    AppButton(
                        "Submit for Analysis",
                        icon: "paperplane.fill",
                        variant: .primary,
                        isLoading: viewModel.isSubmitting,
                        isEnabled: viewModel.canSubmit,
                        fullWidth: true
                    ) {
                        HapticFeedback.shared.impact(.medium)
                        Task {
                            await viewModel.submitAnalysis()
                        }
                    }
                    .accessibilityIdentifier("SymptomConfirmSubmitButton")

                    AppButton(
                        "Edit Information",
                        icon: "pencil",
                        variant: .secondary,
                        isEnabled: !viewModel.isSubmitting,
                        fullWidth: true
                    ) {
                        viewModel.backToCompose()
                    }
                    .accessibilityIdentifier("SymptomEditButton")
                }
            }
            .padding(.horizontal, AppSpacing.standard)
            .padding(.top, AppSpacing.standard)
            .padding(.bottom, AppSpacing.extraLarge)
        }
    }

    // MARK: - 3. Analyzing Screen

    private var analyzingScreen: some View {
        VStack(spacing: AppSpacing.large) {
            Spacer()

            ZStack {
                Circle()
                    .fill(AppColors.surfaceSecondary)
                    .frame(width: 88, height: 88)
                    .overlay(
                        Circle().stroke(AppColors.borderSubtle, lineWidth: 1)
                    )

                StatusIndicator(size: 56)
            }

            VStack(spacing: AppSpacing.compact) {
                Text("Analyzing Symptoms...")
                    .font(.appTitle3)
                    .fontWeight(.bold)
                    .foregroundColor(AppColors.textPrimary)

                Text("Querying clinical disease monographs and evaluating formulary indication candidates...")
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.large)
            }

            Spacer()
        }
        .padding(.horizontal, AppSpacing.standard)
        .accessibilityIdentifier("SymptomAnalyzingScreen")
    }

    // MARK: - 4. Error Screen

    private func errorScreen(message: String) -> some View {
        VStack(spacing: AppSpacing.large) {
            Spacer()

            ZStack {
                Circle()
                    .fill(AppColors.statusDangerFill)
                    .frame(width: 88, height: 88)
                    .overlay(
                        Circle().stroke(AppColors.statusDangerBorder, lineWidth: 1)
                    )

                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 36))
                    .foregroundColor(AppColors.statusDanger)
            }

            VStack(spacing: AppSpacing.compact) {
                Text("Analysis Failed")
                    .font(.appTitle3)
                    .fontWeight(.bold)
                    .foregroundColor(AppColors.textPrimary)

                Text(message)
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.large)
            }

            VStack(spacing: AppSpacing.standard) {
                AppButton(
                    "Try Again",
                    icon: "arrow.clockwise",
                    variant: .primary,
                    fullWidth: true
                ) {
                    Task {
                        await viewModel.submitAnalysis()
                    }
                }
                .accessibilityIdentifier("SymptomErrorRetryButton")

                AppButton(
                    "Back to Editing",
                    icon: "pencil",
                    variant: .secondary,
                    fullWidth: true
                ) {
                    viewModel.backToCompose()
                }
                .accessibilityIdentifier("SymptomErrorEditButton")
            }
            .padding(.horizontal, AppSpacing.standard)

            Spacer()
        }
        .padding(.horizontal, AppSpacing.standard)
        .accessibilityIdentifier("SymptomErrorScreen")
    }

    // MARK: - 5. Unified Review & Multimodal Sections (Stage 2)

    private var targetRoutingCard: some View {
        AppCard(
            backgroundColor: AppColors.surfaceSecondary,
            borderColor: AppColors.borderSubtle,
            padding: AppSpacing.standard
        ) {
            HStack(spacing: AppSpacing.standard) {
                ZStack {
                    Circle()
                        .fill(AppColors.surfaceTertiary)
                        .frame(width: 44, height: 44)
                    Image(systemName: viewModel.targetRouting.badgeIcon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppColors.textPrimary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(viewModel.targetRouting.title)
                            .font(.appSubheadline)
                            .fontWeight(.bold)
                            .foregroundColor(AppColors.textPrimary)

                        Spacer()

                        Text(viewModel.targetRouting.rawValue)
                            .font(.system(.caption2, design: .monospaced))
                            .fontWeight(.semibold)
                            .foregroundColor(AppColors.textTertiary)
                            .padding(.horizontal, AppSpacing.compact)
                            .padding(.vertical, 2)
                            .background(AppColors.surfaceTertiary)
                            .clipShape(Capsule())
                    }

                    Text(viewModel.targetRouting.subtitle)
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
        }
        .accessibilityIdentifier("SymptomReviewTargetRoutingCard")
    }

    private var symptomsReviewCard: some View {
        AppCard(
            backgroundColor: AppColors.surfacePrimary,
            borderColor: AppColors.borderSubtle,
            padding: AppSpacing.standard
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                HStack {
                    Image(systemName: "doc.text")
                        .foregroundColor(AppColors.textSecondary)
                    Text("STRUCTURED CLINICAL SUBMISSION")
                        .font(.appCaption2)
                        .fontWeight(.bold)
                        .tracking(1.0)
                        .foregroundColor(AppColors.textTertiary)

                    Spacer()

                    Text("\(viewModel.assembledCharacterCount) chars")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(AppColors.textTertiary)
                }

                AppDivider()

                Text(viewModel.assembledPayload)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundColor(AppColors.textPrimary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("SymptomReviewPayloadCard")
    }

    private var attachedMedicineReviewCard: some View {
        AppCard(
            backgroundColor: AppColors.surfacePrimary,
            borderColor: AppColors.borderSubtle,
            padding: AppSpacing.standard
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                HStack {
                    Image(systemName: "pills.fill")
                        .foregroundColor(AppColors.textSecondary)
                    Text("ATTACHED MEDICINE PACKAGING")
                        .font(.appCaption2)
                        .fontWeight(.bold)
                        .tracking(1.0)
                        .foregroundColor(AppColors.textTertiary)

                    Spacer()

                    Text(OCREngineManager.shared.selectedEngine == .appleVision ? "Apple Vision OCR" : "PaddleOCR (Backend)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(AppColors.textTertiary)
                }

                AppDivider()

                HStack(alignment: .top, spacing: AppSpacing.standard) {
                    if let img = viewModel.attachedImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .stroke(AppColors.borderSubtle, lineWidth: 1)
                            )
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.micro) {
                        if OCREngineManager.shared.selectedEngine == .appleVision {
                            if viewModel.extractedOcrText.isEmpty {
                                Text("No text detected on packaging label.")
                                    .font(.appCaption2)
                                    .foregroundColor(AppColors.textTertiary)
                                    .italic()
                            } else {
                                Text(viewModel.extractedOcrText)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundColor(AppColors.textSecondary)
                                    .lineSpacing(2)
                                    .lineLimit(4)
                            }
                        } else {
                            Text("Image will be processed directly on the server by PaddleOCR.")
                                .font(.appCaption2)
                                .foregroundColor(AppColors.textTertiary)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("SymptomReviewAttachedMedicineCard")
    }

    private var medicinePhotoSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            if let img = viewModel.attachedImage {
                AppCard(
                    backgroundColor: AppColors.surfaceSecondary,
                    borderColor: AppColors.borderSubtle,
                    padding: AppSpacing.standard
                ) {
                    VStack(alignment: .leading, spacing: AppSpacing.standard) {
                        HStack {
                            Image(systemName: "pills.fill")
                                .foregroundColor(AppColors.textSecondary)
                            Text("ATTACHED MEDICINE PACKAGING")
                                .font(.appCaption2)
                                .fontWeight(.bold)
                                .tracking(1.0)
                                .foregroundColor(AppColors.textTertiary)

                            Spacer()

                            Button(role: .destructive) {
                                HapticFeedback.shared.impact(.light)
                                viewModel.removeAttachedImage()
                            } label: {
                                HStack(spacing: AppSpacing.micro) {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                    Text("Remove")
                                        .font(.appCaption2)
                                }
                                .foregroundColor(AppColors.statusDanger)
                            }
                            .accessibilityIdentifier("SymptomComposerRemoveImageButton")
                        }

                        AppDivider()

                        HStack(alignment: .top, spacing: AppSpacing.standard) {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppRadius.medium)
                                        .stroke(AppColors.borderSubtle, lineWidth: 1)
                                )

                            VStack(alignment: .leading, spacing: AppSpacing.micro) {
                                HStack {
                                    Text(OCREngineManager.shared.selectedEngine == .appleVision ? "Apple Vision OCR" : "PaddleOCR (Backend)")
                                        .font(.appCaption1)
                                        .fontWeight(.semibold)
                                        .foregroundColor(AppColors.textPrimary)

                                    if let ms = viewModel.ocrDurationMs {
                                        Text("· \(ms)ms")
                                            .font(.caption2)
                                            .foregroundColor(AppColors.textTertiary)
                                    }
                                }

                                if OCREngineManager.shared.selectedEngine == .appleVision {
                                    if viewModel.isProcessingImage {
                                        HStack(spacing: AppSpacing.micro) {
                                            ProgressView()
                                                .scaleEffect(0.7)
                                            Text("Recognizing label text...")
                                                .font(.appCaption2)
                                                .foregroundColor(AppColors.textTertiary)
                                        }
                                    } else if viewModel.extractedOcrText.isEmpty {
                                        Text("No text detected on label")
                                            .font(.appCaption2)
                                            .foregroundColor(AppColors.textTertiary)
                                            .italic()
                                    } else {
                                        Text(viewModel.extractedOcrText.prefix(120) + (viewModel.extractedOcrText.count > 120 ? "..." : ""))
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(AppColors.textSecondary)
                                            .lineLimit(3)
                                    }
                                } else {
                                    Text("Single-engine rule: On-device OCR bypassed for backend PaddleOCR.")
                                        .font(.appCaption2)
                                        .foregroundColor(AppColors.textTertiary)
                                }
                            }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.compact) {
                    HStack {
                        Text("ATTACH MEDICINE PHOTO (OPTIONAL)")
                            .font(.appCaption1)
                            .fontWeight(.bold)
                            .tracking(1.0)
                            .foregroundColor(AppColors.textTertiary)

                        Spacer()
                    }

                    HStack(spacing: AppSpacing.standard) {
                        Button {
                            HapticFeedback.shared.impact(.light)
                            isShowingCameraSheet = true
                        } label: {
                            HStack(spacing: AppSpacing.micro) {
                                Image(systemName: "camera.fill")
                                    .font(.caption)
                                Text("Take Photo")
                                    .font(.appSubheadline)
                                    .fontWeight(.medium)
                            }
                            .foregroundColor(AppColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, AppSpacing.small)
                            .background(AppColors.surfaceSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .stroke(AppColors.borderSubtle, lineWidth: 1)
                            )
                        }
                        .accessibilityIdentifier("SymptomComposerTakePhotoButton")

                        PhotosPicker(selection: $viewModel.selectedPhotoItem, matching: .images) {
                            HStack(spacing: AppSpacing.micro) {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.caption)
                                Text("Photo Library")
                                    .font(.appSubheadline)
                                    .fontWeight(.medium)
                            }
                            .foregroundColor(AppColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, AppSpacing.small)
                            .background(AppColors.surfaceSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .stroke(AppColors.borderSubtle, lineWidth: 1)
                            )
                        }
                        .accessibilityIdentifier("SymptomComposerPhotoLibraryButton")
                    }
                }
            }
        }
    }
}
