import Foundation
@preconcurrency import AVFoundation
import MediaPlayer
import Observation
import PodcastDirectoryKit
import AdDetectionKit

/// Plays the episode (from the download while it is still arriving) and jumps
/// over ad blocks as playback reaches them. Opening an episode hands it to the `SkipEngine`; playback starts when
/// the engine says the file is ready and the opening minute and a half has
/// been checked, so a pre-roll is skipped rather than heard.
@MainActor
@Observable
final class Player {

    let engine: SkipEngine
    let library: Library

    private(set) var episode: Episode?
    private(set) var podcast: Podcast?
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var speed: Float = 1.0
    private(set) var sleepRemaining: Int?
    /// Opened but waiting for the download / first ad check.
    private(set) var isPreparing = false
    /// Banner text after an automatic skip; clears itself.
    private(set) var lastSkip: String?
    /// Ad seconds skipped in this listen.
    private(set) var skippedSeconds: Double = 0

    let speeds: [Float] = [1.0, 1.2, 1.5, 1.8, 2.0]

    private var player: AVPlayer?
    private var ticker: Any?
    private var endObserver: NSObjectProtocol?
    private var sleepTimer: Timer?
    /// Lock-screen command handlers, removed again in close() so reopening the demo doesn't stack them.
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var skipping = false
    /// An ad the listener chose to hear; not skipped until playback leaves it.
    private var allowedAdID: UUID?
    private var lastSaved = Date.distantPast

    init(engine: SkipEngine, library: Library) {
        self.engine = engine
        self.library = library
        setUpRemoteCommands()
    }

    func isCurrent(_ e: Episode) -> Bool { episode?.id == e.id }

    // MARK: Opening

    func open(_ e: Episode, podcast p: Podcast?) {
        guard !isCurrent(e) else { return }
        close()
        episode = e
        podcast = p
        isPreparing = true
        engine.onPlayable = { [weak self] asset in self?.begin(asset) }
        engine.start(e)
        updateNowPlaying()
    }

    func close() {
        if let e = episode { library.saveProgress(e, currentTime) }
        teardown()
        engine.stop()
        episode = nil; podcast = nil
        isPreparing = false; skippedSeconds = 0; lastSkip = nil
        cancelSleepTimer()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Leaving the demo for good: stop everything and drop the lock-screen controls.
    func shutDown() {
        close()
        for (command, target) in remoteTargets { command.removeTarget(target) }
        remoteTargets = []
    }

    private func begin(_ asset: AVURLAsset) {
        guard let e = episode else { return }
        teardown()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        player = p
        isPreparing = false

        ticker = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                           queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let e = self.episode else { return }
                self.isPlaying = false
                self.library.setPlayed(e, true)
                self.updateNowPlaying()
            }
        }
        Task {
            if let d = try? await item.asset.load(.duration).seconds, d.isFinite { duration = d }
            updateNowPlaying()
        }

        var start = LaunchHooks.seek ?? library.resumePosition(e)
        while Settings.autoSkip, let ad = engine.ad(at: start) { start = ad.endSeconds }
        if start > 0 { p.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
        p.play()
        p.rate = speed
        isPlaying = true
    }

    private func teardown() {
        if let t = ticker { player?.removeTimeObserver(t); ticker = nil }
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        player?.pause()
        player = nil
        isPlaying = false
        currentTime = 0; duration = 0
    }

    // MARK: The skip

    private func tick(_ t: Double) {
        guard t.isFinite else { return }
        currentTime = t
        engine.playhead = t

        if let allowed = allowedAdID, engine.ads.first(where: { $0.id == allowed })?.contains(t) != true {
            allowedAdID = nil
        }
        if !skipping, Settings.autoSkip, let ad = engine.ad(at: t), ad.id != allowedAdID {
            skipping = true
            let target = ad.endSeconds
            let skipped = target - t
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                         toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in self?.skipping = false }
            }
            print("[Skip] skipped ad \(String(format: "%.1f", t))s → \(String(format: "%.1f", target))s")
            skippedSeconds += skipped
            lastSkip = "Skipped a \(Int(skipped.rounded()))s ad"
            Task {
                try? await Task.sleep(for: .seconds(3))
                if lastSkip?.hasPrefix("Skipped") == true { lastSkip = nil }
            }
        }

        if Date().timeIntervalSince(lastSaved) > 5, let e = episode {
            lastSaved = Date()
            library.saveProgress(e, t)
        }
    }

    /// Plays one detected ad on purpose (to check the detector), without the
    /// auto-skip jumping straight back out of it.
    func listen(to ad: AdSegment) {
        allowedAdID = ad.id
        seek(to: ad.startSeconds)
        if !isPlaying { togglePlay() }
    }

    // MARK: Transport

    func togglePlay() {
        guard let p = player else { return }
        if isPlaying { p.pause() } else { p.play(); p.rate = speed }
        isPlaying.toggle()
        if let e = episode, !isPlaying { library.saveProgress(e, currentTime) }
        updateNowPlaying()
    }

    func seek(to s: Double) {
        let target = max(0, min(s, duration > 0 ? duration : s))
        currentTime = target
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func skip(by s: Double) { seek(to: currentTime + s) }

    func setSpeed(_ r: Float) {
        speed = r
        if isPlaying { player?.rate = r }
        updateNowPlaying()
    }

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        sleepRemaining = minutes * 60
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let r = self.sleepRemaining else { return }
                if r <= 1 {
                    if self.isPlaying { self.togglePlay() }
                    self.cancelSleepTimer()
                } else { self.sleepRemaining = r - 1 }
            }
        }
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate(); sleepTimer = nil; sleepRemaining = nil
    }

    // MARK: Lock screen

    private func setUpRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        remoteTargets.append((c.playCommand, c.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.isPlaying == false { self?.togglePlay() } }
            return .success
        }))
        remoteTargets.append((c.pauseCommand, c.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.isPlaying == true { self?.togglePlay() } }
            return .success
        }))
        remoteTargets.append((c.togglePlayPauseCommand, c.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.togglePlay() }
            return .success
        }))
        c.skipForwardCommand.preferredIntervals = [30]
        remoteTargets.append((c.skipForwardCommand, c.skipForwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: 30) }
            return .success
        }))
        c.skipBackwardCommand.preferredIntervals = [15]
        remoteTargets.append((c.skipBackwardCommand, c.skipBackwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: -15) }
            return .success
        }))
        remoteTargets.append((c.changePlaybackPositionCommand, c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: e.positionTime) }
            return .success
        }))
    }

    private func updateNowPlaying() {
        guard let e = episode else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: e.title,
            MPMediaItemPropertyArtist: podcast?.title ?? e.feedTitle ?? "Skip",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension AdSegment {
    func contains(_ t: Double) -> Bool { t >= startSeconds && t < endSeconds }
}
