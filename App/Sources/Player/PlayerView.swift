import SwiftUI
import PodcastDirectoryKit
import AdDetectionKit

/// Full player. Layout and controls from Podcastappnew; the ad section is new
/// and shows what the detector found in the windows checked so far.
struct PlayerView: View {
    let episode: Episode
    let podcast: Podcast?

    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @AppStorage(Settings.autoSkipKey) private var autoSkip = true
    @State private var showDescription = false
    @State private var showAds = true

    private var isCurrent: Bool { player.isCurrent(episode) }
    private var engine: SkipEngine { player.engine }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Artwork(url: episode.artworkURL ?? podcast?.artworkURL, size: 260, radius: 16)
                    .shadow(color: .black.opacity(0.15), radius: 20, y: 10)

                VStack(spacing: 6) {
                    Text(episode.title)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    if let show = podcast?.title ?? episode.feedTitle {
                        Text(show).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)

                if !isCurrent {
                    Button { player.open(episode, podcast: podcast) } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: 220)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                } else if player.isPreparing {
                    preparing
                } else {
                    AdTrack(player: player).padding(.horizontal, 24)
                    transport
                    extras
                }

                if isCurrent { skipCard }

                if !episode.plainDescription.isEmpty {
                    DisclosureGroup("About this episode", isExpanded: $showDescription) {
                        Text(episode.plainDescription)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 24)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 110)
        }
        .overlay(alignment: .top) {
            if let msg = player.lastSkip {
                Label(msg, systemImage: "forward.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Theme.ad, in: .capsule)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: player.lastSkip)
        .defaultScrollAnchor(LaunchHooks.flag("-scrollBottom") ? .bottom : .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { library.toggleFavorite(episode) } label: {
                    Image(systemName: library.isFavorite(episode) ? "heart.fill" : "heart")
                }
            }
        }
        .task {
            // Open straight away unless something else is already playing.
            if player.episode == nil { player.open(episode, podcast: podcast) }
        }
    }

    // MARK: Waiting for the file and the first check

    private var preparing: some View {
        VStack(spacing: 12) {
            KangarooLoadingView(label: engine.localURL == nil ? "Downloading" : "Checking for ads")
            if engine.localURL == nil {
                ProgressView(value: engine.downloadFraction ?? 0)
                    .padding(.horizontal, 48)
                Text(downloadLabel).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("Listening to the first 90 seconds so a pre-roll gets skipped too.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal, 40)
            }
            Button("Play now") { engine.playNow() }
                .buttonStyle(.bordered)
                .disabled(engine.localURL == nil)
        }
    }

    private var downloadLabel: String {
        let mb = Double(engine.downloadedBytes) / 1_000_000
        if let t = engine.totalBytes { return String(format: "%.0f of %.0f MB", mb, Double(t) / 1_000_000) }
        return String(format: "%.0f MB", mb)
    }

    // MARK: Transport (Podcastappnew)

    private var transport: some View {
        HStack(spacing: 44) {
            Button { player.skip(by: -15) } label: {
                Image(systemName: "gobackward.15").font(.system(size: 28))
            }
            Button { player.togglePlay() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            Button { player.skip(by: 30) } label: {
                Image(systemName: "goforward.30").font(.system(size: 28))
            }
        }
        .buttonStyle(.plain)
    }

    private var extras: some View {
        HStack(spacing: 40) {
            Menu {
                ForEach(player.speeds, id: \.self) { r in
                    Button(String(format: "%g×", r)) { player.setSpeed(r) }
                }
            } label: {
                labelled(Text(String(format: "%g×", player.speed)).fontWeight(.semibold), "Speed")
            }
            Menu {
                ForEach([15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) minutes") { player.setSleepTimer(minutes: m) }
                }
                if player.sleepRemaining != nil {
                    Button("Cancel timer", role: .destructive) { player.cancelSleepTimer() }
                }
            } label: {
                if let r = player.sleepRemaining {
                    labelled(Text("\(r / 60 + 1)m").fontWeight(.semibold).foregroundStyle(Theme.accent), "Sleep")
                } else {
                    labelled(Image(systemName: "moon.zzz"), "Sleep")
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func labelled(_ top: some View, _ caption: String) -> some View {
        VStack(spacing: 6) {
            top.font(.subheadline)
            Text(caption).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 44)
    }

    // MARK: What the detector found

    private var skipCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(statusText, systemImage: statusIcon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(statusColor)
                Spacer()
                if engine.activeWindow != nil { ProgressView().controlSize(.small) }
            }

            Toggle("Auto-skip ads", isOn: $autoSkip)
                .font(.subheadline)

            if engine.totalSeconds > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: engine.checkedSeconds, total: engine.totalSeconds)
                        .tint(Theme.accent)
                    Text("Checked \(clock(engine.checkedSeconds)) of \(clock(engine.totalSeconds))"
                         + (player.skippedSeconds > 0 ? " · skipped \(clock(player.skippedSeconds))" : ""))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }

            if let split = sourceSplit {
                Label(split, systemImage: "iphone.and.arrow.forward")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let note = engine.note {
                Text(note).font(.caption).foregroundStyle(.orange)
            }

            if !engine.ads.isEmpty {
                DisclosureGroup("\(engine.ads.count) ad\(engine.ads.count == 1 ? "" : "s") · \(clock(engine.adSeconds)) total",
                                isExpanded: $showAds) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(engine.ads) { ad in adRow(ad) }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
        .padding(.horizontal, 20)
    }

    private func adRow(_ ad: AdSegment) -> some View {
        Button { player.listen(to: ad) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: ad.contains(player.currentTime) ? "speaker.wave.2.fill" : "play.circle")
                    .foregroundStyle(Theme.ad)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(clock(ad.startSeconds))–\(clock(ad.endSeconds)) · \(Int(ad.durationSeconds.rounded()))s")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.primary)
                    Text(ad.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Plays this ad without skipping it")
    }

    /// How much of the transcript stayed on the phone.
    private var sourceSplit: String? {
        let c = engine.sentenceCounts
        let total = c.onDevice + c.cloud
        guard total > 0 else { return nil }
        if c.cloud == 0 { return "Checked entirely on your iPhone" }
        if c.onDevice == 0 { return "Checked by Gemini" }
        let pct = Int((Double(c.onDevice) / Double(total) * 100).rounded())
        return "\(pct)% settled on your iPhone · \(100 - pct)% confirmed by Gemini"
    }

    private var statusText: String {
        switch engine.phase {
        case .idle: "Ready"
        case .downloading: "Downloading episode"
        case .analysing:
            engine.activeWindow.map { "Checking \(clock(windowStart($0)))…" } ?? "Checking for ads"
        case .done: engine.note == nil ? "Whole episode checked" : "Ad detection off"
        case .failed(let m): m
        }
    }

    private func windowStart(_ id: Int) -> Double {
        engine.timeline?.windows.first { $0.id == id }?.start ?? 0
    }

    private var statusIcon: String {
        switch engine.phase {
        case .done where engine.note == nil: "checkmark.seal.fill"
        case .failed, .done: "exclamationmark.triangle.fill"
        default: "waveform.badge.magnifyingglass"
        }
    }

    private var statusColor: Color {
        switch engine.phase {
        case .done where engine.note == nil: .green
        case .failed, .done: .orange
        default: .primary
        }
    }
}

/// Scrubber with the episode's ad blocks drawn on the track: orange where an
/// ad was found, a faint tint over the stretches that have been checked.
struct AdTrack: View {
    let player: Player
    @State private var dragTime: Double?

    private var total: Double { max(player.duration, player.engine.totalSeconds, 1) }
    private var shown: Double { dragTime ?? player.currentTime }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                let x = { (t: Double) in CGFloat(t / total) * w }
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    ForEach(player.engine.timeline?.windows.filter { player.engine.timeline?.isDone($0.id) == true } ?? []) { win in
                        Rectangle().fill(Theme.accent.opacity(0.18))
                            .frame(width: max(0, x(win.end) - x(win.start)))
                            .offset(x: x(win.start))
                    }
                    Capsule().fill(Theme.accent).frame(width: x(shown))
                    ForEach(player.engine.ads) { ad in
                        Rectangle().fill(Theme.ad)
                            .frame(width: max(2, x(ad.endSeconds) - x(ad.startSeconds)))
                            .offset(x: x(ad.startSeconds))
                    }
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .frame(width: dragTime == nil ? 14 : 20)
                        .offset(x: x(shown) - (dragTime == nil ? 7 : 10))
                }
                .frame(height: 6)
                .clipShape(.capsule)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragTime = min(max(0, Double(v.location.x / w) * total), total) }
                    .onEnded { _ in
                        if let t = dragTime { player.seek(to: t) }
                        dragTime = nil
                    })
            }
            .frame(height: 24)

            HStack {
                Text(clock(shown))
                Spacer()
                if player.engine.ad(at: shown) != nil {
                    Text("AD").font(.caption2.weight(.bold)).foregroundStyle(Theme.ad)
                    Spacer()
                }
                Text("-" + clock(max(0, total - shown)))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(clock(shown)) of \(clock(total)), \(player.engine.ads.count) ads marked")
        .accessibilityAdjustableAction { dir in
            player.skip(by: dir == .increment ? 30 : -15)
        }
    }
}
