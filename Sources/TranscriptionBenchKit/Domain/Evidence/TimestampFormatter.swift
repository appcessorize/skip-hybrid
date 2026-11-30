import Foundation

/// Presentation only. These functions never mutate stored timing — callers keep
/// full-precision `Double` values and format at the edge.
public enum TimestampFormatter {

    /// Whole seconds, floored. `1.284 → "00:01"`, `5.621 → "00:05"`.
    ///
    /// Floor rather than round: for transcript indexing, "the thing said at
    /// 5.621s is in the 00:05 bucket" is more intuitive than rounding it to
    /// 00:06, which points past the word.
    public static func simple(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }

    /// Milliseconds retained. `1.284391 → "00:01.284"`.
    public static func precise(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--.---" }
        let ms = Int((seconds * 1000).rounded(.down))
        let h = ms / 3_600_000
        let m = (ms % 3_600_000) / 60_000
        let s = (ms % 60_000) / 1000
        let frac = ms % 1000
        return h > 0
            ? String(format: "%d:%02d:%02d.%03d", h, m, s, frac)
            : String(format: "%02d:%02d.%03d", m, s, frac)
    }

    /// SRT wall format with comma decimal separator: `00:00:01,284`.
    public static func srt(_ seconds: Double) -> String {
        let clamped = seconds.isFinite && seconds > 0 ? seconds : 0
        let ms = Int((clamped * 1000).rounded(.down))
        return String(format: "%02d:%02d:%02d,%03d",
                      ms / 3_600_000, (ms % 3_600_000) / 60_000, (ms % 60_000) / 1000, ms % 1000)
    }

    public static func range(_ start: Double, _ end: Double, precise usePrecise: Bool = false) -> String {
        usePrecise
            ? "\(precise(start)) - \(precise(end))"
            : "\(simple(start)) - \(simple(end))"
    }
}
