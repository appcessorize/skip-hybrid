import Foundation
import TranscriptionBenchKit
import AdDetectionKit
import FoundationModels

// benchcli <audio.mp3> [--ads] [--out <dir>]
//
// Transcribes on macOS with the same adapter the app uses, writes the full
// run artifact, and optionally classifies every sentence with Jev — saving
// the per-sentence verdicts, which the iOS app currently does not persist.

let args = CommandLine.arguments
guard args.count > 1 else {
    print("""
    usage: benchcli <audio> [--ads] [--out <dir>] [--no-extend|--extend-aggressive]

      --ads                 classify sentences with Jev
      --no-extend           disable ad back-extension (P97.1 R84.2, 11.4s skipped)
      --extend-aggressive   wider back-extension (P94.2 R90.0, 26.4s skipped)
                            default is conservative (P96.3 R87.2, 14.7s skipped)
    """)
    exit(2)
}
// benchcli <ads.json> [--batch N]: re-judge a saved run's sentences with the
// on-device model and score it against the saved verdicts. No transcription.
if args[1].hasSuffix(".json") {
    let saved = try JSONDecoder().decode(AdDetectionResult.self,
                                         from: Data(contentsOf: URL(fileURLWithPath: args[1])))
    let segments = saved.verdicts.map {
        PresentationSegment(id: $0.id, sourceUnitIDs: [], text: $0.text,
                            startSeconds: $0.startSeconds, endSeconds: $0.endSeconds)
    }
    let batch = args.firstIndex(of: "--batch").flatMap { Int(args[$0 + 1]) } ?? 20
    let minRun = args.firstIndex(of: "--minrun").flatMap { Int(args[$0 + 1]) } ?? 3
    let detector = AdDetector(client: Tolerant(inner: HybridClassifier(
        mode: .onDevice, cloud: SystemLanguageModel.default, cloudName: "unused",
        screenBatch: batch, minRunAlone: minRun)))
    let mine = try await detector.detect(segments: segments)
    var tp = 0.0, fp = 0.0, fn = 0.0
    for (a, b) in zip(saved.verdicts, mine.verdicts) {
        let d = a.endSeconds - a.startSeconds
        switch (a.noul >= 0.6, b.noul >= 0.6) {
        case (true, true): tp += d
        case (false, true): fp += d
        case (true, false): fn += d
        default: break
        }
    }
    func overlap(_ x: [AdSegment], _ y: [AdSegment]) -> Double {
        x.reduce(0) { s, a in s + y.reduce(0) { $0 + max(0, min(a.endSeconds, $1.endSeconds) - max(a.startSeconds, $1.startSeconds)) } }
    }
    let both = overlap(saved.ads, mine.ads)
    print(String(format: "sentences: P %.0f%%  R %.0f%%  (ad %.0fs, wrong %.0fs, missed %.0fs)",
                 100 * tp / max(tp + fp, 1), 100 * tp / max(tp + fn, 1), tp, fp, fn))
    print(String(format: "blocks:    P %.0f%%  R %.0f%%  (ref %.0fs in %d, mine %.0fs in %d)  %.1fs, %d calls",
                 100 * both / max(mine.totalAdSeconds, 1), 100 * both / max(saved.totalAdSeconds, 1),
                 saved.totalAdSeconds, saved.ads.count, mine.totalAdSeconds, mine.ads.count,
                 mine.elapsedSeconds, mine.apiCalls))
    for ad in saved.ads { print("  ref  \(TimestampFormatter.simple(ad.startSeconds))–\(TimestampFormatter.simple(ad.endSeconds))") }
    for ad in mine.ads { print("  mine \(TimestampFormatter.simple(ad.startSeconds))–\(TimestampFormatter.simple(ad.endSeconds))  \(ad.text.prefix(70))") }
    exit(0)
}
let audioURL = URL(fileURLWithPath: args[1])
let wantAds = args.contains("--ads")
let outDir: URL = {
    if let i = args.firstIndex(of: "--out"), i + 1 < args.count {
        return URL(fileURLWithPath: args[i + 1])
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("benchout")
}()
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func env(_ key: String) -> String? {
    if let v = ProcessInfo.processInfo.environment[key], !v.isEmpty { return v }
    // fall back to .env.local beside the package
    let envFile = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".env.local")
    guard let text = try? String(contentsOf: envFile, encoding: .utf8) else { return nil }
    for line in text.split(separator: "\n") where line.hasPrefix("\(key)=") {
        return String(line.dropFirst(key.count + 1))
    }
    return nil
}

let adapter = AppleSpeechEngineAdapter()
let availability = await adapter.probeAvailability()
print("engine: \(adapter.descriptor.displayName) — \(availability.shortStatus)")
if let d = availability.detailText { print("        \(d)") }
guard availability.isAvailable else { exit(1) }

