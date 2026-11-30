import SwiftUI

/// Bottom bar while something is open (Podcastappnew's mini player). Tap to
/// open the full player.
struct MiniPlayerView: View {
    @Environment(Player.self) private var player
    @State private var showFull = false

    var body: some View {
        if let episode = player.episode {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.quaternary)
                        Rectangle().fill(Theme.accent)
                            .frame(width: player.duration > 0 ? geo.size.width * player.currentTime / player.duration : 0)
                    }
                }
                .frame(height: 3)

                HStack(spacing: 14) {
                    Artwork(url: episode.artworkURL ?? player.podcast?.artworkURL, size: 40, radius: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(episode.title).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(subtitle).font(.caption)
                            .foregroundStyle(player.lastSkip != nil ? Theme.ad : .secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if player.isPreparing {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3).foregroundStyle(Theme.accent)
                                .frame(width: 32, height: 32)
                        }
                        Button { player.skip(by: 30) } label: {
                            Image(systemName: "goforward.30").frame(width: 32, height: 32)
                        }
                    }
                    Button { player.close() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                            .foregroundStyle(.tertiary).frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Close player")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(.regularMaterial)
            .contentShape(.rect)
            .onTapGesture { showFull = true }
            .sheet(isPresented: $showFull) {
                NavigationStack {
                    PlayerView(episode: episode, podcast: player.podcast)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Done") { showFull = false }
                            }
                        }
                }
            }
        }
    }

    private var subtitle: String {
        if let s = player.lastSkip { return s }
        if player.isPreparing { return player.engine.localURL == nil ? "Downloading…" : "Checking for ads…" }
        let ads = player.engine.ads.count
        return ads > 0 ? "\(ads) ad\(ads == 1 ? "" : "s") found · \(clock(player.currentTime))" : clock(player.currentTime)
    }
}

extension View {
    func miniPlayerInset() -> some View {
        safeAreaInset(edge: .bottom) { MiniPlayerView() }
    }
}
