import Foundation
@preconcurrency import AVFoundation
import Observation
import TranscriptionBenchKit
import AdDetectionKit

struct AudioChoice: Identifiable, Hashable {
    let id: String
    let displayName: String
    let url: URL
    let note: String
}

@MainActor
@Observable
final class BenchViewModel {
    var state: BenchmarkExecutionState = .idle
    var run: BenchmarkRun?
    var failure: BenchmarkFailure?
    var availability: EngineAvailability?
    var log: [String] = []

    /// Which presentation segment is currently sounding, for highlighting.
    var playingSegmentID: UUID?

    let audioChoices: [AudioChoice]
    var selected: AudioChoice

    private let coordinator = BenchmarkCoordinator()
    private let adapter = AppleSpeechEngineAdapter()
    private var player: AVPlayer?
    private var stopObserver: Any?

    init() {
        let wanted: [(String, String, String)] = [
            ("fixture-20s",  "fixture-20s.mp3",  "20s clip · fast dev loop"),
            ("upfirst-npr",  "upfirst-npr.mp3",  "15:38 · NPR, sponsor read + mid-roll"),
            ("crimejunkie-ads", "crimejunkie-ads.mp3", "57:05 · WITH dynamically inserted ads"),
        ]
        audioChoices = wanted.compactMap { base, name, note in
            Bundle.skip.url(forResource: base, withExtension: "mp3").map {
                AudioChoice(id: base, displayName: name, url: $0, note: note)
            }
        }
        selected = audioChoices.first ?? AudioChoice(
            id: "none", displayName: "No audio bundled",
            url: URL(fileURLWithPath: "/dev/null"), note: "")
    }

    var engineName: String { adapter.descriptor.displayName }
    var engineSubtitle: String { adapter.descriptor.subtitle }

    func probe() async { availability = await adapter.probeAvailability() }

    func transcribe() async {
        run = nil; failure = nil; log = []
        add("run started · \(selected.displayName)")

        let result = await coordinator.run(audioURL: selected.url, adapter: adapter) { [weak self] s in
            Task { @MainActor in
                self?.state = s
                self?.add("stage=\(s.progressLabel.lowercased())")
            }
        }

        switch result {
        case .success(let r):
            run = r
            state = .completed(r.id)
            report(r)
            save(r)
        case .failure(let f):
            failure = f
            state = .failed(f)
            add("FAILED \(f.kind.rawValue): \(f.explanation)")
        }
    }

    // MARK: - Ad detection

    /// Off switch for ad back-extension. On = catch the ad lead-in at the cost
    /// of ~3s more content wrongly skipped per episode.
    var backExtendEnabled = true

    var adResult: AdDetectionResult?
    var adError: String?
    var adProgress: String?

    func detectAds() async {
        guard let run else { return }
        adResult = nil; adError = nil
        adProgress = "contacting Jev…"
        add("ad detection started · \(run.presentation.segments.count) sentences")

        let detector = AdDetector(
            client: JevClient(apiKey: Secrets.typesafeAPIKey),
            backExtension: backExtendEnabled ? .conservative : nil)

        do {
            let r = try await detector.detect(segments: run.presentation.segments) { [weak self] done, total in
                Task { @MainActor in self?.adProgress = "batch \(done)/\(total)" }
            }
            adResult = r
            adProgress = nil
            reportAds(r, file: run.audio.originalFilename)
        } catch {
            adError = error.localizedDescription
            adProgress = nil
            add("ad detection FAILED: \(error.localizedDescription)")
        }
    }

    private func reportAds(_ r: AdDetectionResult, file: String) {
        let summary: [String: Any] = [
            "file": file,
            "sentences": r.verdicts.count,
            "adBlocks": r.ads.count,
            "totalAdSeconds": r.totalAdSeconds,
            "elapsedSeconds": r.elapsedSeconds,
            "apiCalls": r.apiCalls,
            "inputTokens": r.inputTokens,
            "outputTokens": r.outputTokens,
            "model": r.model,
            "threshold": r.threshold,
            // Timings only — no transcript text leaves the device in logs.
            "blocks": r.ads.map { ["s": $0.startSeconds, "e": $0.endSeconds,
                                   "dur": $0.durationSeconds, "conf": $0.confidence] },
            "noulHistogram": Dictionary(grouping: r.verdicts) {
                String(format: "%.1f", ($0.noul * 10).rounded(.down) / 10)
            }.mapValues(\.count),
        ]
        if let d = try? JSONSerialization.data(withJSONObject: summary),
           let s = String(data: d, encoding: .utf8) {
            print("[AdReport] \(s)")
        }
        add("ads: \(r.ads.count) blocks, \(Int(r.totalAdSeconds))s total, \(r.apiCalls) calls, \(r.inputTokens) in-tokens")
    }

