# DECISIONS.md

Architecture decisions a future agent might otherwise reverse without knowing
why. Compact ADR entries. Not a changelog — do not record trivia here.

---

## 2026-09-20 — Guessed timestamps are a project-level failure, not a fallback

**Decision:** When an engine supplies no timing, record `TimingSource.absent`,
warn, and mark the run invalid as a benchmark. Never synthesise a timestamp.

**Reason:** An earlier pipeline on this problem asked an LLM to "estimate the
time range based on position in the transcript". The output was
indistinguishable from real timing and therefore useless, and the effort spent
on it was wasted. The entire value of this project is being able to trust a
number's origin.

**Revisit if:** Never. This is the reason the project exists.

---

## 2026-09-20 — `DictationTranscriber` + `.timeIndexedLongDictation`, not generic `SpeechTranscriber`

**Decision:** The Apple adapter uses `DictationTranscriber` with the
`.timeIndexedLongDictation` preset for prerecorded long-form audio.

**Reason:** That preset is the one that enables `audioTimeRange` attributes and
punctuation, and is intended for lengthy audio with word-to-timecode
cross-referencing. A generic `SpeechTranscriber` configuration was used in an
earlier project and produced segments with missing `audioTimeRange`, which had
to be marked with a `-1` sentinel.

**Revisit if:** Apple ships a preset with better word-level timing, or
`DictationTranscriber` proves worse than `SpeechTranscriber` on real audio —
in which case add a second adapter and compare, do not swap in place.

---

## 2026-09-20 — Three non-destructive evidence layers

**Decision:** `native → canonical → presentation`, each additive, with
presentation segments holding the IDs of the canonical units that produced them.

**Reason:** Makes the chain reversible: a display segment can be traced back to
the exact engine output. Solves provenance, comparison fairness, debugging,
export fidelity, grouping-algorithm changes and adding engines in one stroke.

**Revisit if:** Never wholesale. Extend with a fourth layer if genuinely needed.

---

## 2026-09-20 — Persist runs as JSON files, not SwiftData

**Decision:** `JSONBenchmarkRepository` writing one directory per run UUID
under Application Support.

**Reason:** Artifacts should be inspectable, diffable, portable and readable by
a coding agent without running the app. SwiftData gives us queries we do not
need and opacity we cannot afford.

**Revisit if:** Run count or query complexity grows large enough that file
scanning is slow — thousands of runs, not dozens.

---

## 2026-09-20 — Package targets macOS as well as iOS

**Decision:** `TranscriptionBenchKit` declares both `.iOS(26)` and
`.macOS(26)`; the SwiftUI app is a separate Xcode target.

**Reason:** `swift test` then runs the entire domain layer from the command
line with no simulator boot and no model files. Cheap, fast verification is
the single biggest lever on how much an agent can get done per unit of cost.

**Revisit if:** A domain type genuinely requires an iOS-only API — in which
case isolate it in the app target, not in the kit.

---

## 2026-09-20 — Grouping policies are versioned, never edited

**Decision:** `ReadableSubtitleGroupingPolicyV1` is frozen. Behaviour changes
ship as `V2`, and a run records which policy produced its presentation layer.

**Reason:** Old runs must remain reproducible and comparable. A silently
changed grouping algorithm makes two runs incomparable while looking identical.

**Revisit if:** Never.

---

## 2026-09-20 — Sequential execution for Run All

**Decision:** Engines run one at a time, loaded and released around each run,
with execution order recorded.

**Reason:** Lower peak memory, more reproducible timing, less thermal
interference, simpler lifecycle. A parallel runner would make every performance
number meaningless.

**Revisit if:** Only for a deliberate concurrency experiment, recorded as such.

---

## 2026-09-20 — No networking anywhere in this repository (superseded 2026-10-05, see below)

**Decision:** No network code, no model download path, ever.

**Reason:** It makes "Parakeet and Whisper work in Airplane Mode" a checkable
invariant rather than an aspiration, and keeps user audio on device by
construction.

**Revisit if:** Never within this project's scope.

---

## 2026-10-05 — This becomes the working Skip app

**Decision:** The Jev bench is the base of the demo app. Onboarding comes from
the Superwall app (Superwall, Firebase and Pow removed), browse/player UI and
the download/skip ideas from Podcastappnew, transcription from this repo's
Apple adapter. The bench survives as Settings → Lab.

**Reason:** Jev + native word timing is the only measured detector (P≈96,
R≈87). The other versions had better UI but Gemini-estimated timings.

---

## 2026-10-05 — Play the file that was analysed; one download

**Decision:** The episode is downloaded once and both played and analysed from
that file. Playback waits for the download and the first 90 s check (with a
"Play now" escape).

**Reason:** Hosts stitch dynamic ads in per request, so a streamed copy and a
separately downloaded copy can carry different ads of different lengths, and
ad times found in one are wrong in the other. Podcastappnew streamed and
downloaded separately.

**Revisit if:** Start-up wait is too long on cellular. Then serve AVPlayer from
the download itself (AVAssetResourceLoaderDelegate), never a second request.

---

## 2026-10-05 — Windows cut on sample frames, never byte ranges

**Decision:** Episodes are transcribed in windows (90 s, then 5 min, ±15 s
overlap) cut by `AudioWindowService` on decoded frames. A window's sentences
are shifted by its exact frame-derived start; a sentence belongs to the window
its start falls in. Blocks merge only across contiguous finished windows
(`AdTimeline`).

**Reason:** Podcastappnew fetched HTTP Range chunks and assumed a constant
bitrate plus 64 KB padding, which puts chunk times off by seconds. A frame
offset divided by the sample rate is exact, so timings stay native.

The first window is read from the partial download: an MP3 prefix decodes
from zero exactly like the whole file (checked on all ten TestAudio files;
The Daily needs its 4 MB ID3 tag skipped first).

---

## 2026-10-05 — Networking allowed outside TranscriptionBenchKit

**Decision:** Supersedes "No networking anywhere". The kit stays offline;
`AdDetectionKit` (Jev), `PodcastDirectoryKit` and the app may use the network.
The app asks iOS to install the dictation model (`SpeechAssets`).


## 2026-11-30: Hybrid detection replaces Jev in the listening path

**Decision:** `SkipEngine` classifies with `HybridClassifier`: Apple's on-device
model screens every sentence, and Gemini (Firebase AI Logic's
`GeminiLanguageModel`, through the same Foundation Models session API) gives
the final verdict for the flagged sentences plus 4 either side. Jev stays only
as the Lab's comparison and as the source of the reference labels below.

**Reason:** measured against Jev's labels with `benchcli <ads.json>`, the
on-device model alone is fast and catches most ads but flags too much:

    episode            ad time found   of what it flagged, really ad   time (Mac)
    upfirst-ads        93%             50%                             9 s
    crimejunkie-ads    93%             65%                             15 s
    upfirst-npr (no ads)  n/a          0% (140 s flagged)              4 s

Good enough to decide what is worth a cloud call, not good enough to skip on.
Guided generation (`@Generable`) was dropped for plain-text answers: on device
it runs under the default guardrails, which refused 7 of 9 batches of a news
episode ("May contain sensitive content"). Plain text runs under
`permissiveContentTransformations` and refused none.

**Not measured yet:** accuracy of the full hybrid (screen + Gemini) against the
same labels. The prime invariant is untouched: neither model returns timing.
