import Foundation
@preconcurrency import AVFoundation
import CoreMedia
#if canImport(Speech)
@preconcurrency import Speech
#endif

/// Apple SpeechAnalyzer + DictationTranscriber.
///
/// Uses the `.timeIndexedLongDictation` preset specifically: it is the preset
/// that enables `audioTimeRange` attributes, which is the entire reason this
/// engine is in the benchmark. See DECISIONS.md.
///
/// Captures BOTH native timing levels and keeps them separate:
///   - per-result `CMTimeRange`        → segments, `.appleResultRange`
///   - per-run `audioTimeRange`        → words,    `.appleAudioTimeRange`
///
/// When a run carries no `audioTimeRange`, its word is recorded with
/// `.absent` rather than being given an invented timestamp.
public struct AppleSpeechEngineAdapter: TranscriptionEngineAdapter {

    public let descriptor = EngineDescriptor(
        engineID: "apple-dictation-transcriber",
        displayName: "Apple Dictation",
        subtitle: "SpeechAnalyzer · timeIndexedLongDictation",
        timingCapabilities: [.segment, .word, .attributedAudioRange],
        inputCapabilities: [.fileTranscription, .streaming],
        modelPackaging: .systemManaged,
        supportedLocales: .systemManagedLocales,
        estimatedMemoryClass: .small
    )

    public init() {}

    // MARK: - Availability

    public func probeAvailability() async -> EngineAvailability {
        #if canImport(Speech)
        guard #available(iOS 26.0, macOS 26.0, *) else {
            return .unsupported(reason: "Requires iOS 26 / macOS 26 or later.")
        }
        let locale = Locale(identifier: "en-US")

        let supported = await DictationTranscriber.supportedLocales
        let isSupported = supported.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
        guard isSupported else {
            return .unsupported(reason: "en-US is not supported by DictationTranscriber on this OS.")
        }

