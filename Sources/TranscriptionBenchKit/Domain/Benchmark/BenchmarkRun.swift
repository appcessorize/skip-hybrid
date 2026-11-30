import Foundation

/// One engine, one audio source, one configuration. Immutable evidence.
///
/// If processing logic changes, make a new run — never mutate an old one.
public struct BenchmarkRun: Codable, Sendable, Identifiable {
    /// Bumped whenever the persisted shape changes. Present from day one.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let id: UUID
    public let createdAt: Date

    public let audio: AudioIdentity
    public let engine: EngineIdentity
    public let configuration: EngineConfigurationSnapshot
    public let environment: RuntimeEnvironment

    public let rawEvidence: NativeTranscriptionResult
    public let canonicalEvidence: CanonicalTranscriptionEvidence
    public let presentation: PresentationTranscript

    public let metrics: RunMetrics
    public let warnings: [RunWarning]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        audio: AudioIdentity,
        engine: EngineIdentity,
        configuration: EngineConfigurationSnapshot,
        environment: RuntimeEnvironment,
        rawEvidence: NativeTranscriptionResult,
        canonicalEvidence: CanonicalTranscriptionEvidence,
        presentation: PresentationTranscript,
        metrics: RunMetrics,
        warnings: [RunWarning]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.createdAt = createdAt
        self.audio = audio
        self.engine = engine
        self.configuration = configuration
        self.environment = environment
        self.rawEvidence = rawEvidence
        self.canonicalEvidence = canonicalEvidence
        self.presentation = presentation
        self.metrics = metrics
        self.warnings = warnings
    }

    /// A run is only a valid benchmark if the engine supplied real timing.
    /// Text alone does not count — this project measures timestamps.
    public var isValidBenchmark: Bool { canonicalEvidence.hasNativeTiming }

    public var nativeUnitCount: Int { canonicalEvidence.finestNativeUnits.count }
}

public struct ComparisonSession: Codable, Sendable, Identifiable {
    public let id: UUID
    public let audio: AudioIdentity
    public let runIDs: [UUID]
    /// Execution order matters for performance interpretation.
    public let executionOrder: [String]

    public init(id: UUID = UUID(), audio: AudioIdentity, runIDs: [UUID], executionOrder: [String]) {
        self.id = id
        self.audio = audio
        self.runIDs = runIDs
        self.executionOrder = executionOrder
    }
}
