import Foundation

/// Structured domain failures. Framework error strings belong in
/// `technicalDiagnostic`, never in the primary UI.
public enum BenchmarkFailureKind: String, Codable, Sendable {
    case audioUnreadable
    case unsupportedAudio
    case engineUnavailable
    case modelMissing
    case modelIntegrityFailure
    case engineInitializationFailed
    case transcriptionFailed
    /// Text succeeded but the engine supplied no usable timing.
    /// This project exists to measure timing, so this is a failed benchmark.
    case timingUnavailable
    case exportFailed
    case cancelled
}

public struct BenchmarkFailure: Codable, Sendable, Error, Equatable {
    public let kind: BenchmarkFailureKind
    public let explanation: String
    public let technicalDiagnostic: String?
    public let suggestedRecovery: String?

    public init(
        kind: BenchmarkFailureKind,
        explanation: String,
        technicalDiagnostic: String? = nil,
        suggestedRecovery: String? = nil
    ) {
        self.kind = kind
        self.explanation = explanation
        self.technicalDiagnostic = technicalDiagnostic
        self.suggestedRecovery = suggestedRecovery
    }

    public static func timingUnavailable(engine: String) -> BenchmarkFailure {
        BenchmarkFailure(
            kind: .timingUnavailable,
            explanation: "\(engine) produced text but no timing evidence. This is not a valid benchmark result.",
            technicalDiagnostic: "No timed unit carried a native TimingSource.",
            suggestedRecovery: "Check the engine's timing options are enabled. Do not substitute estimated timestamps."
        )
    }
}

/// Explicit execution state, rather than a scatter of booleans.
public enum BenchmarkExecutionState: Sendable, Equatable {
    case idle
    case validating
    case preparingAudio
    case preparingEngine
    case transcribing
    case normalizing
    case saving
    case completed(UUID)
    case failed(BenchmarkFailure)
    case cancelled

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        default: return false
        }
    }

    public var isRunning: Bool { !isTerminal && self != .idle }

    public var progressLabel: String {
        switch self {
        case .idle:            return "Idle"
        case .validating:      return "Validating"
        case .preparingAudio:  return "Preparing audio"
        case .preparingEngine: return "Loading model"
        case .transcribing:    return "Transcribing"
        case .normalizing:     return "Normalising evidence"
        case .saving:          return "Saving"
        case .completed:       return "Completed"
        case .failed:          return "Failed"
        case .cancelled:       return "Cancelled"
        }
    }
}
