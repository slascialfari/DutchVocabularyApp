import Foundation
import Observation

/// A short AI explanation of a word, expression, separable verb or particle, kept on the card.
struct ItemExplanation: Codable, Hashable {
    /// Word-by-word English ("voor elkaar" → "for each other"); "" for a simple word with no parts.
    var literal: String
    /// Why it means what it means.
    var why: String
    /// How it differs from a look-alike; "" when there is none.
    var contrast: String
    /// A memory hook.
    var hook: String
}

/// Explains items whose meaning isn't the sum of their words, so they stick.
@MainActor
@Observable
final class ExplainService {
    static let shared = ExplainService()

    private(set) var loading: Set<String> = []

    static let prompt = """
    A Dutch learner (English speaker, about A2) wants to understand a Dutch word, expression, \
    separable verb or particle so it sticks. Be brief, concrete and correct.
    literal: a word-by-word or part-by-part English rendering ("voor elkaar" → "for each other",
      "ziekenhuis" → "sick-house"); the empty string for a simple word with no parts.
    why: 1-2 short sentences on why it means what it means: the logic or image behind it, or
      what each part contributes; for a simple word, how it is used and where it differs from
      the English. Plain English, no grammar jargon.
    contrast: if a look-alike could confuse the learner (the bare word, a near-identical
      phrase, the same verb without its particle), one short sentence telling them apart, with
      both in Dutch; otherwise the empty string.
    hook: one short memory hook (an image, a link to English, or a mini example situation).
    You may put Dutch words in **bold**. Only state things you are sure are true of standard
    Netherlands Dutch; don't invent etymology.
    """

    private static var schema: [String: Any] { [
        "type": "object", "additionalProperties": false,
        "required": ["literal", "why", "contrast", "hook"],
        "properties": [
            "literal": ["type": "string"], "why": ["type": "string"],
            "contrast": ["type": "string"], "hook": ["type": "string"],
        ],
    ] }

    /// Whether a lesson card gets the "Explain this" button: anything that isn't a plain word.
    /// (In the network every word can be explained.)
    static func offers(_ item: LearningItem) -> Bool { item.kind != .word }

    /// One question and answer in a chat about an explanation. Kept only while the card is open.
    struct ChatTurn: Hashable, Sendable, Codable {
        let question: String
        let answer: String
    }

    static let chatPrompt = """
    A Dutch learner (English speaker, about A2) has read a short explanation of a Dutch item and \
    asks a follow-up question. Answer it directly and briefly (at most 80 words), in plain English \
    with no grammar jargon; give a short Dutch example when it helps. Put Dutch words in **bold**. \
    Stay with standard Netherlands Dutch and say so plainly if you aren't sure.
    """

    /// Answers a follow-up question about the item's explanation (one call; nothing is stored).
    func ask(_ question: String, about item: LearningItem, history: [ChatTurn]) async throws -> String {
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        struct Input: Encodable {
            let item: String; let meaning: String; let kind: String; let example: String
            let explanation: ItemExplanation?; let earlier: [ChatTurn]; let question: String
        }
        struct Answer: Codable { let answer: String }
        let input = Input(item: item.dutch, meaning: item.english, kind: item.kind.rawValue,
                          example: item.examples.first?.dutch ?? "", explanation: item.explanation,
                          earlier: Array(history.suffix(6)), question: question)
        let user = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["answer"],
            "properties": ["answer": ["type": "string"]],
        ]
        let result: Answer = try await OpenAIClient.structured(
            system: Self.chatPrompt, user: user, name: "answer",
            schema: try JSONSerialization.data(withJSONObject: schema), key: key)
        return result.answer
    }

    /// Explains the item (once) and stores the explanation on it.
    func explain(_ item: LearningItem) async throws {
        guard item.explanation == nil, !loading.contains(item.key) else { return }
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        loading.insert(item.key)
        defer { loading.remove(item.key) }
        struct Input: Encodable { let item: String; let kind: String; let meaning: String; let example: String }
        let input = Input(item: item.dutch, kind: item.kind.rawValue, meaning: item.english,
                          example: item.examples.first?.dutch ?? "")
        let user = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        let result: ItemExplanation = try await OpenAIClient.structured(
            system: Self.prompt, user: user, name: "explanation",
            schema: try JSONSerialization.data(withJSONObject: Self.schema), key: key)
        item.explanation = result
    }
}
