import SwiftUI
import PodcastDirectoryKit

struct EpisodeListView: View {
    let podcast: Podcast
    @State private var episodes: [Episode] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        Group {
            if loading {
                KangarooLoadingView(label: "Loading episodes")
            } else if let error {
                ContentUnavailableView("Couldn't load episodes", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if episodes.isEmpty {
                ContentUnavailableView("No Episodes", systemImage: "mic")
            } else {
                List {
                    Section {
                        header
                    }
                    .listRowSeparator(.hidden)
                    Section("Episodes") {
                        ForEach(episodes) { e in
                            NavigationLink { PlayerView(episode: e, podcast: podcast) } label: {
                                EpisodeRow(episode: e, fallbackArt: podcast.artworkURL)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(podcast.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .miniPlayerInset()
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Artwork(url: podcast.artworkURL, size: 96, radius: 12)
            VStack(alignment: .leading, spacing: 6) {
                Text(podcast.title).font(.title3.bold()).lineLimit(3)
                if let a = podcast.author { Text(a).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        guard episodes.isEmpty else { return }
        do { episodes = try await podcastIndex.episodes(feedID: podcast.id) }
        catch { self.error = error.localizedDescription }
        loading = false
    }
}

/// Episode row with favourite / played swipe actions (Podcastappnew).
struct EpisodeRow: View {
    let episode: Episode
    var fallbackArt: URL?
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: episode.artworkURL ?? fallbackArt, size: 54)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(episode.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(library.isPlayed(episode) ? .secondary : .primary)
                    if library.isFavorite(episode) {
                        Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Theme.accent)
                    }
                }
                HStack(spacing: 4) {
                    if let d = episode.published {
                        Text(d.formatted(date: .abbreviated, time: .omitted))
                    }
                    Text("· \(episode.durationLabel)")
                    if player.isCurrent(episode) {
                        Image(systemName: "waveform").foregroundStyle(Theme.accent)
                    } else if library.isPlayed(episode) {
                        Text("· Played")
                    } else if library.resumePosition(episode) > 0 {
                        Text("· \(clock(library.resumePosition(episode))) in")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button { library.toggleFavorite(episode) } label: {
                Label("Favorite", systemImage: library.isFavorite(episode) ? "heart.slash" : "heart")
            }
            .tint(.red)
        }
        .swipeActions(edge: .leading) {
            Button { library.setPlayed(episode, !library.isPlayed(episode)) } label: {
                Label(library.isPlayed(episode) ? "Unplayed" : "Played",
                      systemImage: library.isPlayed(episode) ? "circle" : "checkmark.circle")
            }
            .tint(.green)
        }
    }
}

struct FavoritesView: View {
    @Environment(Library.self) private var library

    var body: some View {
        NavigationStack {
            Group {
                if library.favorites.isEmpty {
                    ContentUnavailableView("No Favorites", systemImage: "heart",
                                           description: Text("Swipe left on an episode to save it here."))
                } else {
                    List {
                        ForEach(library.favorites) { e in
                            NavigationLink { PlayerView(episode: e, podcast: nil) } label: {
                                EpisodeRow(episode: e)
                            }
                        }
                        .onDelete { idx in idx.map { library.favorites[$0] }.forEach(library.toggleFavorite) }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Favorites")
            .miniPlayerInset()
        }
    }
}
