import SwiftUI
import PhotosUI

// MARK: - Scan View (Phase 7 Native SwiftUI Camera, Inspection & OCR Pipeline)

public struct ScanView: View {
    @State private var viewModel: ScanViewModel
    @Environment(\.scenePhase) private var scenePhase

    public init(viewModel: ScanViewModel) {
        self._viewModel = State(wrappedValue: viewModel)
    }

    public init(networkClient: NetworkClientProtocol, authManager: AuthManager? = nil) {
        let vm = ScanViewModel(networkClient: networkClient, authManager: authManager)
        self._viewModel = State(wrappedValue: vm)
    }

    public var body: some View {
        ZStack {
            AppColors.background
                .ignoresSafeArea()

            switch viewModel.currentStep {
            case .camera:
                cameraViewfinderScreen
            case .processingImage:
                processingOverlay(title: "Analyzing Packaging", subtitle: "Extracting label text with Apple Vision...")
            case .review:
                OCRReviewView(viewModel: viewModel)
            case .analyzing:
                processingOverlay(title: "Clinical Analysis", subtitle: "Running multimodal RAG inference...")
            case .result(let response):
                AnalysisResultView(result: response) {
                    Task { @MainActor in
                        await viewModel.reset()
                    }
                }
            case .error(let message):
                errorStateView(message: message)
            }
        }
        .task {
            await viewModel.onAppear()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { @MainActor in
                    await viewModel.onAppear()
                }
            } else if newPhase == .background {
                Task { @MainActor in
                    await viewModel.onDisappear()
                }
            }
        }
        .accessibilityIdentifier("ScanView")
    }

    // MARK: - Viewfinder Screen

    private var cameraViewfinderScreen: some View {
        VStack(spacing: 0) {
            // Header Bar with Title & Server Connection Badge
            topHeaderBar

            // Camera Viewfinder / Simulator Fallback Area
            ZStack {
                if viewModel.cameraService.isCameraAvailable {
                    CameraPreviewView(session: viewModel.cameraService.captureSession)
                        .ignoresSafeArea()
                } else {
                    simulatorViewfinderFallback
                }

                // Packaging Framing Reticle
                viewfinderFramingReticle

                // Top Floating Camera Controls (Torch & Flash)
                VStack {
                    floatingCameraControls
                        .padding(.top, AppSpacing.standard)
                        .padding(.horizontal, AppSpacing.standard)
                    Spacer()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .stroke(AppColors.borderSubtle, lineWidth: 1)
            )
            .padding(.horizontal, AppSpacing.compact)

            // Bottom Shutter & Gallery Controls
            bottomControlsBar
                .padding(.vertical, AppSpacing.standard)
        }
    }

    private var topHeaderBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: AppSpacing.micro) {
                Text("Medicine Scan")
                    .font(.appTitle2)
                    .foregroundColor(AppColors.textPrimary)

                Text("Align packaging label within the reticle")
                    .font(.appCaption1)
                    .foregroundColor(AppColors.textSecondary)
            }

            Spacer()

            ServerConnectionBadge()
        }
        .padding(.horizontal, AppSpacing.standard)
        .padding(.top, AppSpacing.compact)
        .padding(.bottom, AppSpacing.compact)
    }

    private var simulatorViewfinderFallback: some View {
        ZStack {
            AppColors.surfacePrimary

            VStack(spacing: AppSpacing.standard) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 48, weight: .light))
                    .foregroundColor(AppColors.textSecondary)

                VStack(spacing: AppSpacing.micro) {
                    Text("Simulator Camera Emulation")
                        .font(.appHeadline)
                        .foregroundColor(AppColors.textPrimary)

                    Text("Use the shutter to test with synthetic packaging,\nor choose a medicine photo from your library below.")
                        .font(.appCaption1)
                        .foregroundColor(AppColors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppSpacing.large)
                }

                HStack(spacing: AppSpacing.micro) {
                    Circle()
                        .fill(AppColors.statusSuccess)
                        .frame(width: 6, height: 6)

                    Text("Vision OCR Ready")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                }
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, 4)
                .background(AppColors.surfaceSecondary)
                .clipShape(Capsule())
            }
        }
    }

    private var viewfinderFramingReticle: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width - 48, 340)
            let height = width * 0.65

            ZStack {
                // Dimmed outer surround
                Color.clear

                // Framing Box with Corner Accents
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(AppColors.borderFocus.opacity(0.8), lineWidth: 1.5)
                    .frame(width: width, height: height)
                    .overlay(
                        VStack {
                            HStack {
                                cornerMarker(rotation: 0)
                                Spacer()
                                cornerMarker(rotation: 90)
                            }
                            Spacer()
                            HStack {
                                cornerMarker(rotation: 270)
                                Spacer()
                                cornerMarker(rotation: 180)
                            }
                        }
                    )

                // Guidance Prompt
                VStack {
                    Spacer()
                    Text("MEDICINE PACKAGING / BLISTER PACK")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundColor(AppColors.textSecondary)
                        .padding(.horizontal, AppSpacing.compact)
                        .padding(.vertical, 4)
                        .background(AppColors.background.opacity(0.7))
                        .clipShape(Capsule())
                        .padding(.bottom, AppSpacing.standard)
                }
                .frame(width: width, height: height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cornerMarker(rotation: Double) -> some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 16))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 16, y: 0))
        }
        .stroke(AppColors.textPrimary, lineWidth: 3)
        .frame(width: 16, height: 16)
        .rotationEffect(.degrees(rotation))
        .padding(6)
    }

    private var floatingCameraControls: some View {
        HStack {
            // Flash Mode Toggle
            Button {
                HapticFeedback.shared.impact(.light)
                viewModel.toggleFlash()
            } label: {
                HStack(spacing: AppSpacing.micro) {
                    Image(systemName: flashIconName)
                    Text(viewModel.flashMode.rawValue.uppercased())
                        .font(.appCaption2)
                        .fontWeight(.semibold)
                }
                .foregroundColor(AppColors.textPrimary)
                .padding(.horizontal, AppSpacing.compact)
                .padding(.vertical, AppSpacing.micro)
                .background(AppColors.surfaceSecondary.opacity(0.85))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AppColors.borderSubtle, lineWidth: 1))
            }
            .accessibilityLabel("Flash Mode")
            .accessibilityIdentifier("FlashModeButton")

            Spacer()

            // Torch Toggle Button
            Button {
                HapticFeedback.shared.impact(.light)
                viewModel.toggleTorch()
            } label: {
                Image(systemName: viewModel.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    .foregroundColor(viewModel.isTorchOn ? AppColors.statusWarning : AppColors.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(AppColors.surfaceSecondary.opacity(0.85))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(AppColors.borderSubtle, lineWidth: 1))
            }
            .accessibilityLabel("Torch Light")
            .accessibilityIdentifier("TorchToggleButton")
        }
    }

    private var flashIconName: String {
        switch viewModel.flashMode {
        case .off: return "bolt.slash.fill"
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.automatic.fill"
        }
    }

    private var bottomControlsBar: some View {
        HStack(alignment: .center) {
            // Gallery Photo Picker
            PhotosPicker(
                selection: $viewModel.selectedPhotoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                ZStack {
                    Circle()
                        .fill(AppColors.surfaceSecondary)
                        .frame(width: 48, height: 48)
                        .overlay(Circle().stroke(AppColors.borderSubtle, lineWidth: 1))

                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 20))
                        .foregroundColor(AppColors.textPrimary)
                }
            }
            .accessibilityLabel("Choose from Library")
            .accessibilityIdentifier("PhotosPickerButton")

            Spacer()

            // Primary Shutter Button
            Button {
                HapticFeedback.shared.impact(.medium)
                Task { @MainActor in
                    await viewModel.capturePhoto()
                }
            } label: {
                ZStack {
                    Circle()
                        .stroke(AppColors.borderPrimary, lineWidth: 4)
                        .frame(width: 76, height: 76)

                    Circle()
                        .fill(AppColors.textPrimary)
                        .frame(width: 62, height: 62)
                }
            }
            .accessibilityLabel("Capture Photo")
            .accessibilityIdentifier("ShutterCaptureButton")
            .buttonStyle(AppScaleButtonStyle(scaleAmount: 0.94))

            Spacer()

            // Placeholder to balance photos picker
            Color.clear
                .frame(width: 48, height: 48)
        }
        .padding(.horizontal, AppSpacing.extraLarge)
    }

    // MARK: - Processing Overlays

    private func processingOverlay(title: String, subtitle: String) -> some View {
        VStack(spacing: AppSpacing.large) {
            StatusIndicator(size: 64)

            VStack(spacing: AppSpacing.compact) {
                Text(title)
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Text(subtitle)
                    .font(.appSubheadline)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(AppSpacing.extraLarge)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
        .accessibilityIdentifier("ScanProcessingOverlay")
    }

    // MARK: - Error Screen

    private func errorStateView(message: String) -> some View {
        VStack(spacing: AppSpacing.large) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundColor(AppColors.statusWarning)

            VStack(spacing: AppSpacing.compact) {
                Text("Inspection Could Not Complete")
                    .font(.appHeadline)
                    .foregroundColor(AppColors.textPrimary)

                Text(message)
                    .font(.appBody)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.standard)
            }

            VStack(spacing: AppSpacing.compact) {
                AppButton("Try Again", icon: "arrow.counterclockwise", variant: .primary, fullWidth: true) {
                    Task { @MainActor in
                        await viewModel.retake()
                    }
                }
                .accessibilityIdentifier("ErrorRetryButton")

                if let retrySec = viewModel.retryCountdown {
                    Text("Auto-retry suggested in \(retrySec)s")
                        .font(.appCaption2)
                        .foregroundColor(AppColors.textTertiary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, AppSpacing.standard)
        }
        .padding(AppSpacing.extraLarge)
        .background(AppColors.surfacePrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(AppColors.borderSubtle, lineWidth: 1)
        )
        .padding(.horizontal, AppSpacing.large)
        .accessibilityIdentifier("ScanErrorStateView")
    }
}
