import Foundation
import CryptoKit

// MARK: - Models

public struct Podcast: Codable, Sendable, Identifiable, Hashable {
    public let id: Int
    public let title: String
    public let author: String?
    public let description: String?
    public let image: String?
    public let artwork: String?
    public let episodeCount: Int?

    public var artworkURL: URL? { URL(string: artwork ?? image ?? "") }
}

public struct Episode: Codable, Sendable, Identifiable, Hashable {
    public let id: Int
    public let title: String
    public let description: String?
    /// The enclosure. Keep it INTACT — its tracking prefixes are what make the
    /// host stitch dynamic ads in. Stripping them yields an ad-free master and
    /// there will be nothing to detect.
    public let enclosureUrl: String
    public let datePublished: Int?
    public let duration: Int?
    public let image: String?
    public let feedImage: String?
    public let feedTitle: String?

    public var url: URL? { URL(string: enclosureUrl) }
    public var artworkURL: URL? { URL(string: image?.isEmpty == false ? image! : (feedImage ?? "")) }
    public var published: Date? { datePublished.map { Date(timeIntervalSince1970: TimeInterval($0)) } }

    /// Feed descriptions arrive as HTML. Strip tags and decode the handful of
    /// entities that actually show up, so the text renders as prose.
    public var plainDescription: String {
        var t = description ?? ""
        t = t.replacingOccurrences(of: "<br>", with: "\n")
             .replacingOccurrences(of: "<br/>", with: "\n")
             .replacingOccurrences(of: "<br />", with: "\n")
             .replacingOccurrences(of: "</p>", with: "\n\n")
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (e, c) in [("&amp;","&"),("&lt;","<"),("&gt;",">"),("&quot;","\""),
                       ("&#39;","'"),("&apos;","'"),("&nbsp;"," "),("&mdash;","—"),("&ndash;","–")] {
            t = t.replacingOccurrences(of: e, with: c)
        }
        while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var durationLabel: String {
        guard let d = duration, d > 0 else { return "—" }
        let h = d / 3600, m = (d % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

struct SearchResponse: Codable { let feeds: [Podcast] }
struct EpisodesResponse: Codable { let items: [Episode] }
struct TrendingResponse: Codable { let feeds: [Podcast] }

// MARK: - Client

/// PodcastIndex.org client.
///
/// Networking lives here, never in TranscriptionBenchKit — the engines must
/// stay provably offline.
public struct PodcastIndexClient: Sendable {

    public enum Failure: LocalizedError {
        case missingCredentials
        case http(Int, String)
        public var errorDescription: String? {
            switch self {
            case .missingCredentials: "PodcastIndex credentials not configured."
            case .http(let c, let b): "PodcastIndex HTTP \(c): \(b.prefix(160))"
            }
        }
    }

    let key: String
    let secret: String
    let base = "https://api.podcastindex.org/api/1.0"

    public init(key: String, secret: String) {
        self.key = key
        self.secret = secret
    }

    private func get(_ endpoint: String) async throws -> Data {
        guard !key.isEmpty, !secret.isEmpty else { throw Failure.missingCredentials }
        let ts = String(Int(Date().timeIntervalSince1970))
        // PodcastIndex signs with SHA-1 over key+secret+timestamp.
        let hash = Insecure.SHA1.hash(data: Data((key + secret + ts).utf8))
            .map { String(format: "%02x", $0) }.joined()

        var req = URLRequest(url: URL(string: base + endpoint)!)
        req.setValue("TranscriptionBench/0.1", forHTTPHeaderField: "User-Agent")
        req.setValue(key, forHTTPHeaderField: "X-Auth-Key")
        req.setValue(ts, forHTTPHeaderField: "X-Auth-Date")
        req.setValue(hash, forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw Failure.http(h.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private func q(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    public func search(_ term: String, max: Int = 30) async throws -> [Podcast] {
        let d = try await get("/search/byterm?q=\(q(term))&max=\(max)")
        return try JSONDecoder().decode(SearchResponse.self, from: d).feeds
    }

    public func episodes(feedID: Int, max: Int = 40) async throws -> [Episode] {
        let d = try await get("/episodes/byfeedid?id=\(feedID)&max=\(max)")
        return try JSONDecoder().decode(EpisodesResponse.self, from: d).items
    }

    public func trending(max: Int = 30) async throws -> [Podcast] {
        let d = try await get("/podcasts/trending?max=\(max)&lang=en")
        return try JSONDecoder().decode(TrendingResponse.self, from: d).feeds
    }
}