        // installedLocales tells us whether the asset is already on the device.
        // We deliberately do NOT trigger a download.
        let installed = await DictationTranscriber.installedLocales
        let isInstalled = installed.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
        if !isInstalled {
            return .supportedNotInstalled(
                detail: "en-US is supported but its speech asset is not installed. Install it in Settings; this app will not download it.")
        }
        return .available
        #else
        return .unsupported(reason: "Speech framework unavailable on this platform.")
        #endif
    }

    // MARK: - Prepare

    public final class Prepared: PreparedEngine, @unchecked Sendable {
        public let modelIdentity: ModelIdentity
        public let wasColdLoad: Bool
        let locale: Locale
        init(modelIdentity: ModelIdentity, wasColdLoad: Bool, locale: Locale) {
            self.modelIdentity = modelIdentity
            self.wasColdLoad = wasColdLoad
            self.locale = locale
        }
    }

    // Tracks whether this process has already warmed the system engine, so the
    // first run can be reported honestly as a cold load.
    private static let warmed = WarmFlag()
    final class WarmFlag: @unchecked Sendable {
        private var value = false
        private let lock = NSLock()
        func markWarm() -> Bool { lock.lock(); defer { lock.unlock() }; let was = value; value = true; return was }
    }

    public func prepare(configuration: EngineConfigurationSnapshot) async throws -> any PreparedEngine {
        let wasWarm = Self.warmed.markWarm()
        return Prepared(
            modelIdentity: .appleSystemManaged,
            wasColdLoad: !wasWarm,
            locale: Locale(identifier: configuration.localeIdentifier)
        )
    }

    public func release(preparedEngine: any PreparedEngine) async {
        // The system owns the model; nothing for us to free.
    }

    /// Converts a `CMTimeRange` to seconds, or returns nil when the range is
    /// not numeric.
    ///
    /// `CMTime` can be invalid, indefinite or infinite, and `.seconds` then
    /// yields NaN. Apple emitted exactly one such `audioTimeRange` in a
    /// 57-minute episode. A NaN is a fabricated timestamp wearing a native
    /// label: it passes `isNativeTiming`, inflates coverage, and breaks JSON
    /// encoding. Callers must record `.absent` instead.
    static func seconds(of range: CMTimeRange) -> (Double, Double)? {
        #if canImport(Speech)
        guard CMTIME_IS_NUMERIC(range.start), CMTIME_IS_NUMERIC(range.duration) else { return nil }
        let start = range.start.seconds
        let end = CMTimeGetSeconds(CMTimeAdd(range.start, range.duration))
        guard start.isFinite, end.isFinite else { return nil }
        return (start, end)
        #else
        return nil
        #endif
    }

    // MARK: - Transcribe

    public func transcribe(
        request: TranscriptionRequest,
        preparedEngine: any PreparedEngine
    ) async throws -> NativeTranscriptionResult {
        #if canImport(Speech)
        guard #available(iOS 26.0, macOS 26.0, *) else {
            throw BenchmarkFailure(kind: .engineUnavailable, explanation: "Requires iOS 26 / macOS 26.")
        }
        guard let prepared = preparedEngine as? Prepared else {
            throw BenchmarkFailure(kind: .engineInitializationFailed, explanation: "Wrong prepared-engine type.")
        }

        let transcriber = DictationTranscriber(
            locale: prepared.locale,
            preset: .timeIndexedLongDictation
        )
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        // Let the framework tell us what it wants, rather than guessing at a
        // conversion. Falls back to the file's own format.
        let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])

        let prep = AudioPreparationService()
        var analysisURL = request.audioURL
        var converted = false
        if let best {
            let out = try await prep.prepare(
                source: request.audioURL,
                sourceHash: request.audio.contentHash,
                format: best
            )
            analysisURL = out.url
            converted = out.wasConverted
        }
        // The converted copy is only for this pass (10–20 MB per 5-minute window); without
        // this, tmp/ grows by hundreds of MB per episode.
        defer { if converted { try? FileManager.default.removeItem(at: analysisURL) } }

        let audioFile = try AVAudioFile(forReading: analysisURL)

        // Collect results concurrently with analysis; the stream finishes when
        // the analyzer finalises.
        let collector = Task { () -> ([TimedTextUnit], [TimedTextUnit], String) in
            var segments: [TimedTextUnit] = []
            var words: [TimedTextUnit] = []
            var full = ""

            for try await result in transcriber.results {
                let attributed = result.text
                let text = String(attributed.characters)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                full += text

                // Native level 1: the result's own CMTimeRange.
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                if let (s, e) = Self.seconds(of: result.range) {
                    segments.append(TimedTextUnit(
                        text: trimmed,
                        startSeconds: s, endSeconds: e,
                        granularity: .segment,
                        timingSource: .appleResultRange))
                } else {
                    segments.append(.untimed(text: trimmed, granularity: .segment))
                }

                // Native level 2: per-run audioTimeRange, i.e. word timing.
                for run in attributed.runs {
                    let runText = String(attributed[run.range].characters)
                        .trimmingCharacters(in: .whitespaces)
                    guard !runText.isEmpty else { continue }

                    if let tr = run.audioTimeRange, let (s, e) = Self.seconds(of: tr) {
                        words.append(TimedTextUnit(
                            text: runText,
                            startSeconds: s, endSeconds: e,
                            granularity: .word,
                            timingSource: .appleAudioTimeRange
                        ))
                    } else {
                        // No timing supplied. Record the absence — never guess.
                        words.append(.untimed(text: runText, granularity: .word))
                    }
                }
            }
            return (segments, words, full)
        }

        if let last = try await analyzer.analyzeSequence(from: audioFile) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        }

        let (segments, words, full) = try await collector.value

        var metadata: [String: String] = [
            "preset": "timeIndexedLongDictation",
            "locale": prepared.locale.identifier,
            "audioConverted": converted ? "true" : "false",
            "analyzerFormat": best.map { "\(Int($0.sampleRate))Hz/\($0.channelCount)ch" } ?? "source",
            "resultCount": String(segments.count),
        ]
        let untimed = words.filter { $0.timingSource == .absent }.count
        if untimed > 0 { metadata["wordsWithoutTiming"] = String(untimed) }

        return NativeTranscriptionResult(
            text: full.trimmingCharacters(in: .whitespacesAndNewlines),
            segments: segments,
            tokens: words.isEmpty ? nil : words,
            engineMetadata: metadata
        )
        #else
        throw BenchmarkFailure(kind: .engineUnavailable, explanation: "Speech framework unavailable.")
        #endif
    }
}
