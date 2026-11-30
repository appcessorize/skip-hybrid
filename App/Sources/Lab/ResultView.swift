import SwiftUI
import TranscriptionBenchKit

struct ResultView: View {
    let run: BenchmarkRun
    let vm: BenchViewModel
    @State private var tab = 0
    @State private var useSentences = true

    /// Presentation is derived data, so the alternative grouping can be
    /// computed live from the same canonical evidence — no re-run needed.
    private var segments: [PresentationSegment] {
        useSentences
            ? run.presentation.segments
            : ReadableSubtitleGroupingPolicyV1().group(evidence: run.canonicalEvidence)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Transcript").tag(0)
                Text("Timing").tag(1)
                Text("Metrics").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.bottom, 8)

            switch tab {
            case 0: transcript
            case 1: timing
            default: metrics
            }
        }
        .navigationTitle(run.engine.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { vm.stop() }
    }

    // MARK: Transcript

    private var transcript: some View {
        List {
            Section {
                Picker("Grouping", selection: $useSentences) {
                    Text("Sentences").tag(true)
                    Text("2–8s chunks").tag(false)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Tap a section to hear exactly that span — it seeks to the unrounded start and stops at the unrounded end. If the audio starts mid-word or runs past, the boundary is wrong.")
            }

            Section("\(segments.count) sections") {
                ForEach(segments) { seg in
                    Button { vm.playSegment(id: seg.id, from: seg.startSeconds, to: seg.endSeconds) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: vm.playingSegmentID == seg.id
                                  ? "speaker.wave.2.fill" : "play.circle")
                                .foregroundStyle(vm.playingSegmentID == seg.id ? .green : .blue)
                                .font(.system(size: 15))
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(TimestampFormatter.range(seg.startSeconds, seg.endSeconds))
                                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                                    Text(String(format: "%.2fs", seg.durationSeconds))
                                        .font(.caption2).foregroundStyle(.tertiary)
                                }
                                Text(TimestampFormatter.range(seg.startSeconds, seg.endSeconds, precise: true))
                                    .font(.caption2.monospaced()).foregroundStyle(.tertiary)
                                Text(seg.text).font(.callout).foregroundStyle(.primary)
                            }
                        }
                        .padding(.vertical, 2)
                        .background(vm.playingSegmentID == seg.id
                                    ? Color.green.opacity(0.10) : Color.clear)
                    }
                }
            }
        }
    }

    // MARK: Timing — native evidence

    private var timing: some View {
        List {
            Section {
                Text("Every row states where its timing came from. Green seal = the engine emitted it. Anything else is ours.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Native word timing · \(run.canonicalEvidence.tokens.filter(\.isNativeTiming).count)") {
                ForEach(run.canonicalEvidence.tokens.prefix(400)) { row($0) }
            }
            Section("Native segment timing · \(run.canonicalEvidence.segments.count)") {
                ForEach(run.canonicalEvidence.segments.prefix(200)) { row($0) }
            }
            if !run.warnings.isEmpty {
                Section("Warnings") {
                    ForEach(run.warnings) { w in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.code).font(.caption.monospaced()).foregroundStyle(.orange)
                            Text(w.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func row(_ u: TimedTextUnit) -> some View {
        Button {
            if u.timingSource != .absent {
                vm.playSegment(id: u.id, from: u.startSeconds, to: u.endSeconds)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(u.timingSource == .absent
                         ? "no timing"
                         : "\(TimestampFormatter.precise(u.startSeconds)) → \(TimestampFormatter.precise(u.endSeconds))")
                        .font(.caption.monospaced())
                        .foregroundStyle(u.timingSource == .absent ? .red : .primary)
                    HStack(spacing: 4) {
                        Image(systemName: u.isNativeTiming ? "checkmark.seal.fill" : "questionmark.circle")
                            .font(.system(size: 9))
                        Text(u.timingSource.displayName).font(.system(size: 10))
                    }
                    .foregroundStyle(u.isNativeTiming ? .green : .orange)
                }
                .frame(width: 150, alignment: .leading)
                Text(u.text).font(.callout)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Metrics

    private var metrics: some View {
        List {
            Section("Timing quality") {
                LabeledContent("Native timed words", value: "\(run.canonicalEvidence.tokens.filter(\.isNativeTiming).count)")
                LabeledContent("Words without timing", value: "\(run.canonicalEvidence.tokens.filter { $0.timingSource == .absent }.count)")
                LabeledContent("Native segments", value: "\(run.canonicalEvidence.segments.count)")
                LabeledContent("Sentences", value: "\(run.presentation.segments.count)")
                LabeledContent("Valid benchmark", value: run.isValidBenchmark ? "Yes" : "No")
            }
            Section("Performance") {
                LabeledContent("Audio", value: String(format: "%.1fs (%@)",
                    run.metrics.audioDurationSeconds,
                    TimestampFormatter.simple(run.metrics.audioDurationSeconds)))
                LabeledContent("Model load", value: String(format: "%.2fs", run.metrics.enginePreparationSeconds))
                LabeledContent("Audio prep", value: String(format: "%.2fs", run.metrics.audioPreparationSeconds))
                LabeledContent("Inference", value: String(format: "%.2fs", run.metrics.inferenceSeconds))
                LabeledContent("Post-processing", value: String(format: "%.2fs", run.metrics.postProcessingSeconds))
                LabeledContent("Total wall", value: String(format: "%.2fs", run.metrics.totalWallSeconds))
                LabeledContent("RTFx", value: String(format: "%.1f×", run.metrics.realtimeFactor))
                LabeledContent("Cold load", value: run.metrics.wasColdLoad ? "Yes" : "No (warm)")
            }
            Section("Provenance") {
                ForEach(run.canonicalEvidence.timingSources, id: \.rawValue) { s in
                    LabeledContent(s.displayName, value: s.isNative ? "native" : "derived")
                }
            }
            Section("Environment") {
                LabeledContent("Device", value: run.environment.deviceModel)
                LabeledContent("OS", value: run.environment.osVersion)
                LabeledContent("Thermal", value: run.environment.thermalStateAtStart ?? "—")
                LabeledContent("Audio sha256", value: run.audio.shortHash)
                LabeledContent("Grouping", value: run.presentation.groupingPolicyID)
                LabeledContent("Schema", value: "\(run.schemaVersion)")
            }
            Section("Engine metadata") {
                ForEach(run.rawEvidence.engineMetadata.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                    LabeledContent(k, value: v)
                }
            }
        }
    }
}
