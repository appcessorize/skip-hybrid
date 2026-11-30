import SwiftUI
import FirebaseCore
import FirebaseAppCheck

@main
struct SkipApp: App {
    @State private var appState = AppState()
    @State private var library: Library
    @State private var player: Player

    init() {
        // App Check must be set up before Firebase. Firebase AI Logic rejects
        // cloud requests that carry no App Check token.
        #if DEBUG || targetEnvironment(simulator)
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
        AppCheck.setAppCheckProviderFactory(AppAttestProviderFactory())
        #endif
        FirebaseApp.configure()
        HybridSelfTest.runIfAsked()
        // -clearDownloads: forget saved episodes and their ad analysis (QA).
        if CommandLine.arguments.contains("-clearDownloads") { SkipEngine.clearDownloads() }

        let library = Library()
        _library = State(initialValue: library)
        _player = State(initialValue: Player(engine: SkipEngine(), library: library))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if appState.hasCompletedOnboarding {
                    MainTabs()
                } else {
                    OnboardingContainerView()
                }
            }
            .environment(appState)
            .environment(library)
            .environment(player)
        }
    }
}
