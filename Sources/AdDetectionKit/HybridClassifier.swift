import Foundation
import FoundationModels

/// Where a sentence was judged.
public enum ModelSource {
    /// `SentenceVerdict.source` for Apple's on-device model.
    public static let onDevice = "on-device"
}

/// The phone screens everything; the cloud confirms only what the phone flags.
///
/// Measured on real episodes, Apple's on-device model is a fast, high-recall,
/// low-precision ad spotter: it finds about nine ad blocks in ten in a few
/// seconds per episode, but about four in ten of the sentences it flags are
/// not ads. A cloud model is precise but sees your whole transcript and costs
/// money per token. So in `.auto`:
///
///   1. **Screen on device.** Every sentence goes to the on-device model in
///      small batches. Most of an episode is not flagged and is settled there:
///      free, offline, never leaves the phone.
///   2. **Confirm in the cloud.** Flagged sentences, with a few sentences of
///      context either side, go to the cloud model, which gives the final
///      verdict for those sentences only. The context lets it also catch the
///      lead-in that the on-device model missed.
///
/// Fallbacks, both ways:
///   - No usable on-device model (older iPhone, Apple Intelligence off, model
///     downloading), or it fails a batch: those sentences go to the cloud.
///   - Cloud unreachable (offline): the on-device verdict is used alone, kept
///     only where it flagged a run of sentences, which removes most of its
///     false alarms.
public struct HybridClassifier<Cloud: LanguageModel>: SentenceClassifier {

    public enum Mode: String, Sendable, CaseIterable {
        /// Screen on device, confirm in the cloud.
        case auto
        /// Never leaves the phone. Fails if the on-device model is unavailable.
        case onDevice
        /// Always the cloud model.
        case cloud
    }

    public enum HybridError: LocalizedError {
        case onDeviceUnavailable(String)

        public var errorDescription: String? {
            switch self {
            case .onDeviceUnavailable(let why): why
            }
        }
    }

    /// Something that did not go the usual way, for logs and the UI.
    public struct Escalation: Sendable {
        public let sentences: Int
        public let reason: String
    }

    public let mode: Mode
    public let cloud: LanguageModelClassifier<Cloud>
    public let onDevice: LanguageModelClassifier<SystemLanguageModel>
    /// Sentences per on-device call. Small: the on-device context window is small.
    public let screenBatch: Int
    /// Sentences of context sent to the cloud either side of a flagged sentence.
    public let context: Int
    /// On-device verdicts used alone count only in runs at least this long.
    public let minRunAlone: Int
    private let onEscalation: (@Sendable (Escalation) -> Void)?

    public init(mode: Mode = .auto, cloud: Cloud, cloudName: String,
                screenBatch: Int = 20, context: Int = 4, minRunAlone: Int = 3,
                onEscalation: (@Sendable (Escalation) -> Void)? = nil) {
        self.mode = mode
        self.cloud = LanguageModelClassifier(languageModel: cloud, name: cloudName, batchSize: nil)
        // Ad copy is being labelled, not written, so the content-transformation
        // guardrails are the right ones.
        self.onDevice = LanguageModelClassifier(
            languageModel: SystemLanguageModel(guardrails: .permissiveContentTransformations),
            name: ModelSource.onDevice, batchSize: screenBatch, timeout: 12)
        self.screenBatch = max(1, screenBatch)
        self.context = max(0, context)
        self.minRunAlone = max(1, minRunAlone)
        self.onEscalation = onEscalation
    }

    public var model: String { mode == .cloud ? cloud.model : onDevice.model }

    /// About one 5-minute window per call; screening splits it up itself.
    public var preferredBatchSize: Int? { 100 }

