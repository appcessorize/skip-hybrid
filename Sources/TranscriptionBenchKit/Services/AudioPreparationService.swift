import Foundation
@preconcurrency import AVFoundation

/// Converts source audio into a format an engine can consume, without ever
/// touching the original. The original file is evidence.
///
/// Conversions are cached by (source hash + target specification) so the same
/// decode is not paid for three times when comparing three engines.
public actor AudioPreparationService {

    public struct Prepared: Sendable {
        public let url: URL
        public let identity: DerivedAudioIdentity
        public let wasConverted: Bool
        public let elapsedSeconds: Double
    }

    private var cache: [String: URL] = [:]
    private let scratch: URL

    public init(scratch: URL? = nil) {
        self.scratch = scratch ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("TranscriptionBench", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.scratch, withIntermediateDirectories: true)
    }

    /// Rewrites `source` into `format`, or returns it untouched when the file
    /// already matches closely enough to feed the analyzer directly.
    public func prepare(
        source: URL,
        sourceHash: String,
        format: AVAudioFormat
    ) throws -> Prepared {
        let start = Date()
        let derivation = AudioDerivation(
            sampleRate: format.sampleRate,
            channelCount: Int(format.channelCount),
            format: "pcm-analyzer"
        )
        let key = "\(sourceHash)/\(derivation.specification)"

        if let cached = cache[key], FileManager.default.fileExists(atPath: cached.path) {
            return Prepared(
                url: cached,
                identity: DerivedAudioIdentity(sourceHash: sourceHash, derivation: derivation, contentHash: key),
                wasConverted: true,
                elapsedSeconds: 0
            )
        }

        let input = try AVAudioFile(forReading: source)

        // Already the right shape — hand the original straight over.
        if input.processingFormat.sampleRate == format.sampleRate,
           input.processingFormat.channelCount == format.channelCount {
            return Prepared(
                url: source,
                identity: DerivedAudioIdentity(sourceHash: sourceHash, derivation: derivation, contentHash: sourceHash),
                wasConverted: false,
                elapsedSeconds: Date().timeIntervalSince(start)
            )
        }

        let outURL = scratch.appendingPathComponent("\(sourceHash.prefix(16))-\(derivation.specification).caf")
        if FileManager.default.fileExists(atPath: outURL.path) {
            try? FileManager.default.removeItem(at: outURL)
        }

        let output = try AVAudioFile(
            forWriting: outURL,
            settings: format.settings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )

        guard let converter = AVAudioConverter(from: input.processingFormat, to: format) else {
            throw BenchmarkFailure(
                kind: .unsupportedAudio,
                explanation: "Could not build a converter from the source audio to the analyzer's format.",
                technicalDiagnostic: "\(input.processingFormat) -> \(format)"
            )
        }

        let inFrames: AVAudioFrameCount = 16384
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: inFrames) else {
            throw BenchmarkFailure(kind: .audioUnreadable, explanation: "Could not allocate an input buffer.")
        }

        var finished = false
        while !finished {
            let ratio = format.sampleRate / input.processingFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(inFrames) * ratio) + 1024
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outCapacity) else { break }

            var convError: NSError?
            let status = converter.convert(to: outBuf, error: &convError) { _, inStatus in
                do {
                    try input.read(into: inBuf, frameCount: inFrames)
                } catch {
                    inStatus.pointee = .endOfStream
                    return nil
                }
                if inBuf.frameLength == 0 {
                    inStatus.pointee = .endOfStream
                    return nil
                }
                inStatus.pointee = .haveData
                return inBuf
            }

            if let convError {
                throw BenchmarkFailure(
                    kind: .unsupportedAudio,
                    explanation: "Audio conversion failed.",
                    technicalDiagnostic: convError.localizedDescription
                )
            }
            if outBuf.frameLength > 0 { try output.write(from: outBuf) }
            if status == .endOfStream || status == .error { finished = true }
        }

        cache[key] = outURL
        return Prepared(
            url: outURL,
            identity: DerivedAudioIdentity(sourceHash: sourceHash, derivation: derivation, contentHash: key),
            wasConverted: true,
            elapsedSeconds: Date().timeIntervalSince(start)
        )
    }

    public static func identity(for url: URL) throws -> AudioIdentity {
        let hash = try AudioHasher.sha256(ofFileAt: url)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        return AudioIdentity(
            originalFilename: url.lastPathComponent,
            contentHash: hash,
            durationSeconds: duration,
            fileSizeBytes: size ?? 0,
            sourceFormat: url.pathExtension.lowercased(),
            sampleRate: file.processingFormat.sampleRate,
            channelCount: Int(file.processingFormat.channelCount)
        )
    }
}
