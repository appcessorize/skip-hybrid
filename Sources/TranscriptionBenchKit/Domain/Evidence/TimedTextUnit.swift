import Foundation

/// One piece of timed text, normalised to seconds, with mandatory provenance.
///
/// `timingSource` and `isNativeTiming` are non-optional by design: it must be
/// impossible to construct a timed unit without saying where its timing
/// came from.
public struct TimedTextUnit: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let text: String

    /// Full precision. Never rounded for storage — rounding is presentation only.
    public let startSeconds: Double
    public let endSeconds: Double

    public let granularity: TimingGranularity
    public let timingSource: TimingSource

    /// Denormalised from `timingSource.isNative` so it survives in exported
    /// JSON for readers that do not know the enum.
    public let isNativeTiming: Bool

    public let confidence: Double?

    public init(
        id: UUID = UUID(),
        text: String,
        startSeconds: Double,
        endSeconds: Double,
        granularity: TimingGranularity,
        timingSource: TimingSource,
        confidence: Double? = nil
    ) {
        self.id = id
        self.text = text
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.granularity = granularity
        self.timingSource = timingSource
        self.isNativeTiming = timingSource.isNative
        self.confidence = confidence
    }

    public var durationSeconds: Double { endSeconds - startSeconds }

    /// A unit whose engine supplied no timing. Start and end are zero and
    /// carry no meaning — callers must check `timingSource == .absent` rather
    /// than reading the numbers.
    public static func untimed(text: String, granularity: TimingGranularity) -> TimedTextUnit {
        TimedTextUnit(
            text: text,
            startSeconds: 0,
            endSeconds: 0,
            granularity: granularity,
            timingSource: .absent
        )
    }
}
