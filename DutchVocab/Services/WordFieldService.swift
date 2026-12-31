import Foundation
import Observation

/// N10: a word's field, kept on its card. For each context the word is used in (lang: "Size of a
/// person or thing", "Time"), what to describe with it, the phrases it lives in and the actions
/// that go with it, in everyday Dutch, including words that aren't in my list yet.
struct WordField: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        /// Dictionary form; nouns with their article.
        var dutch: String
        var english: String
    }

    struct Context: Codable, Hashable, Sendable {
        /// A short English name for the situation.
        var name: String
        var describe: [Entry]
        var phrases: [Entry]
        var actions: [Entry]

        func entries(_ group: LinkGroup) -> [Entry] {
            switch group {
            case .describe: describe
            case .phrases: phrases
            case .actions: actions
            case .memory: []
            }
        }
    }

    var contexts: [Context]

    /// The three groups a field has, in the order the card shows them.
    static let groups: [LinkGroup] = [.describe, .phrases, .actions]
}

@MainActor
@Observable
final class WordFieldService {
    static let shared = WordFieldService()

    private(set) var loading: Set<String> = []

    static let prompt = """
    A Dutch learner (English speaker, about A2, living in the Netherlands) wants to learn the words \
    that go around one Dutch word, grouped by the situations it is used in.
    contexts: 1 to 3 situations the word is really used in, most common first (for "lang": \
      "Size of a person or thing", "Time"). name: at most 5 English words. A simple word with \
      one use gets one context.
    For each context, up to 5 of each, everyday and correct for standard Netherlands Dutch:
      describe: describing words (adjectives, adverbs) used with it in that situation, or for a \
        describing word, the ones on the same scale and its opposite; or, for a describing word, \
        the nouns it typically describes. No intensifiers (heel, erg, zeer, echt).
      phrases: fixed expressions, collocations or compounds containing the word, written out in full.
      actions: verbs (infinitive) or verb phrases that go with it in that situation.
    A group may be empty when nothing natural fits. Nouns with de/het. english: 1-4 words.
    Prefer words from mine (the learner's list) where they fit, but add others freely.
    Never repeat the word itself as an entry.
    """

    private static var schema: [String: Any] {
        let entry: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["dutch", "english"],
            "properties": ["dutch": ["type": "string"], "english": ["type": "string"]],
        ]
        let list: [String: Any] = ["type": "array", "items": entry]
        let context: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["name", "describe", "phrases", "actions"],
            "properties": ["name": ["type": "string"], "describe": list, "phrases": list, "actions": list],
        ]
        return [
            "type": "object", "additionalProperties": false, "required": ["contexts"],
            "properties": ["contexts": ["type": "array", "items": context]],
        ]
    }

    /// Builds the item's field (once) and stores it on the card. `mine`: words of my network
    /// near it, which the AI reuses where they fit.
    func build(_ item: LearningItem, mine: [String]) async throws {
        guard item.wordField == nil, !loading.contains(item.key) else { return }
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        loading.insert(item.key)
        defer { loading.remove(item.key) }
        struct Input: Encodable { let word: String; let meaning: String; let kind: String; let mine: [String] }
        let input = Input(word: item.dutch, meaning: item.english, kind: item.kind.rawValue, mine: Array(mine.prefix(60)))
        let user = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        let result: WordField = try await OpenAIClient.structured(
            system: Self.prompt, user: user, name: "word_field",
            schema: try JSONSerialization.data(withJSONObject: Self.schema), key: key)
        item.wordField = Self.cleaned(result, word: item.dutch)
    }

    /// At most 3 contexts and 5 per group, no empty contexts, never the word itself, no repeats.
    nonisolated static func cleaned(_ field: WordField, word: String) -> WordField {
        let own = WordNetwork.bare(word)
        var contexts: [WordField.Context] = []
        for var context in field.contexts.prefix(3) {
            var seen: Set<String> = [own]
            func keep(_ list: [WordField.Entry]) -> [WordField.Entry] {
                list.filter { entry in
                    let bare = WordNetwork.bare(entry.dutch.trimmingCharacters(in: .whitespaces))
                    return !bare.isEmpty && seen.insert(bare).inserted
                }
                .prefix(5).map { $0 }
            }
            context.describe = keep(context.describe)
            context.phrases = keep(context.phrases)
            context.actions = keep(context.actions)
            if !(context.describe.isEmpty && context.phrases.isEmpty && context.actions.isEmpty) {
                contexts.append(context)
            }
        }
        return WordField(contexts: contexts)
    }
}
