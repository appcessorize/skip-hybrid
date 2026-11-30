import Foundation

/// Minimal client for the TypeSafe System One HTTP API.
///
///     POST https://api.typesafe.ai/v1/systemone
///     Authorization: Bearer <key>
///
/// Only the Noul primitive is used: it returns a 0–1 probability and cannot
/// express a timestamp, which is exactly the property we want from a
/// classifier in this project.
public struct JevClient: SentenceClassifier {

    public enum JevError: LocalizedError {
        case missingKey
        case badStatus(Int, String)
        case decode(String)

        public var errorDescription: String? {
            switch self {
            case .missingKey:               "No TypeSafe API key configured."
            case .badStatus(let c, let b):  "TypeSafe HTTP \(c): \(b.prefix(200))"
            case .decode(let d):            "Could not decode TypeSafe response: \(d)"
            }
        }
    }

    // MARK: Wire types

    struct Request: Encodable {
        let state: State
        let model: String
        let questions: [String: Question]

        /// The rubric lives here, ONCE per call, rather than being repeated
        /// inside every question. Measured on a 57-minute episode: repeating
        /// it per question made 92% of each request pure boilerplate and cost
        /// 246 tokens per sentence. Moving it here costs 70.
        struct State: Encodable {
            let guide: String
            let sentences: [Sentence]
        }
        struct Sentence: Encodable {
            let id: String
            let at: String
            let text: String
        }
        struct Question: Encodable {
            let type: String
            let instructions: String
            let criteria: [String: String]
        }
    }

    struct Response: Decodable {
        let model: String?
        let answers: [String: Answer]?
        let usage: Usage?

        struct Answer: Decodable {
            let type: String?
            let noul: Double?
        }
        struct Usage: Decodable {
            let input_tokens: Int?
            let output_tokens: Int?
        }
    }

    public struct Usage: Sendable {
        public let inputTokens: Int
        public let outputTokens: Int
        public let model: String

        public init(inputTokens: Int, outputTokens: Int, model: String) {
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.model = model
        }
    }

    // MARK: Config

    public let apiKey: String
    public let model: String
    public let endpoint = URL(string: "https://api.typesafe.ai/v1/systemone")!
    public let timeout: TimeInterval

    public init(apiKey: String, model: String = "jev-latest", timeout: TimeInterval = 90) {
        self.apiKey = apiKey
        self.model = model
        self.timeout = timeout
    }

    // MARK: Call

    /// Asks one Noul question per sentence against a shared state, so a whole
    /// chunk of transcript costs a single HTTP round trip.
    public func classify(
        sentences: [(id: String, at: String, text: String)],
        guide: String
    ) async throws -> (answers: [String: Double], usage: Usage) {

        guard !apiKey.isEmpty else { throw JevError.missingKey }

        let questions = Dictionary(uniqueKeysWithValues: sentences.map { s in
            (s.id, Request.Question(
                type: "noul",
                instructions: "Is sentence \(s.id) an ad?",
                criteria: ["true": "ad", "false": "not ad"]))
        })

        let body = Request(
            state: .init(guide: guide,
                         sentences: sentences.map { .init(id: $0.id, at: $0.at, text: $0.text) }),
            model: model,
            questions: questions)

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw JevError.badStatus(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        let decoded: Response
        do { decoded = try JSONDecoder().decode(Response.self, from: data) }
        catch { throw JevError.decode(String(describing: error)) }

        var out: [String: Double] = [:]
        for (k, v) in decoded.answers ?? [:] {
            if let n = v.noul { out[k] = n }
        }
        return (out, Usage(
            inputTokens: decoded.usage?.input_tokens ?? 0,
            outputTokens: decoded.usage?.output_tokens ?? 0,
            model: decoded.model ?? model))
    }
}
