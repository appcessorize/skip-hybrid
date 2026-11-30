import Foundation
import CryptoKit

/// Identifies audio by content, never by filename.
///
/// Two files both called `test.m4a` must not be mistaken for the same test
/// input — that would silently corrupt every comparison made against them.
public struct AudioIdentity: Codable, Sendable, Equatable, Identifiable {
    public var id: String { contentHash }

    public let originalFilename: String
    /// Lowercase hex SHA-256 of the file's bytes.
    public let contentHash: String
    public let durationSeconds: Double
    public let fileSizeBytes: Int64
    public let sourceFormat: String
    public let sampleRate: Double?
    public let channelCount: Int?

    public init(
        originalFilename: String,
        contentHash: String,
        durationSeconds: Double,
        fileSizeBytes: Int64,
        sourceFormat: String,
        sampleRate: Double? = nil,
        channelCount: Int? = nil
    ) {
        self.originalFilename = originalFilename
        self.contentHash = contentHash
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.sourceFormat = sourceFormat
        self.sampleRate = sampleRate
        self.channelCount = channelCount
    }

    public var shortHash: String { String(contentHash.prefix(8)) }
}

public enum AudioHasher {
    /// Streams the file so a large episode does not land in memory at once.
    public static func sha256(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// A conversion applied to source audio, recorded so it is always clear what
/// an engine actually heard.
public struct AudioDerivation: Codable, Sendable, Equatable {
    public let sampleRate: Double
    public let channelCount: Int
    public let format: String

    public init(sampleRate: Double, channelCount: Int, format: String) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.format = format
    }

    /// Cache key component: `16000-mono-pcmF32`.
    public var specification: String {
        "\(Int(sampleRate))-\(channelCount == 1 ? "mono" : "ch\(channelCount)")-\(format)"
    }

    public static let whisperPCM = AudioDerivation(sampleRate: 16000, channelCount: 1, format: "pcmF32")
    public static let parakeetPCM = AudioDerivation(sampleRate: 16000, channelCount: 1, format: "pcmF32")
}

public struct DerivedAudioIdentity: Codable, Sendable, Equatable {
    public let sourceHash: String
    public let derivation: AudioDerivation
    public let contentHash: String

    public init(sourceHash: String, derivation: AudioDerivation, contentHash: String) {
        self.sourceHash = sourceHash
        self.derivation = derivation
        self.contentHash = contentHash
    }

    public var cacheKey: String { "\(sourceHash)/\(derivation.specification)" }
}
