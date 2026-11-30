import SwiftUI

struct MainTabs: View {
    @Environment(Player.self) private var player
    @State private var tab = LaunchHooks.tab ?? "podcasts"
    @State private var showPlayer = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Podcasts", systemImage: "antenna.radiowaves.left.and.right", value: "podcasts") { SearchView() }
            Tab("Favorites", systemImage: "heart", value: "favorites") { FavoritesView() }
            Tab("Settings", systemImage: "gearshape", value: "settings") { SettingsView() }
        }
        .sheet(isPresented: $showPlayer) {
            if let e = player.episode {
                NavigationStack { PlayerView(episode: e, podcast: player.podcast) }
            }
        }
        .task {
            if await LaunchHooks.openRequestedEpisode(in: player) { showPlayer = true }
        }
    }
}
