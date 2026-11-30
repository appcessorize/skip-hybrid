import Foundation
import FoundationModels

/// Classifies sentences with any Foundation Models `LanguageModel`.
///
/// The same code runs Apple's on-device model (`SystemLanguageModel`) and a
/// cloud model that plugs into the framework (Gemini through Firebase AI
/// Logic's `GeminiLanguageModel`): same instructions, same prompt, same reply
/// format. That is what makes the two interchangeable per batch.
public struct LanguageModelClassifier<Model: LanguageModel>: SentenceClassifier {

    public enum ClassifierError: LocalizedError {
        /// The model listed a sentence number that was not in the batch.
        case malformed(String)
        case timedOut

        public var errorDescription: String? {
            switch self {
            case .malformed(let d): "The model's answer could not be used: \(d)"
            case .timedOut: "The model took too long to answer."
            }
        }
    }

    public let languageModel: Model
    public let model: String
    public let preferredBatchSize: Int?

    /// Seconds allowed for one call.
    public let timeout: Double

    public init(languageModel: Model, name: String, batchSize: Int?, timeout: Double = 60) {
        self.timeout = timeout
        self.languageModel = languageModel
        self.model = name
        self.preferredBatchSize = batchSize
    }

    public func classify(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: JevClient.Usage) {

        // A fresh session per batch: no history, so every batch starts with
        // the whole context window free.
        let session = LanguageModelSession(model: languageModel, instructions: """
            \(guide)
            You are given consecutive sentences from the transcript, one per line, each \
            starting with its number. Ads run for several sentences in a row. \
            Reply with one line only: "ADS:" followed by the numbers of the sentences that \
            belong to an ad, as ranges, for example "ADS: 4-9, 15-17". If no sentence is an ad, \
            reply "ADS: none". Most batches contain no ad at all.
            """)

        let lines = sentences.enumerated().map { i, s in
            "\(i + 1). \(s.text.prefix(320))"
        }.joined(separator: "\n")

        // Plain text, not guided generation: on device, only plain-text
        // responses run under the permissive guardrails, and news or true-crime
        // transcripts are refused under the default ones.
        // The answer is one short line. The cap stops a model that starts
        // rambling; the timeout stops one that stalls.
        let response = try await Self.withTimeout(timeout) {
            try await session.respond(
                to: lines, options: GenerationOptions(temperature: 0, maximumResponseTokens: 120))
        }

        let picked = try Self.parse(response.content, count: sentences.count)

        var answers: [String: Double] = [:]
        for (i, s) in sentences.enumerated() {
            answers[s.id] = picked.contains(i + 1) ? 1 : 0
        }
        return (answers, JevClient.Usage(
            inputTokens: response.usage.input.totalTokenCount,
            outputTokens: response.usage.output.totalTokenCount,
            model: model))
    }

    /// "ADS: 4-9, 15" → [4,5,6,7,8,9,15]. Throws when the reply names a
    /// sentence that is not in the batch or has no recognisable answer.
    static func parse(_ reply: String, count: Int) throws -> Set<Int> {
        let line = reply.split(whereSeparator: \.isNewline)
            .first { $0.range(of: "ADS", options: .caseInsensitive) != nil }
            .map(String.init) ?? reply
        let body = line.range(of: ":").map { String(line[$0.upperBound...]) } ?? line
        if body.range(of: "none", options: .caseInsensitive) != nil { return [] }

        var picked = Set<Int>()
        var found = false
        for part in body.split(separator: ",") {
            let numbers = part.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard let first = numbers.first else { continue }
            let last = numbers.count > 1 ? numbers[1] : first
            guard first >= 1, last <= count, first <= last else {
                throw ClassifierError.malformed("sentences \(first)–\(last) of \(count)")
            }
            picked.formUnion(first...last)
            found = true
        }
        guard found else { throw ClassifierError.malformed(String(reply.prefix(80))) }
        return picked
    }

    private static func withTimeout<T: Sendable>(
        _ seconds: Double, _ work: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw ClassifierError.timedOut
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}
