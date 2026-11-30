import Foundation
import Observation
@preconcurrency import AVFoundation
import TranscriptionBenchKit
import AdDetectionKit
import PodcastDirectoryKit

/// Finds the ads in one episode while it is being listened to.
///
///     download (one stream) ──► first 90 s from the partial file ──► hybrid detector
///                         └──► full file ──► 5-minute windows from the playhead ──► hybrid detector
///
/// Every window is cut on exact sample frames (`AudioWindowService`) and
/// transcribed on device by the same Apple adapter the Lab benchmarks, so ad
/// boundaries are native word timings. The models only say which sentences are
/// ads: Apple's on-device model screens every sentence, and Gemini (through
/// Firebase AI Logic) confirms the ones it flags. See `HybridClassifier`.
@MainActor
@Observable
final class SkipEngine {

    enum Phase: Equatable {
        case idle
        case downloading
        case analysing
        case done
        case failed(String)
    }

    private(set) var episodeID: Int?
    private(set) var phase: Phase = .idle
    private(set) var downloadedBytes: Int64 = 0
    private(set) var totalBytes: Int64?
    private(set) var localURL: URL?
    private(set) var timeline: AdTimeline?
    private(set) var ads: [AdSegment] = []
    private(set) var activeWindow: Int?
    /// Window 0 classified, or given up on: playback may start.
    private(set) var firstWindowSettled = false
    /// Why ad detection is not running, in words a listener understands.
    private(set) var note: String?

    /// Fed by the player so the next window processed is the one being heard.
    var playhead: Double = 0

    /// Called once per episode, when the opening window has been checked (or
    /// `playNow()` was tapped) and there is something to play: the finished
    /// file, or the download in progress once a few minutes have arrived.
    var onPlayable: ((AVURLAsset) -> Void)?

    /// Serves the player from the download while it is still running.
    private var loader: ProgressiveLoader?
    /// Bytes needed before playing from a download in progress (about 3 minutes).
    private var streamFloor: Int64 = .max

    private var task: Task<Void, Never>?
    private var prefixTask: Task<Void, Never>?
    private var playableSent = false
    private var forced = false
    private let coordinator = BenchmarkCoordinator()

    var downloadFraction: Double? {
        guard let t = totalBytes, t > 0 else { return nil }
        return min(1, Double(downloadedBytes) / Double(t))
    }

    var checkedSeconds: Double { timeline?.coveredSeconds ?? 0 }
    var totalSeconds: Double { timeline?.windows.last?.end ?? 0 }
    var adSeconds: Double { ads.reduce(0) { $0 + $1.durationSeconds } }

    /// Sentences settled on the iPhone, and sentences Gemini was asked about.
    var sentenceCounts: (onDevice: Int, cloud: Int) {
        var device = 0, cloud = 0
        let all: [SentenceVerdict] = timeline.map { Array($0.verdicts.values.joined()) } ?? []
        for v in all {
            if v.source == ModelSource.onDevice { device += 1 } else if v.source != nil { cloud += 1 }
        }
        return (device, cloud)
    }

    func ad(at t: Double) -> AdSegment? {
        ads.first { t >= $0.startSeconds && t < $0.endSeconds }
    }

    // MARK: Lifecycle

    func start(_ episode: Episode) {
        guard episode.id != episodeID else { return }
        stop()
        episodeID = episode.id
        guard let url = episode.url else {
            phase = .failed("This episode has no audio file.")
            return
        }
        phase = .downloading
        timeline = AdTimeline(windows: AdTimeline.plan(duration: Double(episode.duration ?? 3600)))
        task = Task { await run(episode: episode, remote: url) }
    }

    func stop() {
        task?.cancel(); task = nil
        prefixTask?.cancel(); prefixTask = nil
        episodeID = nil
        phase = .idle
        downloadedBytes = 0; totalBytes = nil
        localURL = nil; timeline = nil; ads = []
        activeWindow = nil; firstWindowSettled = false; note = nil
        playhead = 0; playableSent = false; forced = false
        loader?.fail(); loader = nil; streamFloor = .max
    }

    /// Start listening without waiting for the opening window.
    func playNow() {
        forced = true
        sendPlayableIfReady()
    }

    // MARK: Pipeline

