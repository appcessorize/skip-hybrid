import Foundation
import TranscriptionBenchKit

/// One slice of an episode that is transcribed and classified on its own.
///
/// `start..<end` is the span the window OWNS: a sentence belongs to the window
/// its native start falls in, so every sentence is classified exactly once.
/// The audio actually transcribed is padded by `overlap` on both sides so a
/// sentence straddling an edge is heard whole rather than cut mid-word.
public struct EpisodeWindow: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: Int
    public let start: Double
    public let end: Double
    public let overlap: Double

    public var audioStart: Double { max(0, start - overlap) }
    public var audioEnd: Double { end + overlap }
    public var duration: Double { end - start }

    public func contains(_ t: Double) -> Bool { t >= start && t < end }
}

/// The episode's ad picture, built up window by window.
///
/// Windows can finish in any order (playback seeks reprioritise them), so ad
/// blocks are only merged across windows that are contiguous AND both done.
/// Merging across a gap would let the detector's bridging join an ad at the
/// end of window 1 to one at the start of window 5 over audio nobody has
/// classified yet.
public struct AdTimeline: Codable, Sendable {

    public private(set) var windows: [EpisodeWindow]
    public private(set) var verdicts: [Int: [SentenceVerdict]] = [:]

    public init(windows: [EpisodeWindow]) { self.windows = windows }

    /// First window short so the pre-roll is checked quickly, the rest larger
    /// so a long episode is a handful of transcriptions, not dozens. A tail
    /// shorter than a minute is folded into the window before it.
    public static func plan(duration: Double, first: Double = 90,
                            size: Double = 300, overlap: Double = 15) -> [EpisodeWindow] {
        guard duration > 0 else { return [] }
        var bounds: [Double] = [0, min(first, duration)]
        while bounds.last! < duration {
            bounds.append(min(bounds.last! + size, duration))
        }
        if bounds.count > 2, bounds[bounds.count - 1] - bounds[bounds.count - 2] < 60 {
            bounds.remove(at: bounds.count - 2)
        }
        return zip(bounds, bounds.dropFirst()).enumerated().map { i, pair in
            EpisodeWindow(id: i, start: pair.0, end: pair.1, overlap: overlap)
        }
    }

    /// Replaces the plan once the real duration is known, keeping work done on
    /// windows whose bounds did not change (window 0 always survives).
    public mutating func replan(duration: Double) {
        let next = Self.plan(duration: duration,
                             first: windows.first?.duration ?? 90,
                             overlap: windows.first?.overlap ?? 15)
        let kept = verdicts.filter { id, _ in
            windows.first { $0.id == id } == next.first { $0.id == id }
        }
        windows = next
        verdicts = kept
    }

    /// The sentences a window is responsible for, out of everything its padded
    /// audio produced (already on the episode timeline).
    public static func owned(_ segments: [PresentationSegment],
                             by window: EpisodeWindow) -> [PresentationSegment] {
        segments.filter { window.contains($0.startSeconds) }
    }

    public mutating func record(window id: Int, verdicts v: [SentenceVerdict]) {
        verdicts[id] = v.sorted { $0.startSeconds < $1.startSeconds }
    }

    public func isDone(_ id: Int) -> Bool { verdicts[id] != nil }

    public var doneCount: Int { verdicts.count }

    /// Window containing time `t` (the last one if `t` is past the end).
    public func window(at t: Double) -> EpisodeWindow? {
        windows.first { $0.contains(t) } ?? (t >= (windows.last?.end ?? 0) ? windows.last : nil)
    }

    /// Windows not yet done, in the order they should be processed: the one
    /// under the playhead, then forward from it, then whatever is behind.
    public func pending(from playhead: Double) -> [EpisodeWindow] {
        let todo = windows.filter { !isDone($0.id) }
        let here = window(at: playhead)?.id ?? 0
        return todo.filter { $0.id >= here } + todo.filter { $0.id < here }
    }

    /// All ad blocks so far, merged within each contiguous run of done windows.
    public func blocks(using detector: AdDetector) -> [AdSegment] {
        var out: [AdSegment] = []
        var run: [SentenceVerdict] = []
        for w in windows {
            if let v = verdicts[w.id] {
                run += v
            } else if !run.isEmpty {
                out += detector.blocks(from: run); run = []
            }
        }
        if !run.isEmpty { out += detector.blocks(from: run) }
        return out.sorted { $0.startSeconds < $1.startSeconds }
    }

    /// Seconds of the episode whose windows are done.
    public var coveredSeconds: Double {
        windows.filter { isDone($0.id) }.reduce(0) { $0 + $1.duration }
    }
}
