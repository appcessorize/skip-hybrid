import SwiftUI

/// The intro video full screen first (Skip or let it end), then the pages.
struct OnboardingContainerView: View {
    @Environment(AppState.self) private var appState
    @State private var currentPage = LaunchHooks.onboardingPage

    var body: some View {
        if currentPage == 0 {
            OnboardingVideoView {
                withAnimation { currentPage = 1 }
            }
            .transition(.opacity)
        } else {
            TabView(selection: $currentPage) {
                OnboardingHeroView {
                    withAnimation { currentPage = 2 }
                }
                .tag(1)

                OnboardingAIView {
                    withAnimation { currentPage = 3 }
                }
                .tag(2)

                OnboardingPodcastersView {
                    withAnimation { currentPage = 4 }
                }
                .tag(3)

                OnboardingSkipAdsView {
                    withAnimation { currentPage = 5 }
                }
                .tag(4)

                WelcomeView()
                    .tag(5)
            }
            .tabViewStyle(.page(indexDisplayMode: currentPage < 5 ? .always : .never))
            .ignoresSafeArea()
        }
    }
}
