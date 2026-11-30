# PROJECT_STATE.md

> 2026-11-30: ad detection is now hybrid (Apple on-device model + Gemini through
> Firebase AI Logic) and episodes play while downloading. `README.md` is current;
> the notes below describe the October state, when detection was Jev only.

Updated: 2026-10-05

Read this first. `README.md` says how to run it, `DECISIONS.md` says why.

## What it is now

**Skip**: a demo iOS podcast player that downloads an episode, transcribes it on
device in windows (Apple `DictationTranscriber`, native word timings), asks Jev
which sentences are ads, and skips the ad blocks during playback. The original
timestamp benchmark is still here as Settings → Lab.

## DONE (2026-10-05)

- Merged app (`App/Sources`): onboarding (Superwall app, no paywall/Firebase),
  Podcasts/Favorites/Settings tabs, player + mini player (Podcastappnew),
  lock-screen controls, speed, sleep timer, resume position, favourites.
- `SkipEngine`: one download → first 90 s window from the partial file → full
  file → 5-minute windows prioritised from the playhead → `AdTimeline` blocks.
  Analysis cached next to the downloaded file (`Caches/Episodes/<id>.*`).
- `AudioWindowService` (frame-exact cuts), `AdTimeline` (windows, ownership,
  contiguous merging), `AdDetector.blocks(from:)`. 12 tests, `swift test`.
- Verified in the iOS 26 Simulator (on-device speech works there on this Mac):
  NPR Up First episode → blocks 0:48–2:01 (Superhuman, Nature Conservancy,
  Carvana reads) and 13:56–14:39 (IXL); playback skipped 48.8 s → 121.1 s.
  ~20 s per 5-minute window.
- Launch hooks for QA/screenshots: `-play "<search>"`, `-episode N`, `-seek S`,
  `-scrollBottom`, `-tab`, `-onboarding`, `-onboardingPage N`, `-skipOnboarding`.

## NOT DONE / KNOWN ISSUES

- Not yet run on a real iPhone. Background analysis while the app is
  backgrounded is untested (audio keeps playing; transcription may pause).
- Playback waits for the full download (≈60 MB per hour of audio). Instant
  start needs a resource-loader that plays from the download (DECISIONS.md).
- Jev key and Podcast Index key/secret are compiled into the app
  (`App/Sources/Generated/Secrets.swift`, from `.env.local`). Fine for a demo
  build, extractable from the binary. A proxy is needed before wider release.
- Parakeet / Whisper adapters in the Lab are still stubs.
- Only English (`en-US`).
