import Foundation

/// Something that can say, for each sentence in a batch, how likely it is to
/// be an ad (0–1). It never returns timing.
///
/// `AdDetector` only depends on this, so the same merging, bridging and
/// back-extension run whether the judgement came from a cloud API or from a
/// model on the phone.
public protocol SentenceClassifier: Sendable {
    /// Name reported when nothing was classified.
    var model: String { get }
    /// Sentences per call, when the classifier needs fewer than the detector's
    /// default (a small context window). Nil = use the detector's batch size.
    var preferredBatchSize: Int? { get }

    /// `usage.model` names the model that actually answered this batch.
    func classify(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage)

    /// As `classify`, plus which model judged each sentence when a batch was
    /// split between models. Sentences missing from `sources` were judged by
    /// `usage.model`.
    func classifyWithSources(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage, sources: [String: String])
}

public extension SentenceClassifier {
    var preferredBatchSize: Int? { nil }

    func classifyWithSources(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage, sources: [String: String]) {
        let r = try await classify(sentences: sentences, guide: guide)
        return (r.answers, r.usage, [:])
    }
}
