import Foundation

// MARK: - Layer 1: Native evidence

/// The closest reasonable representation of what an engine actually returned.
///
/// Adapters populate this and nothing above it. Engine-specific objects
/// (C pointers, framework classes) must never appear here — serialise anything
/// useful into `engineMetadata` or `diagnosticPayload` instead.
public struct NativeTranscriptionResult: Codable, Sendable {
    public let text: String

    /// Chunk boundaries the engine actually returned.
    public let segments: [TimedTextUnit]

    /// Word/token timing, when genuinely supplied. `nil` means the engine does
    /// not offer it — NOT that we should manufacture it.
    public let tokens: [TimedTextUnit]?

    /// Free-form engine facts worth keeping (model revision, decoding options).
    public let engineMetadata: [String: String]

    /// Optional serialised engine-specific payload for debugging.
    public let diagnosticPayload: String?

    public init(
        text: String,
        segments: [TimedTextUnit],
        tokens: [TimedTextUnit]? = nil,
        engineMetadata: [String: String] = [:],
        diagnosticPayload: String? = nil
    ) {
        self.text = text
        self.segments = segments
        self.tokens = tokens
        self.engineMetadata = engineMetadata
        self.diagnosticPayload = diagnosticPayload
    }

    /// True when the engine supplied at least one genuinely native timestamp.
    public var hasNativeTiming: Bool {
        segments.contains { $0.isNativeTiming } || (tokens?.contains { $0.isNativeTiming } ?? false)
    }
}

// MARK: - Layer 2: Canonical evidence

/// Native results normalised to a common shape: seconds, text, provenance,
/// confidence, granularity.
///
/// This layer deliberately does NOT standardise segment boundaries,
/// tokenisation or sentence structure. Those differences between engines are
/// the experimental result, not noise to be smoothed away.
public struct CanonicalTranscriptionEvidence: Codable, Sendable {
    public let fullText: String
    public let segments: [TimedTextUnit]
    public let tokens: [TimedTextUnit]
    public let validation: TimestampValidationReport

    public init(
        fullText: String,
        segments: [TimedTextUnit],
        tokens: [TimedTextUnit],
        validation: TimestampValidationReport
    ) {
        self.fullText = fullText
        self.segments = segments
        self.tokens = tokens
        self.validation = validation
    }

    /// The finest-grained native units available, preferring tokens over segments.
    public var finestNativeUnits: [TimedTextUnit] {
        let nativeTokens = tokens.filter(\.isNativeTiming)
        if !nativeTokens.isEmpty { return nativeTokens }
        return segments.filter(\.isNativeTiming)
    }

    public var hasNativeTiming: Bool { !finestNativeUnits.isEmpty }

    /// Distinct provenances present, for display.
    public var timingSources: [TimingSource] {
        var seen: [TimingSource] = []
        for unit in segments + tokens where !seen.contains(unit.timingSource) {
            seen.append(unit.timingSource)
        }
        return seen
    }
}

// MARK: - Layer 3: Presentation

/// A readable chunk derived from canonical evidence.
///
/// `sourceUnitIDs` makes the chain reversible: display segment → canonical
/// units → native evidence → run.
public struct PresentationSegment: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let sourceUnitIDs: [UUID]
    public let text: String
    public let startSeconds: Double
    public let endSeconds: Double
    public let timingSource: TimingSource

    public init(
        id: UUID = UUID(),
        sourceUnitIDs: [UUID],
        text: String,
        startSeconds: Double,
        endSeconds: Double,
        timingSource: TimingSource = .derivedGrouping
    ) {
        self.id = id
        self.sourceUnitIDs = sourceUnitIDs
        self.text = text
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.timingSource = timingSource
    }

    public var durationSeconds: Double { endSeconds - startSeconds }
}

/// The presentation layer plus the identity of the policy that produced it,
/// so an old run stays reproducible after the policy changes.
public struct PresentationTranscript: Codable, Sendable {
    public let segments: [PresentationSegment]
    public let groupingPolicyID: String

    public init(segments: [PresentationSegment], groupingPolicyID: String) {
        self.segments = segments
        self.groupingPolicyID = groupingPolicyID
    }
}
