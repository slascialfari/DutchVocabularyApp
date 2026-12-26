import Foundation
import SwiftData

/// Looks up a tapped word in its sentence (S7): dictionary form and meaning in context.
/// Stories come with a glossary; lesson and Check sentences use this instead.
@MainActor
final class WordLookup {
    static let shared = WordLookup()

    struct Result: Codable, Hashable {
        /// Dictionary form: nouns with de/het, a split separable verb as its full infinitive.
        let lemma: String
        /// Short English meaning in this sentence.
        let english: String
        /// word, expression, separableVerb or particle (matches `ItemKind`).
        let kind: String
        let cefr: String
        /// Meaning group, one of `Themes.all`.
        let theme: String
    }

    private var cache: [String: Result] = [:]

    static let prompt = """
    A Dutch learner (English speaker, about A2) tapped one word in a Dutch sentence. Give:
    lemma: its dictionary form. Nouns with their article ("de afspraak", "het huis"). Verbs as \
    the infinitive. If the word is part of a separable verb in this sentence ("belt ... op"), give \
    the full verb ("opbellen") and kind separableVerb. If it only makes sense as part of a fixed \
    expression here ("zin" in "ik heb er zin in"), give the expression and kind expression.
    english: a short English meaning as used in this sentence (2-6 words).
    kind: word, expression, separableVerb or particle.
    cefr: the CEFR level of the lemma (A1, A2, B1, B2 or C1).
    theme: the meaning group it belongs to most naturally, from the given list.
    If the sentence is empty, the learner typed the word or expression in a search: give its \
    most common meaning. If they typed an English word, give the most common Dutch equivalent.
    """

    private static var schema: [String: Any] { [
        "type": "object", "additionalProperties": false,
        "required": ["lemma", "english", "kind", "cefr", "theme"],
        "properties": [
            "lemma": ["type": "string"],
            "english": ["type": "string"],
            "kind": ["type": "string", "enum": ["word", "expression", "separableVerb", "particle"]],
            "cefr": ["type": "string", "enum": ["A1", "A2", "B1", "B2", "C1"]],
            "theme": ["type": "string", "enum": Themes.all],
        ],
    ] }

    func lookup(token: String, sentence: String) async throws -> Result {
        let word = StoryContent.normalise(token)
        let cacheKey = word + "|" + sentence
        if let hit = cache[cacheKey] { return hit }
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        struct Input: Encodable { let word: String; let sentence: String }
        let user = String(decoding: try JSONEncoder().encode(Input(word: word, sentence: sentence)), as: UTF8.self)
        let result: Result = try await OpenAIClient.structured(
            system: Self.prompt, user: user, name: "gloss",
            schema: try JSONSerialization.data(withJSONObject: Self.schema), key: key)
        cache[cacheKey] = result
        return result
    }

    /// Fills level, type and theme of a word the learner added.
    static func apply(_ result: Result, to item: LearningItem) {
        item.cefr = result.cefr
        if let kind = ItemKind(rawValue: result.kind) { item.kind = kind }
        item.theme = result.theme
    }

    /// Words the learner added that still lack a level or theme (added from a story, or before
    /// themes existed) get one, one lookup at a time. Stops at the first error (no key, offline).
    func enrichUserWords(in context: ModelContext) async {
        guard KeychainStore.loadKey() != nil else { return }
        let missing = ((try? context.fetch(FetchDescriptor<LearningItem>(
            predicate: #Predicate { $0.isUserAdded }))) ?? [])
            .filter { $0.cefr == "–" || $0.theme.isEmpty }
        for item in missing {
            guard let result = try? await lookup(token: item.dutch, sentence: item.examples.first?.dutch ?? "") else { return }
            Self.apply(result, to: item)
            try? context.save()
        }
    }
}