    // MARK: - Getting evidence off the device

    /// Compact, machine-readable summary on stdout. Deliberately excludes the
    /// transcript text — timing statistics only.
    private func report(_ r: BenchmarkRun) {
        let words = r.canonicalEvidence.tokens.filter(\.isNativeTiming)
        let untimed = r.canonicalEvidence.tokens.filter { $0.timingSource == .absent }.count
        let gaps = zip(words, words.dropFirst()).map { $1.startSeconds - $0.endSeconds }
        let summary: [String: Any] = [
            "file": r.audio.originalFilename,
            "audioSeconds": r.audio.durationSeconds,
            "audioHash": r.audio.shortHash,
            "engine": r.engine.engineID,
            "nativeWords": words.count,
            "nativeSegments": r.canonicalEvidence.segments.count,
            "wordsWithoutTiming": untimed,
            "sentences": r.presentation.segments.count,
            "groupingPolicy": r.presentation.groupingPolicyID,
            "inferenceSeconds": r.metrics.inferenceSeconds,
            "modelLoadSeconds": r.metrics.enginePreparationSeconds,
            "audioPrepSeconds": r.metrics.audioPreparationSeconds,
            "totalWallSeconds": r.metrics.totalWallSeconds,
            "rtfx": r.metrics.realtimeFactor,
            "coldLoad": r.metrics.wasColdLoad,
            "device": r.environment.deviceModel,
            "os": r.environment.osVersion,
            "timingSources": r.canonicalEvidence.timingSources.map(\.rawValue),
            "warnings": r.warnings.map(\.code),
            "firstWordStart": words.first?.startSeconds ?? -1,
            "lastWordEnd": words.last?.endSeconds ?? -1,
            "medianWordGap": gaps.isEmpty ? 0 : gaps.sorted()[gaps.count/2],
            "sentenceDurations": r.presentation.segments.prefix(12).map {
                ["s": $0.startSeconds, "e": $0.endSeconds, "words": $0.sourceUnitIDs.count]
            },
        ]
        if let d = try? JSONSerialization.data(withJSONObject: summary),
           let s = String(data: d, encoding: .utf8) {
            print("[BenchReport] \(s)")
        }
        add("done · \(words.count) timed words, \(r.presentation.segments.count) sentences, \(String(format: "%.1f×", r.metrics.realtimeFactor)) realtime")
    }

    /// Full run artifact into Documents, retrievable over the cable.
    private func save(_ r: BenchmarkRun) {
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Runs/\(r.id.uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try enc.encode(r).write(to: dir.appendingPathComponent("run.json"))
            try SRTExporter.srt(from: r).write(
                to: dir.appendingPathComponent("transcript.srt"), atomically: true, encoding: .utf8)
            add("saved run.json to Documents/Runs/\(r.id.uuidString.prefix(8))")
        } catch {
            add("save failed: \(error.localizedDescription)")
        }
    }

    private func add(_ s: String) { log.append(s); print("[Bench] \(s)") }

    // MARK: - Section playback

    /// Plays exactly one segment: seeks to its unrounded start and stops at its
    /// unrounded end. This is how you check a boundary is really where the
    /// engine says it is.
    func playSegment(id: UUID, from start: Double, to end: Double) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let p = AVPlayer(url: selected.url)
        player = p
        playingSegmentID = id

        let endTime = CMTime(seconds: end, preferredTimescale: 1000)
        stopObserver = p.addBoundaryTimeObserver(
            forTimes: [NSValue(time: endTime)], queue: .main
        ) { [weak self] in
            self?.stop()
        }

        p.seek(to: CMTime(seconds: start, preferredTimescale: 1000),
               toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            p.play()
        }
    }

    func stop() {
        if let o = stopObserver { player?.removeTimeObserver(o); stopObserver = nil }
        player?.pause()
        player = nil
        playingSegmentID = nil
    }
}