    private func run(episode: Episode, remote: URL) async {
        let file = Self.cacheURL(for: episode, remote: remote)

        if FileManager.default.fileExists(atPath: file.path) {
            await useDownloaded(file, episode: episode)
            return
        }

        let downloader = EpisodeDownloader(destination: file)
        var prefixAt: Int64 = 0
        let began = Date()
        for await event in downloader.start(remote) {
            if Task.isCancelled { downloader.cancel(); return }
            switch event {
            case .progress(let bytes, let total):
                downloadedBytes = bytes
                totalBytes = total
                if prefixAt == 0 { prefixAt = id3TagSize(of: downloader.partialURL) + 2_600_000 }
                // MP3 plays from its first bytes, so it can be heard while the
                // rest arrives. Other formats wait for the whole file.
                if loader == nil, let total, total > 0, file.pathExtension == "mp3" {
                    loader = ProgressiveLoader(files: [downloader.partialURL, file], total: total,
                                               pathExtension: file.pathExtension)
                    streamFloor = id3TagSize(of: downloader.partialURL) + 3_000_000
                }
                loader?.update(available: bytes)
                // A slow opening check does not hold a slow download hostage.
                if !firstWindowSettled, Date().timeIntervalSince(began) > 40 { firstWindowSettled = true }
                sendPlayableIfReady()
                if bytes >= prefixAt, prefixTask == nil, !firstWindowSettled {
                    prefixAt = bytes + 1_500_000          // next attempt if this one is too short
                    startPrefixAnalysis(from: downloader.partialURL, bytes: bytes)
                }
            case .finished(let url):
                loader?.update(available: .max)
                await useDownloaded(url, episode: episode)
                return
            case .failed(let message):
                loader?.fail()
                phase = .failed("Download failed: \(message)")
                return
            }
        }
    }

    /// The opening window, from the bytes downloaded so far. An MP3 prefix
    /// decodes from time zero exactly like the whole file does, so its
    /// timings need no adjustment. Formats that cannot be read from a prefix
    /// simply wait for the full download.
    private func startPrefixAnalysis(from partial: URL, bytes: Int64) {
        guard let timeline, let window = timeline.windows.first else { return }
        prefixTask = Task {
            defer { prefixTask = nil }
            let prefix = FileManager.default.temporaryDirectory
                .appendingPathComponent("skip-prefix-\(UUID().uuidString).\(partial.deletingPathExtension().pathExtension)")
            defer { try? FileManager.default.removeItem(at: prefix) }
            do { try await SpeechAssets.ensureInstalled() } catch {
                note = error.localizedDescription
                firstWindowSettled = true
                return
            }
            guard Self.copyPrefix(of: partial, bytes: bytes, to: prefix),
                  let readable = try? AudioWindowService.duration(of: prefix),
                  readable >= min(window.audioEnd, Double(window.end) + 1) else { return }
            await analyse(window, source: prefix)
        }
    }

    private func useDownloaded(_ file: URL, episode: Episode) async {
        localURL = file
        let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? 0
        downloadedBytes = bytes; totalBytes = bytes

        if let cached = Self.loadAnalysis(episodeID: episode.id, fileBytes: bytes) {
            timeline = cached
        } else if let duration = try? AudioWindowService.duration(of: file) {
            timeline?.replan(duration: duration)
        }
        refreshAds()
        if timeline?.isDone(0) == true { firstWindowSettled = true }

        await prefixTask?.value                         // never two transcriptions at once
        phase = .analysing
        sendPlayableIfReady()

        do {
            try await SpeechAssets.ensureInstalled()
        } catch {
            note = error.localizedDescription
            firstWindowSettled = true
            sendPlayableIfReady()
            phase = .done
            return
        }

        // Do not hold playback hostage to a slow first window.
        let downloadedAt = Date()
        while !Task.isCancelled, let timeline, let next = timeline.pending(from: playhead).first {
            if !firstWindowSettled, Date().timeIntervalSince(downloadedAt) > 20 {
                firstWindowSettled = true
                sendPlayableIfReady()
            }
            await analyse(next, source: file)
            Self.saveAnalysis(timeline: self.timeline, episodeID: episode.id, fileBytes: bytes)
            if self.timeline?.isDone(next.id) != true { break }   // failed twice: stop, keep what we have
        }
        if !Task.isCancelled, case .analysing = phase { phase = .done }
    }

