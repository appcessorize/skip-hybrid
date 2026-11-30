import Foundation

/// A problem found in timing evidence. Preserved in the run artifact — these
/// are not transient toast messages.
public struct RunWarning: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let code: String
    public let message: String

    public init(id: UUID = UUID(), code: String, message: String) {
        self.id = id
        self.code = code
        self.message = message
    }
}

public struct TimestampValidationReport: Codable, Sendable, Equatable {
    public let checkedUnitCount: Int
    public let nativeUnitCount: Int
    public let warnings: [RunWarning]

    public init(checkedUnitCount: Int, nativeUnitCount: Int, warnings: [RunWarning]) {
        self.checkedUnitCount = checkedUnitCount
        self.nativeUnitCount = nativeUnitCount
        self.warnings = warnings
    }

    public var isValid: Bool { warnings.isEmpty }
}

/// Validates timing evidence without ever repairing it.
///
/// Malformed native data is preserved exactly as the engine produced it and
/// reported as a warning. Silently sorting or clamping engine output would
/// destroy the very evidence this project exists to collect.
public enum TimestampInvariants {

    public static func validate(
        segments: [TimedTextUnit],
        tokens: [TimedTextUnit],
        audioDurationSeconds: Double?
    ) -> TimestampValidationReport {
        var warnings: [RunWarning] = []
        let all = segments + tokens

        for unit in all where unit.timingSource != .absent {
            if !unit.startSeconds.isFinite || !unit.endSeconds.isFinite {
                warnings.append(RunWarning(
                    code: "timing.nonFinite",
                    message: "Non-finite timestamp on \"\(unit.text.prefix(40))\"."))
                continue
            }
            if unit.startSeconds < 0 {
                warnings.append(RunWarning(
                    code: "timing.negativeStart",
                    message: "Negative start \(unit.startSeconds)s on \"\(unit.text.prefix(40))\"."))
            }
            if unit.endSeconds < unit.startSeconds {
                warnings.append(RunWarning(
                    code: "timing.endBeforeStart",
                    message: "End \(unit.endSeconds)s precedes start \(unit.startSeconds)s on \"\(unit.text.prefix(40))\"."))
            }
            if let duration = audioDurationSeconds, unit.endSeconds > duration + 1.0 {
                warnings.append(RunWarning(
                    code: "timing.beyondAudio",
                    message: "End \(unit.endSeconds)s exceeds audio duration \(duration)s."))
            }
        }

        let absentCount = all.filter { $0.timingSource == .absent }.count
        if absentCount > 0 {
            warnings.append(RunWarning(
                code: "timing.absent",
                message: "\(absentCount) unit(s) carry no engine timing. This run is not a valid benchmark result."))
        }

        warnings.append(contentsOf: monotonicityWarnings(segments, label: "segment"))
        warnings.append(contentsOf: monotonicityWarnings(tokens, label: "token"))

        return TimestampValidationReport(
            checkedUnitCount: all.count,
            nativeUnitCount: all.filter(\.isNativeTiming).count,
            warnings: warnings
        )
    }

    /// Reports non-monotonic native output. Does not reorder it.
    private static func monotonicityWarnings(_ units: [TimedTextUnit], label: String) -> [RunWarning] {
        let timed = units.filter { $0.timingSource != .absent }
        guard timed.count > 1 else { return [] }
        var warnings: [RunWarning] = []
        for (a, b) in zip(timed, timed.dropFirst()) where b.startSeconds < a.startSeconds {
            warnings.append(RunWarning(
                code: "timing.nonMonotonic",
                message: "Native \(label) timing is non-monotonic: \(a.startSeconds)s then \(b.startSeconds)s. Evidence preserved unsorted."))
            break
        }
        return warnings
    }
}
