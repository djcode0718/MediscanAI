import SwiftUI

// MARK: - OCR Review and Text Correction View

public struct OCRReviewView: View {
    @Bindable public var viewModel: ScanViewModel
    @FocusState private var isTextEditorFocused: Bool

    public init(viewModel: ScanViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            AppColors.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header Navigation Bar
                headerBar

                ScrollView {
                    VStack(spacing: AppSpacing.large) {
                        // Image Thumbnail Preview
                        imagePreviewCard

                        // OCR Confidence & Detection Status Banner
                        ocrStatusBanner

                        // Extracted Text Correction Editor
                        textCorrectionSection

                        // Action Buttons
                        actionButtonsSection
                    }
                    .padding(.horizontal, AppSpacing.standard)
                    .padding(.top, AppSpacing.standard)
                    .padding(.bottom, AppSpacing.extraLarge)
                }
            }
        }
        .accessibilityIdentifier("OCRReviewView")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isTextEditorFocused = false
                }
                .foregroundColor(AppColors.textPrimary)
            }
        }
    }

    // MARK: - Subviews

    private var headerBar: some View {
        HStack {
            Button {
                Task { @MainActor in
                    await viewModel.retake()
                }
            } label: {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: "chevron.left")
                    Text("Retake")
                }
                .font(.appSubheadline)
                .foregroundColor(AppColors.textSecondary)
            }
            .accessibilityIdentifier("OCRReviewRetakeButton")

            Spacer()

            Text("Review Packaging")
                .font(.appHeadline)
                .foregroundColor(AppColors.textPrimary)

            Spacer()

            // Balance spacing
            Color.clear
                .frame(width: 60, height: 24)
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

    private var imagePreviewCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            HStack {
                Text("Captured Packaging")
                    .font(.appCaption1)
                    .foregroundColor(AppColors.textSecondary)
                    .textCase(.uppercase)

                Spacer()

                if let processed = viewModel.processedImage {
                    Text("\(processed.width) × \(processed.height) · \(processed.byteSize / 1024) KB")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                        .monospacedDigit()
                }
            }

            if let image = viewModel.capturedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .frame(maxWidth: .infinity)
                    .background(AppColors.background)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(AppColors.borderSubtle, lineWidth: 1)
                    )
            } else {
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(AppColors.surfaceSecondary)
                    .frame(height: 140)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 32))
                            .foregroundColor(AppColors.textTertiary)
                    )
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

    private var ocrStatusBanner: some View {
        let engine = OCREngineManager.shared.selectedEngine

        return HStack(spacing: AppSpacing.compact) {
            if engine == .paddleOCR {
                Image(systemName: "server.rack")
                    .foregroundColor(AppColors.textSecondary)
                Text("PaddleOCR (Backend Server) — Label will be extracted upon submission")
                    .font(.appCaption1)
                    .foregroundColor(AppColors.textSecondary)
            } else if !viewModel.extractedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if viewModel.ocrConfidence >= 0.85 {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppColors.statusSuccess)
                    Text("Apple Vision: Label detected (\(Int(viewModel.ocrConfidence * 100))% conf\(viewModel.ocrDurationMs.map { ", \($0)ms" } ?? ""))")
                        .font(.appCaption1)
                        .foregroundColor(AppColors.statusSuccess)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(AppColors.statusWarning)
                    Text("Low confidence (\(Int(viewModel.ocrConfidence * 100))%) — verify text below")
                        .font(.appCaption1)
                        .foregroundColor(AppColors.statusWarning)
                }
            } else {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(AppColors.textSecondary)
                Text("No text detected. You can enter medicine name below or submit image.")
                    .font(.appCaption1)
                    .foregroundColor(AppColors.textSecondary)
            }

            Spacer()

            if engine == .appleVision {
                Button {
                    Task { @MainActor in
                        await viewModel.retryOCR()
                    }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "arrow.clockwise")
                        Text("Re-run")
                    }
                    .font(.appCaption2)
                    .foregroundColor(AppColors.textPrimary)
                }
                .accessibilityIdentifier("OCRReviewRetryButton")
            }
        }
        .padding(.horizontal, AppSpacing.standard)
        .padding(.vertical, AppSpacing.compact)
        .background(AppColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private var textCorrectionSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            HStack {
                Text("Extracted Medicine Label")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Spacer()

                Text("\(viewModel.extractedText.count)/4000")
                    .font(.appCaption2)
                    .foregroundColor(AppColors.textTertiary)
                    .monospacedDigit()
            }

            Text("Verify medicine brand, generic name, dosage (mg/ml), and instructions before submitting:")
                .font(.appCaption1)
                .foregroundColor(AppColors.textSecondary)

            ZStack(alignment: .topLeading) {
                AppColors.surfaceSecondary
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))

                TextEditor(text: $viewModel.extractedText)
                    .font(.appBody)
                    .foregroundColor(AppColors.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(AppSpacing.compact)
                    .frame(minHeight: 140)
                    .focused($isTextEditorFocused)
                    .accessibilityIdentifier("OCRTextEditor")

                if viewModel.extractedText.isEmpty {
                    Text("e.g. Paracetamol 500mg tablets, take 1 tablet every 6 hours...")
                        .font(.appBody)
                        .foregroundColor(AppColors.textTertiary)
                        .padding(.horizontal, AppSpacing.standard)
                        .padding(.vertical, AppSpacing.compact + 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(isTextEditorFocused ? AppColors.borderFocus : AppColors.borderSubtle, lineWidth: 1)
            )
        }
        .padding(AppSpacing.standard)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
    }

    private var actionButtonsSection: some View {
        VStack(spacing: AppSpacing.standard) {
            AppButton(
                "Analyze Medicine",
                icon: "sparkles",
                variant: .primary,
                isLoading: false,
                isEnabled: viewModel.processedImage != nil,
                fullWidth: true
            ) {
                Task { @MainActor in
                    await viewModel.submitAnalysis()
                }
            }
            .accessibilityIdentifier("OCRAnalyzeButton")

            AppButton(
                "Retake Photo",
                icon: "camera",
                variant: .ghost,
                isLoading: false,
                isEnabled: true,
                fullWidth: true
            ) {
                Task { @MainActor in
                    await viewModel.retake()
                }
            }
            .accessibilityIdentifier("OCRRetakePhotoButton")
        }
    }
}