    private func analyse(_ window: EpisodeWindow, source: URL) async {
        activeWindow = window.id
        defer { activeWindow = nil }
        let detector = Self.detector()
        var lastError: String?
        for _ in 0..<2 {
            do {
                let verdicts = try await Self.classify(window, in: source, detector: detector,
                                                       coordinator: coordinator)
                if Task.isCancelled { return }
                timeline?.record(window: window.id, verdicts: verdicts)
                refreshAds()
                // Timings and scores only; no transcript text in logs.
                print("[Skip] window \(window.id) \(Int(window.start))–\(Int(window.end))s: \(verdicts.count) sentences, \(verdicts.filter { $0.noul >= 0.6 }.count) ad, \(verdicts.filter { $0.source == ModelSource.onDevice }.count) settled on device · blocks: \(ads.map { "\(Int($0.startSeconds))–\(Int($0.endSeconds))" })")
                if window.id == 0 { firstWindowSettled = true; sendPlayableIfReady() }
                return
            } catch {
                let why = (error as? BenchmarkFailure).map { "\($0.explanation) \($0.technicalDiagnostic ?? "")" }
                    ?? error.localizedDescription
                lastError = why
                print("[Skip] window \(window.id) failed: \(why)")
                if Task.isCancelled { return }
            }
        }
        note = lastError.map { "Ad check stopped: \($0)" }
        if window.id == 0 { firstWindowSettled = true; sendPlayableIfReady() }
    }

    private func refreshAds() {
        ads = timeline?.blocks(using: Self.detector()) ?? []
    }

    private func sendPlayableIfReady() {
        guard !playableSent, firstWindowSettled || forced else { return }
        if let localURL {
            playableSent = true
            onPlayable?(AVURLAsset(url: localURL))
        } else if let loader, downloadedBytes >= (forced ? min(streamFloor, 600_000) : streamFloor) {
            playableSent = true
            print("[Skip] playing from the download at \(downloadedBytes) of \(totalBytes ?? 0) bytes")
            onPlayable?(loader.makeAsset())
        }
    }

    // MARK: Work off the main actor

    /// Cut, transcribe, place on the episode timeline, keep the sentences this
    /// window owns, and ask the hybrid detector about them.
    nonisolated private static func classify(
        _ window: EpisodeWindow, in source: URL,
        detector: AdDetector, coordinator: BenchmarkCoordinator
    ) async throws -> [SentenceVerdict] {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("skip-window-\(window.id)-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let cut = try await Task.detached(priority: .userInitiated) {
            try AudioWindowService.extract(from: source, start: window.audioStart,
                                           end: window.audioEnd, to: tmp)
        }.value

        switch await coordinator.run(audioURL: cut.url, adapter: AppleSpeechEngineAdapter()) {
        case .success(let run):
            let placed = run.presentation.segments.map { $0.offset(by: cut.startSeconds) }
            let owned = AdTimeline.owned(placed, by: window)
            guard !owned.isEmpty else { return [] }
            return try await detector.detect(segments: owned).verdicts
        case .failure(let f) where f.kind == .timingUnavailable:
            return []                                    // music or silence: nothing to judge
        case .failure(let f):
            throw f
        }
    }

    nonisolated private static func detector() -> AdDetector {
        AdDetector(client: AdModels.classifier(),
                   backExtension: Settings.catchLeadIn ? .conservative : nil)
    }

    nonisolated private static func copyPrefix(of src: URL, bytes: Int64, to dst: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: src),
              let data = try? h.read(upToCount: Int(bytes)) else { return false }
        return FileManager.default.createFile(atPath: dst.path, contents: data)
    }

    // MARK: Cache

    static var episodesDirectory: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Episodes", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func cacheURL(for episode: Episode, remote: URL) -> URL {
        let ext = ["mp3", "m4a", "mp4", "aac", "wav"].contains(remote.pathExtension.lowercased())
            ? remote.pathExtension.lowercased() : "mp3"
        return episodesDirectory.appendingPathComponent("\(episode.id).\(ext)")
    }

    private struct SavedAnalysis: Codable {
        let fileBytes: Int64          // ties the analysis to these exact bytes
        let timeline: AdTimeline
    }

    private static func analysisURL(_ id: Int) -> URL {
        episodesDirectory.appendingPathComponent("\(id).analysis.json")
    }

    private static func loadAnalysis(episodeID: Int, fileBytes: Int64) -> AdTimeline? {
        guard let d = try? Data(contentsOf: analysisURL(episodeID)),
              let s = try? JSONDecoder().decode(SavedAnalysis.self, from: d),
              s.fileBytes == fileBytes else { return nil }
        return s.timeline
    }

    private static func saveAnalysis(timeline: AdTimeline?, episodeID: Int, fileBytes: Int64) {
        guard let timeline,
              let d = try? JSONEncoder().encode(SavedAnalysis(fileBytes: fileBytes, timeline: timeline))
        else { return }
        try? d.write(to: analysisURL(episodeID), options: .atomic)
    }

    static func clearDownloads() {
        try? FileManager.default.removeItem(at: episodesDirectory)
    }
}
