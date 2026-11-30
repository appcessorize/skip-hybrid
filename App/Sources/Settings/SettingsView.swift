import SwiftUI

/// From the Superwall app's settings, trimmed to what this demo does, with
/// the detection switches and the Jev benchmark ("Lab") behind it.
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage(Settings.autoSkipKey) private var autoSkip = true
    @AppStorage(Settings.catchLeadInKey) private var catchLeadIn = true
    @AppStorage(Settings.detectionModeKey) private var detectionMode = DetectionMode.auto.rawValue
    @State private var showLab = false
    @State private var cleared = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Auto-skip ads", isOn: $autoSkip)
                    Toggle("Catch the lead-in", isOn: $catchLeadIn)
                } header: {
                    Text("Skipping")
                } footer: {
                    Text("Catch the lead-in starts each skip a few seconds earlier, at the segue into the ad. It catches more of the ad but can clip about 3 seconds of the show per episode. Applies to newly checked episodes.")
                }

                Section {
                    Picker("Find ads", selection: $detectionMode) {
                        Text("On iPhone, Gemini confirms").tag(DetectionMode.auto.rawValue)
                        Text("On iPhone only").tag(DetectionMode.onDevice.rawValue)
                        Text("Gemini only").tag(DetectionMode.cloud.rawValue)
                    }
                    if let why = AdModels.onDeviceUnavailableReason {
                        Label(why + " Skip uses Gemini instead.", systemImage: "icloud")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Ad detection")
                } footer: {
                    Text("Your iPhone reads every sentence itself. Only the parts it thinks are ads are sent to Gemini to confirm, as text. On iPhone only works offline and sends nothing, but skips more of the show by mistake. Applies to newly checked episodes.")
                }

                Section("How it works") {
                    Label("Skip downloads the episode to your iPhone.", systemImage: "arrow.down.circle")
                    Label("Apple's on-device speech recognition writes it out with a time for every word.", systemImage: "waveform")
                    Label("Apple's on-device model reads every sentence and flags the ones that sound like ads.", systemImage: "iphone")
                    Label("Gemini, through Firebase AI Logic, confirms only the flagged parts. Neither model chooses the timing.", systemImage: "checkmark.icloud")
                    Label("Playback jumps from the first word of an ad to the last.", systemImage: "forward.end")
                }
                .font(.subheadline)

                Section {
                    Button(cleared ? "Downloads cleared" : "Clear downloaded episodes") {
                        SkipEngine.clearDownloads(); cleared = true
                    }
                    .disabled(cleared)
                    Button("Show the intro again") { appState.resetOnboarding() }
                    #if DEBUG && !FALDEMOS
                    // Dev bench; its test episodes aren't bundled in Release or in fal demos.
                    Button("Lab: transcription & Jev bench") { showLab = true }
                    #endif
                } footer: {
                    Text("Skip \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · a demo")
                }
            }
            .navigationTitle("Settings")
            .fullScreenCover(isPresented: $showLab) {
                TestView()
                    .overlay(alignment: .topTrailing) {
                        Button { showLab = false } label: {
                            Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                        }
                        .padding()
                    }
            }
            .miniPlayerInset()
        }
    }
}
