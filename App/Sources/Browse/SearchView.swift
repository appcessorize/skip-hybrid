import ImageIO
import SwiftUI
import PodcastDirectoryKit

/// Search Podcast Index (debounced, from Podcastappnew); trending shows until
/// you type (from the Jev bench app).
struct SearchView: View {
    @State private var query = ""
    @State private var results: [Podcast] = []
    @State private var trending: [Podcast] = []
    @State private var searching = false
    @State private var error: String?
    @State private var searchTask: Task<Void, Never>?

    private var showingTrending: Bool { query.count < 3 }

    var body: some View {
        NavigationStack {
            Group {
                if searching && (showingTrending ? trending : results).isEmpty {
                    KangarooLoadingView(label: "Searching")
                } else if let error, (showingTrending ? trending : results).isEmpty {
                    ContentUnavailableView("Couldn't reach Podcast Index", systemImage: "wifi.exclamationmark",
                                           description: Text(error))
                } else if !showingTrending && results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        Section(showingTrending ? "Trending" : "Podcasts") {
                            ForEach(showingTrending ? trending : results) { p in
                                NavigationLink(value: p) { PodcastRow(podcast: p) }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Skip")
            .navigationDestination(for: Podcast.self) { EpisodeListView(podcast: $0) }
            .searchable(text: $query, prompt: "Search podcasts")
            .onChange(of: query) { _, q in debounce(q) }
            .onSubmit(of: .search) { searchTask?.cancel(); searchTask = Task { await search(query) } }
            .task { if trending.isEmpty { await loadTrending() } }
            .refreshable { await loadTrending() }
            .miniPlayerInset()
        }
    }

    private func debounce(_ q: String) {
        searchTask?.cancel()
        guard q.count >= 3 else { results = []; return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await search(q) }
        }
    }

    private func search(_ q: String) async {
        searching = true; error = nil
        defer { searching = false }
        do {
            let r = try await podcastIndex.search(q)
            if !Task.isCancelled { results = r }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func loadTrending() async {
        searching = true; error = nil
        defer { searching = false }
        do { trending = try await podcastIndex.trending() }
        catch { self.error = error.localizedDescription }
    }
}

struct PodcastRow: View {
    let podcast: Podcast

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: podcast.artworkURL, size: 64, radius: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(podcast.title).font(.headline).lineLimit(2)
                if let author = podcast.author, !author.isEmpty {
                    Text(author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Podcast artwork. Not AsyncImage: it gives up for good when a list redraws mid-load,
/// and feeds hand out 3000 px JPEGs (some over plain http, which ATS blocks).
struct Artwork: View {
    let url: URL?
    var size: CGFloat
    var radius: CGFloat = 8

    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: radius).fill(.quaternary)
                    .overlay(Image(systemName: "mic.fill").foregroundStyle(.tertiary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        .task(id: url) {
            image = ArtworkCache.cached(url)
            guard image == nil, let url else { return }
            image = await ArtworkCache.load(url, pixels: size * scale)
        }
    }
}

/// Downloads once, shrinks to the size it's drawn at, keeps it in memory.
enum ArtworkCache {
    nonisolated(unsafe) private static let images = NSCache<NSURL, UIImage>()

    static func cached(_ url: URL?) -> UIImage? {
        url.flatMap { images.object(forKey: secure($0) as NSURL) }
    }

    static func load(_ url: URL, pixels: CGFloat) async -> UIImage? {
        let url = secure(url)
        // At least 300 px so the same copy does for the list and the bigger headers.
        let side = max(pixels, 300)
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return nil }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let image = await Task.detached(priority: .userInitiated, operation: { thumbnail(data, side: side) }).value {
                if let cached = images.object(forKey: url as NSURL), cached.size.width >= image.size.width { return cached }
                images.setObject(image, forKey: url as NSURL)
                return image
            }
        }
        return nil
    }

    /// http → https (every big image host serves both, and ATS refuses plain http), and
    /// BBC's resizer asked for 480 px instead of its 3000 px default.
    private static func secure(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        if parts.scheme == "http" { parts.scheme = "https" }
        if parts.host == "ichef.bbci.co.uk" {
            parts.path = parts.path.replacingOccurrences(of: "/ic/3000x3000/", with: "/ic/480x480/")
        }
        return parts.url ?? url
    }

    nonisolated private static func thumbnail(_ data: Data, side: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
