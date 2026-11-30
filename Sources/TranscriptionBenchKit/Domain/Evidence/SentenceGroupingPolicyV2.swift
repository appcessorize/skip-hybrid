import Foundation

/// Sentence grouping using silence boundaries plus punctuation.
///
/// ## Why V2 exists
///
/// `SentenceGroupingPolicyV1` split on punctuation alone. Measured against a
/// real Apple run (upfirst-npr, 2,811 words), that produced only 46 breaks —
/// about 61 words per "sentence" — so the 30-second runaway guard did nearly
/// all the splitting and every sentence came out ~30.0s long. The timestamps
/// were native and correct; the *grouping* was meaningless.
///
/// Apple's `.timeIndexedLongDictation` emits punctuation only sparsely, so it
/// cannot carry sentence segmentation on its own.
///
/// ## What this uses instead
///
/// The gap between one word's native end and the next word's native start.
/// That gap is measured timing, not an inference — we are reading the
/// engine's own numbers, not estimating from text. Measured distribution on
/// the same run:
///
///     p50 0.000s   p95 0.210s   p99 0.510s   max 11.70s
///     gap >= 0.15s -> 181 breaks -> 15.4 words/sentence
///     gap >= 0.25s -> 118 breaks -> 23.6 words/sentence
///
/// 0.15s lands on natural English sentence length, so that is the default.
///
/// V1 is left untouched so runs made with it stay reproducible.
public struct SentenceGroupingPolicyV2: TranscriptGroupingPolicy {
    public var policyID: String { "SentenceGroupingPolicyV2(gap:\(silenceThreshold))" }

    /// Inter-word silence that marks a sentence boundary, in seconds.
    public let silenceThreshold: Double
    /// Never emit a sentence shorter than this; avoids splitting on a stutter.
    public let minSeconds: Double
    /// Runaway guard for continuous speech with no pause and no punctuation.
    public let maxSeconds: Double

    public init(silenceThreshold: Double = 0.15, minSeconds: Double = 1.0, maxSeconds: Double = 20.0) {
        self.silenceThreshold = silenceThreshold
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
            out.append(PresentationSegment(
                sourceUnitIDs: bucket.map(\.id),
                text: join(bucket.map(\.text)),
                startSeconds: start,
                endSeconds: end,
                timingSource: .derivedGrouping))
            bucket = []
        }

        for (i, unit) in units.enumerated() {
            bucket.append(unit)

            let start = bucket.map(\.startSeconds).min() ?? 0
            let span = unit.endSeconds - start

            // Gap to the NEXT word, measured from native timestamps.
            let gapAhead: Double = {
                guard i + 1 < units.count else { return .infinity }
                return units[i + 1].startSeconds - unit.endSeconds
            }()

            let punctuated = endsSentence(unit.text)
            let paused = gapAhead >= silenceThreshold

            if span >= maxSeconds {
                flush()
            } else if (punctuated || paused) && span >= minSeconds {
                flush()
            }
        }
        flush()
        return out
    }

    private func endsSentence(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let last = t.last, ".!?".contains(last) else { return false }
        return t.dropLast().count > 1
    }

    private func join(_ parts: [String]) -> String {
        parts.joined(separator: " ")
            .replacingOccurrences(of: " ,", with: ",")
            .replacingOccurrences(of: " .", with: ".")
            .replacingOccurrences(of: " ?", with: "?")
            .replacingOccurrences(of: " !", with: "!")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
