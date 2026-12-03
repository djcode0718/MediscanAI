import SwiftUI

// MARK: - Symptom Composer Sheet Bridge (Phase 8.1 Native Symptom Experience)

public struct SymptomComposerPlaceholderSheet: View {
    @Environment(AppEnvironment.self) private var environment

    public init() {}

    public var body: some View {
        SymptomComposerView(
            networkClient: environment.networkClient,
            authManager: environment.authManager
        )
    }
}
