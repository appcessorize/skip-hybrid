import Foundation

/// Where a timestamp came from.
///
/// This is the single most important type in the project. Every timed value
/// carries one. A reader must never have to guess whether a number was emitted
/// by a speech engine or manufactured by our own code.
///
/// See the prime invariant in AGENTS.md: we never guess, infer, estimate or
/// interpolate a timestamp. `.absent` is always preferable to a fabrication.
public enum TimingSource: String, Codable, Sendable, CaseIterable {

    // MARK: Native — emitted by the engine

    /// Apple `DictationTranscriber` / `SpeechTranscriber` `audioTimeRange`
    /// attribute on an `AttributedString` run. Word/token level.
    case appleAudioTimeRange

    /// Apple per-result `CMTimeRange` (`SpeechModuleResult.range`). Segment level.
    case appleResultRange

    /// Parakeet TDT token duration prediction, via FluidAudio.
    case parakeetTDTDuration

    /// Ordinary whisper.cpp segment timestamps.
    case whisperSegment

    /// whisper.cpp token-level timestamps.
    case whisperToken

    /// whisper.cpp experimental DTW alignment. NOT equivalent to `.whisperSegment`
    /// and must never silently replace it.
    case whisperDTW

    /// Deterministic fixture timing used by `MockTranscriptionEngine`.
    case mockFixture

    // MARK: Derived — created by us

    /// Created by a grouping policy purely by taking the earliest native start
    /// and the latest native end of the units being grouped.
    ///
    /// This is the ONLY legal way to produce a timestamp we did not receive
    /// from an engine. It must never be computed from character counts, word
    /// counts or speaking rate.
    case derivedGrouping

    // MARK: Absent

    /// The engine returned text but no usable timing for this unit.
    ///
    /// This is not a failure of nerve — it is the correct, required outcome
    /// when timing is unavailable. A run containing `.absent` timing is not a
    /// valid benchmark result.
    case absent

    /// Whether this timing was emitted by the engine itself.
    public var isNative: Bool {
        switch self {
        case .appleAudioTimeRange, .appleResultRange, .parakeetTDTDuration,
             .whisperSegment, .whisperToken, .whisperDTW, .mockFixture:
            return true
        case .derivedGrouping, .absent:
            return false
        }
    }

    /// Human-readable provenance for the Timing tab.
    public var displayName: String {
        switch self {
        case .appleAudioTimeRange: return "Apple audioTimeRange"
        case .appleResultRange:    return "Apple result CMTimeRange"
        case .parakeetTDTDuration: return "Parakeet TDT duration"
        case .whisperSegment:      return "Whisper segment"
        case .whisperToken:        return "Whisper token"
        case .whisperDTW:          return "Whisper DTW alignment"
        case .mockFixture:         return "Mock fixture"
        case .derivedGrouping:     return "Derived by grouping"
        case .absent:              return "No timing supplied"
        }
    }
}

/// The level a timed unit describes. Never infer this by inspecting text.
public enum TimingGranularity: String, Codable, Sendable {
    case segment
    case word
    case token
}
