import SwiftUI
import TranscriptionBenchKit
import AdDetectionKit

struct AdsView: View {
    let result: AdDetectionResult
    let vm: BenchViewModel
    @State private var showAllSentences = false

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent("Ad blocks", value: "\(result.ads.count)")
                LabeledContent("Total ad time", value: TimestampFormatter.simple(result.totalAdSeconds))
                LabeledContent("Sentences judged", value: "\(result.verdicts.count)")
                LabeledContent("Threshold", value: String(format: "%.2f", result.threshold))
                LabeledContent("Model", value: result.model)
                LabeledContent("API calls", value: "\(result.apiCalls)")
                LabeledContent("Tokens", value: "\(result.inputTokens) in / \(result.outputTokens) out")
                LabeledContent("Elapsed", value: String(format: "%.1fs", result.elapsedSeconds))
            }

            Section {
                ForEach(result.ads) { ad in
                    Button { vm.playSegment(id: ad.id, from: ad.startSeconds, to: ad.endSeconds) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: vm.playingSegmentID == ad.id
                                  ? "speaker.wave.2.fill" : "play.circle")
                                .foregroundStyle(vm.playingSegmentID == ad.id ? .green : .red)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(TimestampFormatter.range(ad.startSeconds, ad.endSeconds))
                                        .font(.caption.monospaced())
                                    Text(String(format: "%.0fs", ad.durationSeconds))
                                        .font(.caption2).foregroundStyle(.secondary)
                                    Text(String(format: "p=%.2f", ad.confidence))
                                        .font(.caption2).foregroundStyle(.orange)
                                }
                                Text(ad.text).font(.footnote).lineLimit(3)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Ad blocks — tap to hear exactly that span")
            } footer: {
                Text("Boundaries are native Apple word timings. Jev only judged which sentences are ads; it cannot return a timestamp.")
            }

            Section {
                Toggle("Show every sentence verdict", isOn: $showAllSentences)
                if showAllSentences {
                    ForEach(result.verdicts) { v in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(String(format: "%.2f", v.noul))
                                .font(.caption.monospaced())
                                .foregroundStyle(v.isAd ? .red : .secondary)
                                .frame(width: 38, alignment: .leading)
                            Text(TimestampFormatter.simple(v.startSeconds))
                                .font(.caption2.monospaced()).foregroundStyle(.tertiary)
                            Text(v.text).font(.caption).lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("Ads")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { vm.stop() }
    }
}
