import Foundation

public protocol TranscriptGroupingPolicy: Sendable {
    /// Stable identifier recorded in the run so old runs stay reproducible.
    var policyID: String { get }
    func group(evidence: CanonicalTranscriptionEvidence) -> [PresentationSegment]
}

/// Readable subtitle-style chunks of roughly 2–8 seconds.
///
/// FROZEN. Behaviour changes ship as `ReadableSubtitleGroupingPolicyV2`.
/// Editing this in place would make old runs incomparable while looking
/// identical. See AGENTS.md invariant 7.
///
/// Timing comes only from the earliest native start and latest native end of
/// the units in a chunk. Never from character count, word count or speaking rate.
public struct ReadableSubtitleGroupingPolicyV1: TranscriptGroupingPolicy {
    public let policyID = "ReadableSubtitleGroupingPolicyV1"

    public let minSeconds: Double
    public let maxSeconds: Double

    public init(minSeconds: Double = 2.0, maxSeconds: Double = 8.0) {
        self.minSeconds = minSeconds
        self.maxSeconds = maxSeconds
    }

    public func group(evidence: CanonicalTranscriptionEvidence) -> [PresentationSegment] {
        let units = evidence.finestNativeUnits
        guard !units.isEmpty else { return [] }

        var out: [PresentationSegment] = []
        var bucket: [TimedTextUnit] = []

        func flush() {
            guard !bucket.isEmpty else { return }
            // Timing is taken from the evidence, never computed from text.
            let start = bucket.map(\.startSeconds).min() ?? 0
            let end = bucket.map(\.endSeconds).max() ?? start
            let text = bucket.map(\.text).joined(separator: " ")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
            out.append(PresentationSegment(
                sourceUnitIDs: bucket.map(\.id),
                text: text,
                startSeconds: start,
                endSeconds: end,
                timingSource: .derivedGrouping
            ))
            bucket = []
        }

        for unit in units {
            bucket.append(unit)
            let start = bucket.map(\.startSeconds).min() ?? 0
            let span = unit.endSeconds - start

            if span >= maxSeconds {
                flush()
            } else if span >= minSeconds, endsSentence(unit.text) {
                flush()
            }
        }
        flush()
        return out
    }

    private func endsSentence(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return ".!?。！？".contains(last)
    }
}
