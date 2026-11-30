# AGENTS.md

Read this before changing anything. It is short on purpose.

## What this project is

A reproducible on-device experiment answering one question:

> Which local iOS transcription engine gives the most useful and accurate
> timestamps for spoken-word audio, at acceptable resource cost?

It started as an instrument, not an app, and the benchmark still lives here
(the "Lab", `App/Sources/Lab/`). Since 2026-10-05 the same package also powers
**Skip**, a demo podcast player that skips ads using that timing evidence. The
prime invariant below applies to Skip unchanged: an ad boundary is always a
native word time, never something a model or our code estimated.

## THE PRIME INVARIANT — read this twice

**Never guess, infer, estimate, interpolate or reconstruct a timestamp.**

Guessed timestamps are worse than absent ones, because they are
indistinguishable from real ones six months later. A single fabricated
timestamp silently invalidates every comparison the system exists to make.
This has already derailed earlier work on this problem: a prior pipeline asked
an LLM to "estimate the time range based on position in the transcript", and
the resulting numbers were untraceable and useless.

Concretely, these are all forbidden:

- deriving timing from character counts, word counts or speaking rate
- spreading a segment's duration evenly across its words
- filling a missing timestamp from a neighbouring one
- rounding a timestamp and then storing the rounded value
- replacing native engine timing with our own grouped timing

If an engine does not supply timing, the correct behaviour is to record
`TimingSource.absent`, raise a `RunWarning`, and mark the run **invalid as a
benchmark**. A run that produces perfect text and no timing is a FAILED run.

The only legal way to create a timestamp we did not receive from an engine is
`TimingSource.derivedGrouping`, where `start` is the earliest native start and
`end` is the latest native end of the units being grouped — never anything
computed from text.

## Architectural invariants

1. **Three non-destructive layers.** `native → canonical → presentation`.
   Each layer is additive. Never overwrite a lower layer to please a higher one.
2. **Provenance on every timed unit.** `timingSource` + `isNativeTiming` are
   non-optional. A reader must never have to guess where a number came from.
3. **Runs are immutable.** Changed logic means a new run, never a mutated one.
4. **Engines are plugins.** No `if engine == .whisper` outside the adapter.
   Behaviour derives from `EngineDescriptor.timingCapabilities`.
5. **No networking in `TranscriptionBenchKit`.** Engines must work in Airplane
   Mode and the benchmark adapter never downloads a model. Networking lives in
   `AdDetectionKit` (Jev), `PodcastDirectoryKit` and the app layer only. The
   app (not the adapter) may ask iOS to install its own speech model.
6. **No engine types leak upward.** `whisper.cpp` pointers, FluidAudio types and
   `Speech` framework objects stay inside their adapter directory.
7. **Grouping policies are versioned.** Change behaviour by adding
   `...PolicyV2`, never by editing V1. Old runs must stay reproducible.
8. **Persisted schema is versioned.** `schemaVersion` is written from day one.
9. **UI never orchestrates engines.** `BenchmarkCoordinator` owns lifecycle.

## Dependency direction

    Presentation  →  Domain / Services  →  Engine adapters / Infrastructure

Never the reverse.

## Where things live

| Path | Owns |
|---|---|
| `Domain/Evidence` | timing types, provenance, invariants |
| `Domain/Engines` | the adapter contract and descriptors |
| `Domain/Benchmark` | run model, state machine, failure taxonomy |
| `Engines/<Name>` | one adapter each; all framework specifics |
| `Services` | coordinator, audio prep, repository, waveform |
| `Infrastructure` | logging, model manifest, filesystem |

## Adding an engine

1. One adapter conforming to `TranscriptionEngineAdapter`.
2. One `EngineDescriptor` declaring real capabilities.
3. One `ModelManifest` entry if the model is bundled.
4. Register in `EngineRegistry`.
5. It must pass `EngineContractTests` unchanged.

You should not need to touch transcript UI, export, repository or the
coordinator. If you do, the abstraction is wrong — fix that first.

## Before a meaningful change, answer these

- Which abstraction owns this behaviour?
- Does it modify evidence, or only presentation?
- Does it preserve provenance?
- Does it change persisted schema?
- Does it change experiment comparability?
- Can it be tested without loading a model?
- Does `DECISIONS.md` need an entry?

## Cheap testing (do this, it saves real money)

    swift test                       # whole domain, no models, no simulator

- Do not run a 5-minute audio file to debug JSON encoding — use `MockEngine`.
- Do not load Whisper to test timestamp formatting — use fixture evidence.
- Do not run all engines to test one adapter's lifecycle.
- Do not regenerate a waveform when the audio hash is unchanged.

The architecture is built so narrow tests are easy. Use them.

## Never

- Never fabricate timing (see above).
- Never add networking or a model download.
- Never mutate a saved run.
- Never put engine specifics in a SwiftUI view.
- Never edit a grouping policy in place.
- Never change persisted schema without bumping `schemaVersion`.
- Never let a text-only success be reported as a successful benchmark.
