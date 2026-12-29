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
        /// Short English meaning in this sentence (the most common one when there is no sentence).
        let english: String
        /// Its 1-3 most common meanings in general, most common first.
        let meanings: [String]
        /// The fixed expression the word is part of in this sentence ("zin hebben in"), or "".
        let expression: String
        /// What that expression means, or "".
        let expressionEnglish: String
        /// word, expression, separableVerb or particle (matches `ItemKind`).
        let kind: String
        let cefr: String
        /// Meaning group, one of `Themes.all`.
        let theme: String

        /// The expression worth showing next to the word: nil when there is none or it is just the lemma.
        var shownExpression: String? {
            let expression = expression.trimmingCharacters(in: .whitespaces)
            guard !expression.isEmpty,
                  LearningItem.keyCandidates(expression).isDisjoint(with: LearningItem.keyCandidates(lemma))
            else { return nil }
            return expression
        }

        /// Worth a separate "in this sentence" line: there is an expression, or the word has
        /// several meanings and the sentence picks one.
        var showsMeaningHere: Bool {
            shownExpression != nil || meanings.filter { !$0.isEmpty }.count > 1
        }
    }

    private var cache: [String: Result] = [:]

    static let prompt = """
    A Dutch learner (English speaker, about A2) tapped one word in a Dutch sentence. Give:
    lemma: the word's dictionary form. Nouns with their article ("de zin", "het huis"), verbs as \
    the infinitive. If the word is part of a separable verb in this sentence ("belt ... op"), give \
    the full verb ("opbellen") and kind separableVerb.
    meanings: the lemma's 1-3 most common meanings in general, most common first, each 1-3 \
    English words ("sense", "sentence", "desire"). Only clearly different meanings.
    english: what the word means in THIS sentence (2-6 English words). If it is part of an \
    idiom (see expression) and has no meaning of its own there, give its literal meaning followed \
    by "(literally)", e.g. "holes (literally)" for "gaten" in "in de gaten houden".
    expression: if in this sentence the word is part of a fixed expression, collocation or idiom \
    ("zin hebben in" in "Ik heb er zin in", "op tijd" in "We zijn op tijd", "in de gaten houden"), \
    give that expression in its dictionary form, verbs in the infinitive. Otherwise "". Not the \
    separable verb that is already the lemma, and not just the noun with its article.
    expressionEnglish: what that expression means (2-6 English words), or "".
    kind: of the lemma: word, separableVerb or particle (expression only if the lemma is one).
    cefr: the CEFR level of the lemma (A1, A2, B1, B2 or C1).
    theme: the meaning group it belongs to most naturally, from the given list.
    If the sentence is empty, the learner typed the word or expression in a search: the lemma is \
    what they typed in its dictionary form (a typed expression stays the expression, kind \
    expression), english its most common meaning, expression "". If they typed an English \
    word, give the most common Dutch equivalent.
    """

    private static var schema: [String: Any] { [
        "type": "object", "additionalProperties": false,
        "required": ["lemma", "english", "meanings", "expression", "expressionEnglish", "kind", "cefr", "theme"],
        "properties": [
            "lemma": ["type": "string"],
            "english": ["type": "string"],
            "meanings": ["type": "array", "items": ["type": "string"]],
            "expression": ["type": "string"],
            "expressionEnglish": ["type": "string"],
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
            // An expression is looked up on its own: in its sentence the AI would gloss one of its words.
            let sentence = item.kind == .expression ? "" : item.examples.first?.dutch ?? ""
            guard let result = try? await lookup(token: item.dutch, sentence: sentence) else { return }
            Self.apply(result, to: item)
            try? context.save()
        }
    }
}
