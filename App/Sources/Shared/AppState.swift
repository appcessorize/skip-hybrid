import Foundation
import Observation

/// Whether the intro has been seen. (The Superwall app's AppState, minus
/// Firebase sign-in — this is a demo with no accounts.)
@MainActor
@Observable
final class AppState {
    var hasCompletedOnboarding: Bool = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding") {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "hasCompletedOnboarding") }
    }

    init() {
        // Screenshot/QA hooks: -onboarding replays the intro, -skipOnboarding jumps past it.
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-onboarding") { hasCompletedOnboarding = false }
        if args.contains("-skipOnboarding") { hasCompletedOnboarding = true }
    }

    func completeOnboarding() { hasCompletedOnboarding = true }
    func resetOnboarding() { hasCompletedOnboarding = false }
}
