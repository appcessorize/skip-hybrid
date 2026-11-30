import Foundation
import TranscriptionBenchKit

/// A span of audio judged to be a paid advertisement.
///
/// The timing here is NOT produced by the classifier. `startSeconds` is the
/// native start of the first sentence in the block and `endSeconds` the native
/// end of the last — both ultimately Apple `audioTimeRange` values.
///
/// This is structural, not a convention: the Jev API returns `{noul: 0.0–1.0}`
/// and has no way to express a timestamp even if asked. A classifier decides
/// WHAT a section is; the transcription engine decides WHEN it happened.
public struct AdSegment: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let startSeconds: Double
    public let endSeconds: Double
    public let text: String

    /// Mean Noul probability across the sentences in this block.
    public let confidence: Double
    /// Which presentation segments were merged to form it.
    public let sourceSegmentIDs: [UUID]
    /// Where the *timing* came from. Always a native source, never the model.
    public let timingSource: TimingSource

    public init(
        id: UUID = UUID(),
        startSeconds: Double,
        endSeconds: Double,
        text: String,
        confidence: Double,
        sourceSegmentIDs: [UUID],
        timingSource: TimingSource = .appleAudioTimeRange
    ) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.text = text
        self.confidence = confidence
        self.sourceSegmentIDs = sourceSegmentIDs
        self.timingSource = timingSource
    }

    public var durationSeconds: Double { endSeconds - startSeconds }
}

/// One sentence with its verdict, kept so a block can be inspected.
public struct SentenceVerdict: Codable, Sendable, Identifiable {
    public let id: UUID
    public let startSeconds: Double
    public let endSeconds: Double
    public let text: String
    public let noul: Double
    /// Which model judged this sentence (for example the on-device model or a
    /// cloud model name). Nil in analyses saved before this was recorded.
    public let source: String?
    public var isAd: Bool { noul >= 0.5 }

    public init(id: UUID, startSeconds: Double, endSeconds: Double, text: String, noul: Double,
                source: String? = nil) {
        self.source = source
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.text = text
        self.noul = noul
    }
}

public struct AdDetectionResult: Codable, Sendable {
    public let ads: [AdSegment]
    public let verdicts: [SentenceVerdict]
    public let elapsedSeconds: Double
    public let apiCalls: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let threshold: Double
    public let model: String

    public var totalAdSeconds: Double { ads.reduce(0) { $0 + $1.durationSeconds } }

    public init(ads: [AdSegment], verdicts: [SentenceVerdict], elapsedSeconds: Double,
                apiCalls: Int, inputTokens: Int, outputTokens: Int,
                threshold: Double, model: String) {
        self.ads = ads
        self.verdicts = verdicts
        self.elapsedSeconds = elapsedSeconds
        self.apiCalls = apiCalls
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.threshold = threshold
        self.model = model
    }
}
