# Skip (hybrid)

A demo podcast app that skips ads, built for the #BuildHybridAI hackathon
(Firebase AI Logic hybrid inference). Cloned from `../app` on 2026-11-30; that
copy still uses Jev and is unchanged.

Search any podcast, open an episode, and Skip:

1. downloads it once (that same file is what you hear),
2. transcribes it on the iPhone with Apple's `DictationTranscriber`, which gives
   every word a time,
3. **screens every sentence on the iPhone** with Apple's on-device model,
4. **sends only the flagged sentences (plus 4 either side) to Gemini** through
   Firebase AI Logic (`GeminiLanguageModel`, `gemini-3.5-flash-lite`) to confirm,
5. joins ad sentences into blocks that start and end on real word times, and
   jumps over them during playback.

Both models run through the same Foundation Models `LanguageModelSession`
code (`Sources/AdDetectionKit/LanguageModelClassifier.swift`); the routing is
`HybridClassifier.swift`. Why two stages: measured against the Jev labels, the
on-device model alone finds about 93% of ad time in blocks but only 50–65% of
what it flags is an ad (about 10 s per episode on a Mac). No on-device model →
everything goes to Gemini. Offline → the on-device result is used alone.
Settings → Find ads switches between the three modes.

Needs iOS 27, Xcode 27, Firebase iOS SDK 13.2+. Firebase project
`skip-podcasts` (`App/Resources/GoogleService-Info.plist`). App Check is
enforced for AI Logic: a debug build prints `App Check debug token: '…'` on
launch, and that token must be registered in the console (App Check → Apps →
Manage debug tokens) or Gemini calls fail with HTTP 401.

## Build it yourself

Needs Xcode 27, an iPhone on iOS 27 with Apple Intelligence on (the simulator
runs the on-device model but not on-device speech, so no ads are found there),
and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

1. Firebase: create a project, add an iOS app with bundle ID
   `com.expomang.SkipPodcasts` (or change it in `project.yml`), turn on
   **AI Logic** with the Gemini Developer API, and save its
   `GoogleService-Info.plist` to `App/Resources/`.
2. Keys: `cp .env.example .env.local`, add free Podcast Index keys, then
   `./gen-secrets.sh`.
3. `xcodegen generate && open Skip.xcodeproj`, set your team, run on the iPhone.
4. App Check: the first launch prints `App Check debug token: '…'` in the Xcode
   console. Add it in the Firebase console under App Check → Apps → ⋮ →
   Manage debug tokens. Until then Gemini calls fail with HTTP 401 and Skip
   falls back to the on-device result.

    swift test                # kit tests, on the Mac, no simulator

Drive it without tapping (QA, screenshots):

    xcrun simctl launch booted com.expomang.SkipPodcasts -skipOnboarding -play "Up First from NPR"

`-hybridSelfTest` runs a made-up 9-sentence transcript through all three modes
and prints who judged each sentence (`[Skip] selftest …`). On an iPhone:

    xcrun devicectl device process launch --device <udid> --console --terminate-existing \
      com.expomang.SkipPodcasts -- -skipOnboarding -hybridSelfTest

Bench the on-device model against saved labels, on the Mac, no transcription:
`swift run benchcli <benchout>/<episode>/ads.json [--batch 20] [--minrun 3]`
(make the labels first with `swift run benchcli <audio> --ads`).

Other hooks: `-episode N`, `-seek S`, `-scrollBottom`, `-tab settings`,
`-onboarding`, `-onboardingPage N`. Logs print `[Skip] window …` and
`[Skip] skipped ad …` (times and scores only, no transcript text).

## Layout

    App/Sources/
      Skip/        SkipEngine, EpisodeDownloader, SpeechAssets
      Player/      Player (AVPlayer + skipping), PlayerView, MiniPlayerView
      Browse/      search / trending, episodes, favourites
      Onboarding/  intro screens
      Settings/    settings; opens the Lab
      Lab/         the original timestamp + Jev bench
      Shared/      Library, AppState, Settings, Theme, LaunchHooks
    Sources/
      TranscriptionBenchKit/   engines, evidence model, AudioWindowService (offline)
      AdDetectionKit/          HybridClassifier, LanguageModelClassifier, AdDetector, AdTimeline, JevClient (Lab only)
      PodcastDirectoryKit/     Podcast Index client
      benchcli/                macOS command-line bench

Where it came from: `../skipPodcasts092026` (the Jev bench), `../SkipPodcasts`
(onboarding) and `../SkipPodcasts/Podcastappnew` (UI, player). See
`DECISIONS.md` for what was kept and why.


## Where Firebase AI Logic is used

- `App/Sources/SkipApp.swift`: App Check provider, `FirebaseApp.configure()`.
- `App/Sources/Shared/Settings.swift` (`AdModels`):
  `FirebaseAI.firebaseAI(backend: .googleAI()).geminiLanguageModel(name:)`.
- `Sources/AdDetectionKit/HybridClassifier.swift`: routes each batch between
  `SystemLanguageModel` and that `GeminiLanguageModel`.
- `Sources/AdDetectionKit/LanguageModelClassifier.swift`: the one
  `LanguageModelSession` prompt both models answer.

## What was built for the hackathon, and what existed before

Existed before (September to October 2026): the player, podcast search,
download, on-device transcription with word timings, the ad timeline and
skipping, the Lab benchmark, and a cloud-only detector (Jev, TypeSafe).

Built on 2026-11-30, in the submission period: everything hybrid. The
`SentenceClassifier` protocol, `LanguageModelClassifier`, `HybridClassifier`
and its fallbacks, Firebase and App Check setup, the detection mode setting and
the "settled on your iPhone / confirmed by Gemini" readout, play-while-
downloading with resume (`ProgressiveLoader`, `EpisodeDownloader`), the
on-device bench in `benchcli`, and the self-test.

Licensed under Apache 2.0 (`LICENSE`).
