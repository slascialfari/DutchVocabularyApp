import Foundation

/// One item to write a fresh sentence for.
struct SentenceRequest: Codable, Sendable {
    let key: String
    let item: String
    let meaning: String
    let previous: [String]
}

/// A fresh sentence returned by the model.
struct GeneratedSentence: Codable, Sendable {
    let key: String
    let dutch: String
    let english: String
    let target: String
}

enum OpenAIError: LocalizedError {
    case noKey
    case http(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .noKey: "No OpenAI key saved."
        case .http(401, _): "The key was rejected. Check that it is correct and not revoked."
        case .http(429, _): "Rate limit or no credit left. Check billing on platform.openai.com."
        case .http(let code, let message): "OpenAI error \(code): \(message)"
        case .badResponse: "Unexpected response from OpenAI."
        }
    }
}

/// Envelope of a chat-completion response.
private struct Completion: Decodable {
    struct Choice: Decodable { struct Message: Decodable { let content: String? }; let message: Message }
    let choices: [Choice]
}

/// Minimal OpenAI Chat Completions client with JSON-schema structured output.
enum OpenAIClient {
    static let model = "gpt-5.5"

    static let sentencePrompt = """
    You write fresh example sentences for one Dutch learner: English speaker, about A2, \
    lives in the Netherlands. The learner sees ONLY the sentence on a flashcard: no story, \
    no earlier sentence, no picture.

    For each input item:
    scene: first picture one concrete, ordinary moment in which a Dutch person would really
      use this item, in its most typical use: who says it, to whom, where and why (one short
      English line). Across the batch, use many different everyday situations (shops, work,
      weather, transport, home, friends, health, admin, food…), but never bend an item into a
      situation where people wouldn't really use it.
    dutch: ONE sentence from that scene:
    - natural spoken Netherlands Dutch (not Flemish), 6-14 words;
    - the other words simple (A1-A2) so the item is the only possible difficulty;
    - the item in the given meaning; inflect or split it as Dutch requires;
    - it must be fully understandable on its own: the sentence itself says what the situation
      is, so the meaning of the item can be guessed from it. No "het", "dat", "die", "hij",
      "zij" or "ook" pointing at something the sentence doesn't name; no reply to an unseen
      question. Two short clauses are fine when they set the scene ("De trein is weg, maar
      we nemen de volgende.");
    - every part must fit together logically: a reader should never wonder why those things
      are in one sentence;
    - a different situation and sentence structure from every sentence in "previous";
    - no English words.
    Before answering, read each sentence as a native speaker who sees nothing else. If it
    sounds odd, forced or needs more context, write a better one.
    english: a natural English translation.
    target: the exact characters of the item as they appear in your sentence \
    (for a split separable verb, the conjugated verb part only).
    key: copy the input key exactly.
    """

    private static var sentenceSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["items"],
        "properties": ["items": [
            "type": "array",
            "items": [
                "type": "object", "additionalProperties": false,
                "required": ["key", "scene", "dutch", "english", "target"],
                "properties": [
                    "key": ["type": "string"], "scene": ["type": "string"], "dutch": ["type": "string"],
                    "english": ["type": "string"], "target": ["type": "string"],
                ],
            ],
        ]],
    ] }

    static func freshSentences(for requests: [SentenceRequest], key: String) async throws -> [GeneratedSentence] {
        let lines = try requests.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        struct Items: Decodable { let items: [GeneratedSentence] }
        let result: Items = try await structured(
            system: sentencePrompt, user: lines.joined(separator: "\n"),
            name: "sentences", schema: try JSONSerialization.data(withJSONObject: sentenceSchema), key: key,
            effort: "medium")
        return result.items
    }

    /// One chat completion whose reply must match `schema` (JSON Schema as JSON data), decoded as `T`.
    static func structured<T: Decodable>(
        system: String, user: String, name: String, schema: Data, key: String,
        effort: String = "low"
    ) async throws -> T {
        let schema = try JSONSerialization.jsonObject(with: schema)
        let body: [String: Any] = [
            "model": model,
            "reasoning_effort": effort,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": name, "strict": true, "schema": schema],
            ],
        ]
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
        return try decodeContent(data)
    }

    /// Decodes the message content of a chat-completion response as `T`.
    static func decodeContent<T: Decodable>(_ data: Data) throws -> T {
        guard let content = try JSONDecoder().decode(Completion.self, from: data).choices.first?.message.content else {
            throw OpenAIError.badResponse
        }
        return try JSONDecoder().decode(T.self, from: Data(content.utf8))
    }

    /// Decodes a chat-completion response whose message content is `{"items": [...]}`.
    static func decodeSentences(_ data: Data) throws -> [GeneratedSentence] {
        struct Items: Decodable { let items: [GeneratedSentence] }
        let items: Items = try decodeContent(data)
        return items.items
    }

    /// Cheap call that verifies the key works.
    /// Meaning vector of a short text (same model and size as the shipped network vectors).
    static func embedding(_ text: String, key: String) async throws -> [Float] {
        guard let first = try await embeddings([text], key: key).first else { throw OpenAIError.badResponse }
        return first
    }

    /// Meaning vectors of several texts in one call, in order.
    static func embeddings(_ texts: [String], key: String) async throws -> [[Float]] {
        let body: [String: Any] = ["model": "text-embedding-3-small", "dimensions": 512, "input": texts]
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/embeddings")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]], rows.count == texts.count else { throw OpenAIError.badResponse }
        return try rows.sorted { ($0["index"] as? Int ?? 0) < ($1["index"] as? Int ?? 0) }.map { row in
            guard let vector = row["embedding"] as? [NSNumber] else { throw OpenAIError.badResponse }
            return vector.map(\.floatValue)
        }
    }

    static func testKey(_ key: String) async throws {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw OpenAIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String } ?? ""
            throw OpenAIError.http(http.statusCode, String(message.prefix(200)))
        }
    }
}
