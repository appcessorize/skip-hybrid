import SwiftUI

/// Last intro screen. From the Superwall app, with the paywall, the Pow
/// effects and the placeholder Terms link taken out: this build is a demo.
struct WelcomeView: View {
    @Environment(AppState.self) private var appState
    @State private var showTitle = false
    @State private var showSubtitle = false
    @State private var showButton = false

    var body: some View {
        VStack {
            Spacer()

            if showTitle {
                Text("Skip🦘")
                    .font(Theme.display(36))
                    .tracking(-1)
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            }

            if showSubtitle {
                Text("Life's too Short for Podcast Ads")
                    .font(Theme.body(17))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }

            Spacer()

            if showButton {
                VStack(spacing: 14) {
                    Button {
                        appState.completeOnboarding()
                    } label: {
                        Text("Start")
                            .font(Theme.display(18))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(.tint)
                            .clipShape(.rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 56)
                .transition(.opacity)
            }
        }
        .task {
            // Fetch Apple's speech model now so the first episode isn't kept waiting.
            Task.detached { try? await SpeechAssets.ensureInstalled() }
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { showTitle = true }
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation(.easeInOut(duration: 0.4)) { showSubtitle = true }
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(.easeInOut(duration: 0.4)) { showButton = true }
        }
    }
}