let coordinator = BenchmarkCoordinator()
let result = await coordinator.run(audioURL: audioURL, adapter: adapter) { state in
    FileHandle.standardError.write("  \(state.progressLabel)\n".data(using: .utf8)!)
}

switch result {
case .failure(let f):
    print("FAILED \(f.kind.rawValue): \(f.explanation)")
    if let d = f.technicalDiagnostic { print("  \(d)") }
    exit(1)

case .success(let run):
    let words = run.canonicalEvidence.tokens.filter(\.isNativeTiming).count
    print("""
    transcribed \(run.audio.originalFilename)
      audio      \(TimestampFormatter.simple(run.audio.durationSeconds))
      words      \(words) native-timed (\(run.canonicalEvidence.tokens.count) total)
      sentences  \(run.presentation.segments.count) via \(run.presentation.groupingPolicyID)
      inference  \(String(format: "%.1fs", run.metrics.inferenceSeconds)) — \(String(format: "%.1f×", run.metrics.realtimeFactor)) realtime
    """)

    let dir = outDir.appendingPathComponent(run.audio.originalFilename
        .replacingOccurrences(of: ".mp3", with: ""), isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try JSONExporter.data(from: run).write(to: dir.appendingPathComponent("run.json"))
    try SRTExporter.srt(from: run).write(to: dir.appendingPathComponent("transcript.srt"),
                                         atomically: true, encoding: .utf8)
    print("  saved      \(dir.path)")

    guard wantAds else { break }

    let extension_: AdDetector.BackExtension? =
        args.contains("--no-extend")        ? nil :
        args.contains("--extend-aggressive") ? .aggressive : .conservative
    print("  back-extension \(extension_.map { "gap>=\($0.spliceGapSeconds)s max\(Int($0.maxSeconds))s" } ?? "OFF")")
    // --ondevice: Apple's on-device model instead of Jev (no network, no key).
    let onDevice = args.contains("--ondevice")
    let client: any SentenceClassifier
    if onDevice {
        if let why = HybridClassifier<SystemLanguageModel>.onDeviceUnavailableReason { print(why); exit(1) }
        client = Tolerant(inner: HybridClassifier(mode: .onDevice, cloud: SystemLanguageModel.default, cloudName: "unused"))
    } else {
        guard let key = env("TYPESAFE_API_KEY") else {
            print("no TYPESAFE_API_KEY (env or .env.local)"); exit(1)
        }
        client = JevClient(apiKey: key)
    }
    let detector = AdDetector(client: client, backExtension: extension_)
    let ads = try await detector.detect(segments: run.presentation.segments) { done, total in
        FileHandle.standardError.write("  batch \(done)/\(total)\n".data(using: .utf8)!)
    }

    print("""
    ad detection
      blocks     \(ads.ads.count)
      total ads  \(TimestampFormatter.simple(ads.totalAdSeconds))
      calls      \(ads.apiCalls) — \(ads.inputTokens) in / \(ads.outputTokens) out tokens
      elapsed    \(String(format: "%.1fs", ads.elapsedSeconds))
    """)

    // Persist the per-sentence verdicts — the app keeps these only in memory.
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(ads).write(to: dir.appendingPathComponent(onDevice ? "ads-ondevice.json" : "ads.json"))
    print("  saved      \(onDevice ? "ads-ondevice.json" : "ads.json")")
    for ad in ads.ads { print("  ad \(TimestampFormatter.simple(ad.startSeconds))–\(TimestampFormatter.simple(ad.endSeconds))  \(ad.text.prefix(90))") }
}


/// Bench only: a batch the on-device model fails is counted and treated as
/// "no ads", so one refusal doesn't end the run. (The app sends it to the cloud.)
struct Tolerant<Inner: SentenceClassifier>: SentenceClassifier {
    let inner: Inner
    var model: String { inner.model }
    var preferredBatchSize: Int? { inner.preferredBatchSize }
    func classify(sentences: [(id: String, at: String, text: String)], guide: String)
        async throws -> (answers: [String: Double], usage: JevClient.Usage) {
        let t0 = Date()
        do {
            let r = try await inner.classify(sentences: sentences, guide: guide)
            if ProcessInfo.processInfo.environment["VERBOSE"] != nil { FileHandle.standardError.write("    ok \(sentences.count) sentences \(String(format: "%.1fs", Date().timeIntervalSince(t0))) \(r.usage.inputTokens) in / \(r.usage.outputTokens) out\n".data(using: .utf8)!) }
            return r
        } catch {
            FileHandle.standardError.write("    FAILED batch of \(sentences.count): \(error)\n".data(using: .utf8)!)
            return (Dictionary(uniqueKeysWithValues: sentences.map { ($0.id, 0.0) }),
                    JevClient.Usage(inputTokens: 0, outputTokens: 0, model: "failed"))
        }
    }
}
