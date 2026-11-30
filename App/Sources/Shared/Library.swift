import Foundation
import Observation
import PodcastDirectoryKit

/// Favourites, played state and resume positions, kept in UserDefaults.
@MainActor
@Observable
final class Library {

    private(set) var favorites: [Episode] = []
    private(set) var played: Set<Int> = []
    private(set) var progress: [Int: Double] = [:]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favorites = load([Episode].self, "favoriteEpisodes") ?? []
        played = load(Set<Int>.self, "playedEpisodes") ?? []
        progress = load([Int: Double].self, "episodeProgress") ?? [:]
    }

    func isFavorite(_ e: Episode) -> Bool { favorites.contains { $0.id == e.id } }

    func toggleFavorite(_ e: Episode) {
        if isFavorite(e) { favorites.removeAll { $0.id == e.id } } else { favorites.insert(e, at: 0) }
        save(favorites, "favoriteEpisodes")
    }

    func isPlayed(_ e: Episode) -> Bool { played.contains(e.id) }

    func setPlayed(_ e: Episode, _ value: Bool) {
        if value { played.insert(e.id); progress[e.id] = nil } else { played.remove(e.id) }
        save(played, "playedEpisodes"); save(progress, "episodeProgress")
    }

    func resumePosition(_ e: Episode) -> Double { progress[e.id] ?? 0 }

    func saveProgress(_ e: Episode, _ seconds: Double) {
        progress[e.id] = seconds > 5 ? seconds : nil
        save(progress, "episodeProgress")
    }

    private func load<T: Decodable>(_ t: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let d = try? JSONEncoder().encode(v) { defaults.set(d, forKey: key) }
    }
}