    /// Nil when Apple's on-device model can be used right now; otherwise why not.
    public static var onDeviceUnavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This iPhone doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is turned off in Settings."
        case .unavailable(.modelNotReady): "The on-device model is still downloading."
        case .unavailable: "The on-device model isn't available."
        }
    }

    public func classify(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage) {
        let r = try await classifyWithSources(sentences: sentences, guide: guide)
        return (r.answers, r.usage)
    }

    public func classifyWithSources(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage, sources: [String: String]) {

        switch mode {
        case .cloud:
            let r = try await cloud.classify(sentences: sentences, guide: guide)
            return (r.answers, r.usage, [:])

        case .onDevice:
            if let why = Self.onDeviceUnavailableReason { throw HybridError.onDeviceUnavailable(why) }
            let s = try await screen(sentences, guide: guide)
            if s.failed.count == sentences.count, let e = s.firstError { throw e }
            return (answers(sentences, ads: Self.runs(in: s.flagged, atLeast: minRunAlone)),
                    JevClient.Usage(inputTokens: s.inputTokens, outputTokens: s.outputTokens,
                                    model: onDevice.model), [:])

        case .auto:
            if let why = Self.onDeviceUnavailableReason {
                onEscalation?(Escalation(sentences: sentences.count, reason: why))
                let r = try await cloud.classify(sentences: sentences, guide: guide)
                return (r.answers, r.usage, [:])
            }

            let s = try await screen(sentences, guide: guide)
            if !s.failed.isEmpty {
                onEscalation?(Escalation(sentences: s.failed.count,
                                         reason: s.firstError.map(Self.describe) ?? "on-device model error"))
            }

            // Everything the phone could not clear: flagged, or not judged.
            let suspects = s.flagged.union(s.failed)
            guard !suspects.isEmpty else {
                return (answers(sentences, ads: []),
                        JevClient.Usage(inputTokens: s.inputTokens, outputTokens: s.outputTokens,
                                        model: onDevice.model), [:])
            }

            // Suspects plus context, in order. A jump between regions is marked
            // so the cloud model does not read them as one passage.
            var region: [Int] = []
            for i in sentences.indices where suspects.contains(where: { abs($0 - i) <= context }) {
                region.append(i)
            }
            var previous: Int?
            let asked = region.map { i -> (id: String, at: String, text: String) in
                defer { previous = i }
                let jumped = previous.map { i - $0 > 1 } ?? false
                return (sentences[i].id, sentences[i].at,
                        (jumped ? "[…later in the episode…] " : "") + sentences[i].text)
            }

            do {
                let r = try await cloud.classify(sentences: asked, guide: guide)
                var out = answers(sentences, ads: [])
                var sources: [String: String] = [:]
                for i in region {
                    out[sentences[i].id] = r.answers[sentences[i].id] ?? 0
                    sources[sentences[i].id] = cloud.model
                }
                return (out, JevClient.Usage(
                    inputTokens: s.inputTokens + r.usage.inputTokens,
                    outputTokens: s.outputTokens + r.usage.outputTokens,
                    model: onDevice.model), sources)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Offline, or the cloud refused: keep what the phone found.
                // If the phone judged nothing either, there is no answer to give.
                if s.failed.count == sentences.count { throw error }
                onEscalation?(Escalation(sentences: region.count,
                                         reason: "cloud unavailable, on-device result used"))
                return (answers(sentences, ads: Self.runs(in: s.flagged, atLeast: minRunAlone)),
                        JevClient.Usage(inputTokens: s.inputTokens, outputTokens: s.outputTokens,
                                        model: onDevice.model), [:])
            }
        }
    }

    // MARK: On-device screening

    private struct Screen {
        var flagged = Set<Int>()        // indices the phone thinks are ads
        var failed = Set<Int>()         // indices it could not judge
        var firstError: Error?
        var inputTokens = 0, outputTokens = 0
    }

    private func screen(_ sentences: [(id: String, at: String, text: String)],
                        guide: String) async throws -> Screen {
        var s = Screen()
        for start in stride(from: 0, to: sentences.count, by: screenBatch) {
            try Task.checkCancellation()
            let range = start..<min(start + screenBatch, sentences.count)
            let batch = Array(sentences[range])
            do {
                let r = try await onDevice.classify(sentences: batch, guide: guide)
                for (offset, item) in batch.enumerated() where (r.answers[item.id] ?? 0) >= 0.5 {
                    s.flagged.insert(start + offset)
                }
                s.inputTokens += r.usage.inputTokens
                s.outputTokens += r.usage.outputTokens
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                s.failed.formUnion(range)
                if s.firstError == nil { s.firstError = error }
            }
        }
        return s
    }

    private func answers(_ sentences: [(id: String, at: String, text: String)],
                         ads: Set<Int>) -> [String: Double] {
        var out: [String: Double] = [:]
        for (i, s) in sentences.enumerated() { out[s.id] = ads.contains(i) ? 1 : 0 }
        return out
    }

    /// Keeps only flagged indices that sit in a run of at least `n` in a row.
    static func runs(in flagged: Set<Int>, atLeast n: Int) -> Set<Int> {
        guard n > 1 else { return flagged }
        var out = Set<Int>()
        var run: [Int] = []
        for i in flagged.sorted() {
            if let last = run.last, i != last + 1 {
                if run.count >= n { out.formUnion(run) }
                run = []
            }
            run.append(i)
        }
        if run.count >= n { out.formUnion(run) }
        return out
    }

    private static func describe(_ error: Error) -> String {
        if let e = error as? LanguageModelError {
            switch e {
            case .guardrailViolation, .refusal: return "on-device model declined the text"
            case .contextSizeExceeded: return "too long for the on-device model"
            case .unsupportedLanguageOrLocale: return "language not supported on device"
            case .rateLimited: return "on-device model busy"
            case .timeout: return "on-device model timed out"
            default: return "on-device model error"
            }
        }
        if case LanguageModelClassifier<SystemLanguageModel>.ClassifierError.timedOut = error {
            return "on-device model timed out"
        }
        return error.localizedDescription
    }
}
