import AVFoundation
import SwiftUI

/// Before the intro pages: the fal ideas intro video (life's too short → the pile of ad
/// reads → the app), full screen with subtitles. Plays with sound, moves on by itself
/// when it ends, or straight away with Skip.
struct OnboardingVideoView: View {
    var onNext: () -> Void

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var subtitle: String?
    @State private var isMuted = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                PlayerLayerView(player: player)
                    .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                // Controls at the top: the video burns its own captions into the lower third.
                HStack {
                    Button {
                        isMuted.toggle()
                        player?.isMuted = isMuted
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.black.opacity(0.5), in: .circle)
                    }
                    .accessibilityLabel(isMuted ? "Unmute" : "Mute")

                    Spacer()

                    Button(action: finish) {
                        HStack(spacing: 6) {
                            Text("Skip")
                                .font(Theme.display(16))
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(.white, in: .capsule)
                    }
                    .accessibilityLabel("Skip intro video")
                }
                // Leaves room for the fal demos ⋯ menu in the top right corner.
                .padding(.leading, 16)
                .padding(.trailing, 60)
                .padding(.top, 4)

                Spacer()

                // Subtitles under the burned-in captions.
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.display(17))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.7), in: .rect(cornerRadius: 8))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 6)
                        .transition(.opacity)
                        .id(subtitle)
                }
            }
            .animation(.easeOut(duration: 0.15), value: subtitle)
        }
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            if (note.object as? AVPlayerItem) === player?.currentItem { finish() }
        }
    }

    private func start() {
        if player == nil, let url = Bundle.skip.url(forResource: "skip-intro", withExtension: "mp4") {
            player = AVPlayer(url: url)
        }
        guard let player else { return }
        // Sound even with the silent switch on: it's the point of the video.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if timeObserver == nil {
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { time in
                let text = IntroSubtitles.line(at: time.seconds)
                MainActor.assumeIsolated {
                    if subtitle != text { subtitle = text }
                }
            }
        }
        player.seek(to: .zero)
        player.play()
    }

    private func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private func finish() {
        player?.pause()
        onNext()
    }
}

/// What's said in skip-intro.mp4. The ad reads are the lines and start times from
/// promo/make_promo.py (TITLE_LEN + AD_STARTS; they pile up, so each shows until the
/// next starts, and the sweep at 8.95 s cuts them off). The podcast clip from Whisper.
private enum IntroSubtitles {
    static let cues: [(start: Double, end: Double, text: String)] = [
        (2.45, 4.05, "This episode is brought to you by…"),
        (4.05, 5.35, "Use code PODCAST for twenty percent off your first mattress!"),
        (5.35, 6.35, "Seventy-five vitamins in one scoop of green juice!"),
        (6.35, 7.15, "Is your browsing really private? Get a VPN."),
        (7.15, 7.75, "Fresh meal kits, delivered right to your door."),
        (7.75, 8.25, "Let’s take a quick break to hear from our sponsors."),
        (8.25, 8.95, "Link in the show notes!"),
        (12.2, 13.72, "So you use this app to skip podcast ads?"),
        (13.72, 14.92, "Yeah, mate, sick of annoying podcast ads."),
        (14.92, 15.75, "Why don’t you manually skip?"),
        (15.75, 16.5, "Nah, mate, never works."),
        (16.5, 17.4, "No, no, how am I going to get…"),
    ]

    static func line(at seconds: Double) -> String? {
        cues.first { seconds >= $0.start && seconds < $0.end }?.text
    }
}

/// AVPlayerLayer with no controls, filling the screen.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {}

    final class PlayerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
