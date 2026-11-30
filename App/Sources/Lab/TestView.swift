import SwiftUI
import TranscriptionBenchKit
import AdDetectionKit

struct TestView: View {
    @State private var vm = BenchViewModel()

    var body: some View {
        NavigationStack {
            Form {
                Section("Audio") {
                    Picker("Source", selection: $vm.selected) {
                        ForEach(vm.audioChoices) { c in Text(c.displayName).tag(c) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Text(vm.selected.note)
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Engine") {
                    LabeledContent(vm.engineName) {
                        if let a = vm.availability {
                            Label(a.shortStatus, systemImage: a.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(a.isAvailable ? .green : .orange)
                                .font(.footnote)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    Text(vm.engineSubtitle).font(.footnote).foregroundStyle(.secondary)
                    if let d = vm.availability?.detailText {
                        Text(d).font(.footnote).foregroundStyle(.orange)
                    }
                }

                Section {
                    Button {
                        Task { await vm.transcribe() }
                    } label: {
                        HStack {
                            Text("Transcribe").fontWeight(.semibold)
                            Spacer()
                            if vm.state.isRunning {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(vm.state.isRunning || !(vm.availability?.isAvailable ?? false))

                    if vm.state.isRunning {
                        Text(vm.state.progressLabel).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if let f = vm.failure {
                    Section("Failed") {
                        Text(f.explanation).font(.callout)
                        if let d = f.technicalDiagnostic {
                            Text(d).font(.caption).foregroundStyle(.secondary)
                        }
                        if let r = f.suggestedRecovery {
                            Text(r).font(.caption).foregroundStyle(.blue)
                        }
                    }
                }

                if let run = vm.run {
                    Section("Result") {
                        NavigationLink {
                            ResultView(run: run, vm: vm)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(run.nativeUnitCount) native timed units")
                                    .fontWeight(.medium)
                                Text(String(format: "%.1f× realtime · %.1fs inference",
                                            run.metrics.realtimeFactor, run.metrics.inferenceSeconds))
                                    .font(.footnote).foregroundStyle(.secondary)
                                if !run.isValidBenchmark {
                                    Text("No native timing — not a valid benchmark")
                                        .font(.footnote).foregroundStyle(.red)
                                }
                            }
                        }
                    }
                }

                if vm.run != nil {
                    Section("Ad detection") {
                        Button {
                            Task { await vm.detectAds() }
                        } label: {
                            HStack {
                                Text("Detect ads with Jev").fontWeight(.semibold)
                                Spacer()
                                if vm.adProgress != nil { ProgressView().controlSize(.small) }
                            }
                        }
                        .disabled(vm.adProgress != nil)

                        Toggle("Back-extend ad starts", isOn: Bindable(vm).backExtendEnabled)
                            .font(.callout)
                        Text(vm.backExtendEnabled
                             ? "On — catches the ad lead-in. +3.0 recall, +3.3s content wrongly skipped."
                             : "Off — tighter starts. P97.1 R84.2, 11.4s wrongly skipped.")
                            .font(.footnote).foregroundStyle(.secondary)

                        if let p = vm.adProgress {
                            Text(p).font(.footnote).foregroundStyle(.secondary)
                        }
                        if let e = vm.adError {
                            Text(e).font(.footnote).foregroundStyle(.red)
                        }
                        if let r = vm.adResult {
                            NavigationLink {
                                AdsView(result: r, vm: vm)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(r.ads.count) ad blocks · \(Int(r.totalAdSeconds))s")
                                        .fontWeight(.medium)
                                    Text("\(r.apiCalls) calls · \(r.inputTokens) in / \(r.outputTokens) out tokens · \(r.model)")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if !vm.log.isEmpty {
                    Section("Log") {
                        ForEach(Array(vm.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Timestamp Bench")
            .task {
                await vm.probe()
                // Headless sweep: `-runAll` transcribes every bundled file in
                // sequence and prints one [BenchReport] line each. Lets the
                // benchmark be driven over the cable without tapping.
                if ProcessInfo.processInfo.arguments.contains("-runAll") {
                    for choice in vm.audioChoices {
                        vm.selected = choice
                        await vm.transcribe()
                        // Ad detection only on the 15-minute NPR episode:
                        // per-call cost is unmeasured, so do not spend two
                        // hours of audio discovering it.
                        // Ad detection on the episode that actually contains
                        // ads: fetched through its tracking prefixes so the
                        // host stitched them in.
                        if choice.id == "crimejunkie-ads" { await vm.detectAds() }
                    }
                    print("[BenchReport] SWEEP COMPLETE")
                }
            }
        }
    }
}
