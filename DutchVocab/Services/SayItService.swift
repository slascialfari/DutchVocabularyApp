import Foundation
import Observation
import SwiftData

/// Writes Say it questions ahead of the session and checks answers.
@MainActor
@Observable
final class SayItService {
    static let shared = SayItService()

    /// Keys whose question is being written.
    private(set) var loading: Set<String> = []

    static let chunkSize = 8

    static let promptPrompt = """
    For each Dutch item, write one recall prompt for a learner (English speaker, about A2, living \
    in the Netherlands). The learner sees only the English title and a Dutch question, and must \
    answer in Dutch using the item.
    title: the item's meaning in English, short, in sentence case (only the first letter capital), as the learner would look for it \
      ("To keep track", "To take", "To look forward to"); never Dutch.
    question: one short, natural everyday question in simple Dutch (A1-A2, 5-12 words) that a \
      person would naturally answer with the item in the meaning of the title. It must NOT contain \
      the item, its verb or its stem. Everyday life: home, work, shopping, friends, plans, \
      travel, weather, appointments. Vary the situation, and avoid those in "previous".
    questionEnglish: a natural English translation of the question.
    model: a short natural answer (5-12 words, A2) that uses the item.
    key: copy the input key exactly.
    """

    static let checkPrompt = """
    A Dutch learner (English speaker, about A2) practises recalling one Dutch item by answering a \
    question in Dutch. The only goal is remembering the item: ignore grammar, word order, spelling \
    and every other mistake.
    used: true if the answer contains the item in any form: conjugated, past tense, participle, a \
      separable verb split ("ik houd het bij" uses bijhouden), or with an obvious typo ("bijhoden"). \
      A different word with the same meaning does NOT count.
    corrected: the learner's answer rewritten as correct, natural Netherlands Dutch, keeping what \
      they meant as closely as possible and using the item. If they didn't use it, rewrite their \
      idea with it; if the answer is empty or unrelated, give a short answer to the question with it.
    target: the item exactly as it appears in corrected (for a split verb, the part with the verb).
    note: at most one short English sentence about the item only (how it splits, its past form, \
      a typo in it), or "" if there's nothing useful. Never comment on other mistakes.
    """

    private static let str: [String: Any] = ["type": "string"]

    private static var promptSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["items"],
        "properties": ["items": [
            "type": "array",
            "items": [
                "type": "object", "additionalProperties": false,
                "required": ["key", "title", "question", "questionEnglish", "model"],
                "properties": ["key": str, "title": str, "question": str, "questionEnglish": str, "model": str],
            ],
        ]],
    ] }

    private static var checkSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["used", "corrected", "target", "note"],
        "properties": ["used": ["type": "boolean"], "corrected": str, "target": str, "note": str],
    ] }

    struct Request: Codable, Sendable {
        let key: String
        let item: String
        let meaning: String
        let kind: String
        let previous: [String]
    }

    struct Written: Codable, Sendable {
        let key: String
        let title: String
        let question: String
        let questionEnglish: String
        let model: String
    }

    /// Writes questions for the items that don't have one yet.
    func prepare(_ items: [LearningItem], context: ModelContext) async {
        guard let key = KeychainStore.loadKey() else { return }
        var seen = Set<String>()
        let todo = items.filter { $0.sayItPrompt == nil && !loading.contains($0.key) && seen.insert($0.key).inserted }
        guard !todo.isEmpty, let schema = try? JSONSerialization.data(withJSONObject: Self.promptSchema) else { return }
        loading.formUnion(todo.map(\.key))
        defer { loading.subtract(todo.map(\.key)) }
        let byKey = Dictionary(todo.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let chunks = stride(from: 0, to: todo.count, by: Self.chunkSize).map {
            todo[$0..<min($0 + Self.chunkSize, todo.count)].map {
                Request(key: $0.key, item: $0.dutch, meaning: $0.english, kind: $0.kind.rawValue,
                        previous: Array($0.pastSentences.suffix(6)))
            }
        }
        await withTaskGroup(of: [Written].self) { group in
            for chunk in chunks {
                group.addTask { (try? await Self.write(chunk, schema: schema, key: key)) ?? [] }
            }
            for await written in group {
                for w in written {
                    guard let item = byKey[w.key], !w.question.isEmpty, !w.title.isEmpty else { continue }
                    item.sayItPrompt = SayItPrompt(title: w.title, question: w.question,
                                                   questionEnglish: w.questionEnglish, model: w.model)
                }
                try? context.save()
            }
        }
    }

    nonisolated static func write(_ requests: [Request], schema: Data, key: String) async throws -> [Written] {
        struct Input: Encodable { let items: [Request] }
        struct Items: Decodable { let items: [Written] }
        let user = String(decoding: try JSONEncoder().encode(Input(items: requests)), as: UTF8.self)
        let result: Items = try await OpenAIClient.structured(
            system: promptPrompt, user: user, name: "say_it_prompts", schema: schema, key: key)
        return result.items
    }

    /// Reads an answer. Without the AI, a local check finds the word and nothing is corrected.
    func check(_ answer: String, for item: LearningItem) async -> SayItCheck {
        let local = SayItCheck(used: SayItMatcher.uses(item.dutch, in: answer),
                               corrected: item.sayItPrompt?.model ?? "", target: item.dutch, note: "")
        guard let key = KeychainStore.loadKey(),
              let schema = try? JSONSerialization.data(withJSONObject: Self.checkSchema) else { return local }
        struct Input: Encodable { let item: String; let meaning: String; let question: String; let answer: String }
        let input = Input(item: item.dutch, meaning: item.english, question: item.sayItPrompt?.question ?? "",
                          answer: answer)
        do {
            let user = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
            let result: SayItCheck = try await OpenAIClient.structured(
                system: Self.checkPrompt, user: user, name: "say_it_check", schema: schema, key: key)
            return result
        } catch {
            return local
        }
    }
}
