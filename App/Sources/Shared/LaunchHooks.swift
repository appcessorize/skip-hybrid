import Foundation
import PodcastDirectoryKit

/// Launch arguments for driving the app without tapping (QA and screenshots),
/// like the bench's `-runAll`. Everything they open is real Podcast Index data.
///
///     -play "crime junkie"   open the first episode of the first matching show
///     -episode 2             …pick the third episode instead (0-based)
///     -tab settings          start on a tab: podcasts | favorites | settings
///     -seek 45               start playback at 45 s (screenshots of a skip)
///     -scrollBottom          open the player scrolled to the ad list
///     -onboardingPage 4      open the intro on a given page
///     -onboarding / -skipOnboarding   (AppState)
enum LaunchHooks {
    static func flag(_ f: String) -> Bool { ProcessInfo.processInfo.arguments.contains(f) }
    static var seek: Double? { value(after: "-seek").flatMap(Double.init) }
    static var onboardingPage: Int { value(after: "-onboardingPage").flatMap(Int.init) ?? 0 }

    static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var tab: String? { value(after: "-tab") }

    @MainActor
    static func openRequestedEpisode(in player: Player) async -> Bool {
        guard let term = value(after: "-play"),
              let show = try? await podcastIndex.search(term).first,
              let episodes = try? await podcastIndex.episodes(feedID: show.id),
              !episodes.isEmpty else { return false }
        let index = min(Int(value(after: "-episode") ?? "0") ?? 0, episodes.count - 1)
        player.open(episodes[index], podcast: show)
        return true
    }
}
