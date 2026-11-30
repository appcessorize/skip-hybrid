import Foundation
@preconcurrency import AVFoundation

/// Cuts a time window out of a longer audio file so it can be transcribed on
/// its own, and reports EXACTLY where that window starts in the original.
///
/// The cut is made on decoded sample frames, never on byte offsets. A byte
/// offset into an MP3 only maps to a time through an assumed bitrate, which is
/// wrong by seconds on VBR files and on anything with padding. A frame offset
/// divided by the sample rate is exact, so a native timestamp inside the
/// window plus `startSeconds` is still a native timestamp in the episode.
public enum AudioWindowService {

    public struct Window: Sendable {
        /// The extracted audio (16-bit PCM CAF, source sample rate/channels).
        public let url: URL
        /// Exact start of the window in the source, from the first frame index.
        public let startSeconds: Double
        /// Exact length of the extracted audio.
        public let durationSeconds: Double
    }

    public enum Failure: LocalizedError {
        case emptyRange(start: Double, available: Double)
        public var errorDescription: String? {
            switch self {
            case .emptyRange(let s, let a):
                "Window starts at \(Int(s))s but only \(Int(a))s of audio is readable."
            }
        }
    }

    /// Duration of the readable audio in `url`.
    public static func duration(of url: URL) throws -> Double {
        let f = try AVAudioFile(forReading: url)
        return Double(f.length) / f.processingFormat.sampleRate
    }

    /// Extracts `[start, end)` from `source` (clamped to what is readable).
    /// The window's real start is snapped to a frame index and returned.
    public static func extract(
        from source: URL,
        start: Double,
        end: Double,
        to destination: URL
    ) throws -> Window {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let rate = format.sampleRate

        let startFrame = AVAudioFramePosition(max(0, start) * rate)
        let endFrame = min(AVAudioFramePosition(end * rate), input.length)
        guard endFrame > startFrame else {
            throw Failure.emptyRange(start: start, available: Double(input.length) / rate)
        }

        try? FileManager.default.removeItem(at: destination)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = try AVAudioFile(forWriting: destination, settings: settings,
                                     commonFormat: format.commonFormat,
                                     interleaved: format.isInterleaved)

        input.framePosition = startFrame
        let chunk: AVAudioFrameCount = 32_768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw CocoaError(.fileReadUnknown)
        }

        var remaining = endFrame - startFrame
        var written: AVAudioFramePosition = 0
        while remaining > 0 {
            let want = AVAudioFrameCount(min(AVAudioFramePosition(chunk), remaining))
            try input.read(into: buffer, frameCount: want)
            if buffer.frameLength == 0 { break }         // truncated source
            try output.write(from: buffer)
            written += AVAudioFramePosition(buffer.frameLength)
            remaining -= AVAudioFramePosition(buffer.frameLength)
        }

        return Window(url: destination,
                      startSeconds: Double(startFrame) / rate,
                      durationSeconds: Double(written) / rate)
    }
}

extension PresentationSegment {
    /// The same segment moved later by `seconds`. Used to place a window's
    /// sentences on the episode timeline; the offset is the window's exact
    /// frame-derived start, so the timing source is unchanged.
    public func offset(by seconds: Double) -> PresentationSegment {
        PresentationSegment(id: id, sourceUnitIDs: sourceUnitIDs, text: text,
                            startSeconds: startSeconds + seconds,
                            endSeconds: endSeconds + seconds,
                            timingSource: timingSource)
    }
}
