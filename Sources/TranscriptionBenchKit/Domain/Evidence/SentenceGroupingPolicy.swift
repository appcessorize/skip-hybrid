import Foundation

/// Groups native word units into whole sentences.
///
/// This is what you actually want for indexing spoken audio: one timestamp per
/// sentence, not per arbitrary 2–8 second window.
///
/// Added as a separate policy rather than by editing
/// `ReadableSubtitleGroupingPolicyV1`, per AGENTS.md invariant 7 — old runs
/// must stay reproducible.
///
/// Timing rules, unchanged from every other policy here:
///   start = earliest native start of the words in the sentence
///   end   = latest   native end   of the words in the sentence
/// Never from character count, word count or speaking rate.
public struct SentenceGroupingPolicyV1: TranscriptGroupingPolicy {
    public let policyID = "SentenceGroupingPolicyV1"

    /// A sentence longer than this is split at the next word, so a missing full
    /// stop cannot produce a single ten-minute "sentence".
    public let maxSeconds: Double

    public init(maxSeconds: Double = 30.0) {
        self.maxSeconds = maxSeconds
    }

    public func group(evidence: CanonicalTranscriptionEvidence) -> [PresentationSegment] {
        let units = evidence.finestNativeUnits
        guard !units.isEmpty else { return [] }

        var out: [PresentationSegment] = []
        var bucket: [TimedTextUnit] = []

        func flush() {
            guard !bucket.isEmpty else { return }
            let start = bucket.map(\.startSeconds).min() ?? 0
            let end = bucket.map(\.endSeconds).max() ?? start
            let text = bucket.map(\.text)
                .joined(separator: " ")
                .replacingOccurrences(of: " ,", with: ",")
                .replacingOccurrences(of: " .", with: ".")
                .replacingOccurrences(of: " ?", with: "?")
                .replacingOccurrences(of: " !", with: "!")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
            out.append(PresentationSegment(
                sourceUnitIDs: bucket.map(\.id),
                text: text,
                startSeconds: start,
                endSeconds: end,
                timingSource: .derivedGrouping))
            bucket = []
        }

        for unit in units {
            bucket.append(unit)
            let start = bucket.map(\.startSeconds).min() ?? 0
            if terminatesSentence(unit.text) {
                flush()
            } else if unit.endSeconds - start >= maxSeconds {
                flush()   // runaway guard, recorded as an ordinary derived segment
            }
        }
        flush()
        return out
    }

    /// True when the word ends a sentence. Abbreviations like "Mr." would
    /// over-split; that is a known limitation, not a timing error — the
    /// timestamps stay native either way.
    private func terminatesSentence(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let last = t.last else { return false }
        guard ".!?".contains(last) else { return false }
        // Single initials ("J.") are not sentence ends.
        let stripped = t.dropLast()
        if stripped.count <= 1 { return false }
        return true
    }
}
