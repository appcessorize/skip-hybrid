import Foundation
import Testing
@preconcurrency import AVFoundation
@testable import TranscriptionBenchKit

@Suite struct AudioWindowServiceTests {

    /// Writes `seconds` of a 440 Hz tone and returns its URL.
    func tone(seconds: Double, rate: Double = 44_100) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tone-\(UUID().uuidString).caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames = AVAudioFrameCount(seconds * rate)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        for i in 0..<Int(frames) { buf.floatChannelData![0][i] = sin(Float(i) * 2 * .pi * 440 / Float(rate)) * 0.3 }
        try file.write(from: buf)
        return url
    }

    @Test func extractsExactWindow() throws {
        let src = try tone(seconds: 10)
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("w-\(UUID()).caf")
        let w = try AudioWindowService.extract(from: src, start: 3.5, end: 6, to: dst)
        #expect(w.startSeconds == 3.5)
        #expect(abs(w.durationSeconds - 2.5) < 0.001)
        #expect(abs(try AudioWindowService.duration(of: dst) - 2.5) < 0.001)
    }

    @Test func clampsToReadableAudio() throws {
        let src = try tone(seconds: 4)
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("w-\(UUID()).caf")
        let w = try AudioWindowService.extract(from: src, start: 2, end: 99, to: dst)
        #expect(abs(w.durationSeconds - 2) < 0.001)
    }

    @Test func emptyRangeThrows() throws {
        let src = try tone(seconds: 2)
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("w-\(UUID()).caf")
        #expect(throws: AudioWindowService.Failure.self) {
            try AudioWindowService.extract(from: src, start: 5, end: 8, to: dst)
        }
    }

    @Test func offsetKeepsTimingSource() {
        let s = PresentationSegment(sourceUnitIDs: [], text: "hi", startSeconds: 1, endSeconds: 2,
                                    timingSource: .appleAudioTimeRange)
        let o = s.offset(by: 90)
        #expect(o.startSeconds == 91 && o.endSeconds == 92)
        #expect(o.timingSource == .appleAudioTimeRange && o.id == s.id)
    }
}
