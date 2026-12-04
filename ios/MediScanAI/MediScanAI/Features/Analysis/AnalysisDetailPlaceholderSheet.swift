import SwiftUI

// MARK: - Analysis Detail Sheet (Phase 7 Shared Report Renderer & Export)

public struct AnalysisDetailPlaceholderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var appEnvironment: AppEnvironment?

    public let item: AnalysisListItem

    @State private var detail: AnalysisDetailResponse? = nil
    @State private var isLoading: Bool = true
    @State private var errorMessage: String? = nil

    public init(item: AnalysisListItem) {
        self.item = item
    }

    @ViewBuilder
    public var body: some View {
        if let detail = detail {
            // Shared report renderer with native sections and TXT export
            AnalysisResultView(
                result: AnalysisResultResponse(from: detail),
                onDismiss: { dismiss() }
            )
            .accessibilityIdentifier("AnalysisDetailPlaceholderSheet")
        } else if isLoading {
            ZStack {
                AppColors.background
                    .ignoresSafeArea()

                AppStageLoadingView(stageText: "Loading clinical report...")
            }
            .task {
                await fetchDetail()
            }
            .accessibilityIdentifier("AnalysisDetailPlaceholderSheet")
        } else {
            // Fallback card if detail fetch fails
            fallbackView
                .task {
                    await fetchDetail()
                }
                .accessibilityIdentifier("AnalysisDetailPlaceholderSheet")
        }
    }

    private var fallbackView: some View {
        NavigationStack {
            ZStack {
                AppColors.background
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.large) {
                        AppCard {
                            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                                HStack {
                                    Text("Analysis #\(item.id)")
                                        .font(.appHeadline)
                                        .foregroundColor(AppColors.textPrimary)

                                    Spacer()

                                    Text(item.modality.uppercased())
                                        .font(.appCaption2)
                                        .fontWeight(.bold)
                                        .foregroundColor(AppColors.textPrimary)
                                        .padding(.horizontal, AppSpacing.compact)
                                        .padding(.vertical, AppSpacing.micro)
                                        .background(AppColors.surfaceTertiary)
                                        .cornerRadius(AppRadius.small)
                                }

                                AppDivider()

                                if let verdict = item.verdict {
                                    Text(verdict)
                                        .font(.appSubheadline)
                                        .foregroundColor(AppColors.textPrimary)
                                }

                                if let error = errorMessage {
                                    Text(error)
                                        .font(.appCaption1)
                                        .foregroundColor(AppColors.statusWarning)
                                }
                            }
                        }
                    }
                    .padding(AppSpacing.standard)
                }
            }
            .navigationTitle("Analysis Record")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(AppColors.textPrimary)
                    .accessibilityIdentifier("AnalysisDetail_DoneButton")
                }
            }
        }
    }

    private func fetchDetail() async {
        guard let client = appEnvironment?.networkClient else {
            // Environment not available (e.g. preview)
            self.isLoading = false
            return
        }

        do {
            let res = try await client.send(
                endpoint: .analysisDetail(id: item.id),
                responseType: AnalysisDetailResponse.self
            )
            self.detail = res
            self.isLoading = false
        } catch {
            self.errorMessage = "Could not load full analysis details."
            self.isLoading = false
        }
    }
}
