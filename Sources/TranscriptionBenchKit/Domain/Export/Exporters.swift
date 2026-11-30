import Foundation

/// SRT from presentation segments, at millisecond precision.
///
/// SRT is derived output. It must never become the source of truth for timing —
/// the canonical evidence is.
public enum SRTExporter {
    public static func srt(from run: BenchmarkRun) -> String {
        srt(segments: run.presentation.segments)
    }

    public static func srt(segments: [PresentationSegment]) -> String {
        segments.enumerated().map { i, s in
            """
            \(i + 1)
            \(TimestampFormatter.srt(s.startSeconds)) --> \(TimestampFormatter.srt(s.endSeconds))
            \(s.text)
            """
        }.joined(separator: "\n\n") + "\n"
    }
}

/// Plain text with a leading timestamp per sentence.
public enum TextExporter {
    public static func text(from run: BenchmarkRun, precise: Bool = false) -> String {
        run.presentation.segments.map { s in
            "\(TimestampFormatter.range(s.startSeconds, s.endSeconds, precise: precise))\n\(s.text)"
        }.joined(separator: "\n\n") + "\n"
    }
}

/// The authoritative export: identity, configuration, environment, all three
/// evidence layers, metrics and warnings. Never just the pretty transcript.
public enum JSONExporter {
    public static func data(from run: BenchmarkRun) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(run)
    }
}
