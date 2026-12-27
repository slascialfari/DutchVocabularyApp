import Foundation
import Observation
import SwiftData

/// Writes practice exercises for tricky words (in the background, ahead of the lesson) and
/// word webs (on request). Exercises suit the word's type: a word web for concrete nouns,
/// a personal scenario for verbs, contrasts for adjectives, sentence completion for connectors,
/// tone in a mini-dialogue for modal particles, and whole chunks for expressions.
@MainActor
@Observable
final class DrillService {
    static let shared = DrillService()

    /// Keys of items whose exercise (or web) is being written.
    private(set) var loading: Set<String> = []
    private(set) var lastError: String?

    static let chunkSize = 8
    /// Familiar words sent along, most frequent first (for webs and plain surrounding words).
    static let knownLimit = 300
    /// The learner's own learning words, offered as wrong options (they confuse these).
    static let poolLimit = 40

    static let learner = "an English speaker, about A2, who lives in the Netherlands with a Dutch partner"

    static let drillPrompt = """
    You write ONE tap-only practice exercise per Dutch item for one learner: \(learner). \
    These are words the learner keeps getting wrong, so the exercise must make them retrieve \
    and use the word, and leave a memorable trace. Natural Netherlands Dutch (not Flemish); \
    everything else in the exercise simple (A1-A2, ideally words from KNOWN).

    First decide wordClass. Then choose the style that suits it (if lastStyle is given and
    another style also suits the word, vary):
    - concrete noun → web. The item sits in the middle; web = 5-6 nodes: 1-2 family words or
      compounds (tand → tandarts), 1 fixed phrase with the item (naar de tandarts gaan),
      1 place or situation where you meet it, and 2-3 words from KNOWN that are close in
      meaning or often appear with it; each node at most 3 words.
      link = family | phrase | situation | related | known.
      answer = the dutch of ONE node, the one most worth recalling (prefer a known or family
      node); the app hides it. distractors = 2 Dutch words that do NOT belong in this web but
      look plausible.
    - verb → gap, as a small scenario from the learner's own life (use ABOUT ME if given:
      partner, baby, work, home, the Dutch bureaucracy). Keep a separable verb together in the
      gap (infinitive after a modal or "te", or a subordinate clause).
    - adjective or adverb → gap that hinges on a contrast ("Het is niet makkelijk, het is
      echt ___."), or meaning with prompt "Which is the opposite of **x**?" and Dutch options.
    - connector or preposition → gap where the meaning of the clauses and the word order
      decide it; distractors are other connectors that would be grammatical but mean
      something else.
    - modal particle → meaning: text = a 2-line mini-dialogue ("A: … \\nB: …") with the
      particle in **bold**; prompt = "What does **x** add here?"; options = short English
      descriptions of tone or intent (e.g. "a friendly push", "surprise", "softening").
    - expression → order: text = the English meaning of the chunk in a situation; answer =
      the expression as one chunk (2-7 words, how it's actually said, no final punctuation);
      distractors = 0-2 single-word decoy tiles a learner might confuse in. Or meaning:
      text = a Dutch line using it; prompt "Where would you hear this?" or "What does it mean
      here?"; options in English.
    - anything else (abstract noun, pronoun, other) → gap.

    Rules for every exercise:
    - prompt: a short English instruction (under 10 words). For gap and order it must NOT
      contain the item or the answer (that gives it away): "Which word fits?", "Pick the
      verb that fits", "Build the expression". For meaning and web, put the item in **bold**
      ("What does **toch** add here?", "Which word belongs around **het water**?").
    - gap: text has exactly one "___" where the item goes, 6-14 words; answer = the exact
      words that fill it (inflected as needed). Only the answer may fit: the context makes it
      clear, and the two distractors are the same word class and the same form (so grammar
      doesn't give it away) but clearly wrong in this context. Never a synonym that would
      also fit.
    - Prefer distractors from POOL (the learner's own learning words: confusing them is the
      point) when they fit the rules; otherwise use common words.
    - english: a natural English translation of the complete Dutch sentence or line (with the
      answer in place); "" for web.
    - why: one short English sentence on why the answer is right (and, if useful, what the
      tempting wrong option would mean).
    - web is [] unless the style is web.
    - A different situation from every sentence in "previous".
    - Reread as a native speaker; it must make complete sense and sound natural.
    If askStyle is not empty, use that style.
    key: copy the input key exactly.
    """

    static let webPrompt = """
    You draw a word web to help one Dutch learner (\(learner)) remember a Dutch item. \
    Give 5-6 nodes around it: 1-2 family words or compounds, 1 fixed phrase with the item, \
    1 place or situation where you meet it, and 2-3 words from KNOWN that are close in meaning \
    or often appear with it (for an abstract word or expression: its opposite, a typical \
    partner word, a situation). link = family | phrase | situation | related | known. \
    english: 1-4 words. Natural Netherlands Dutch; nouns with their article.
    """

    private static let str: [String: Any] = ["type": "string"]
    private static var nodeSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["dutch", "english", "link"],
        "properties": ["dutch": str, "english": str,
                       "link": ["type": "string", "enum": ["family", "phrase", "situation", "related", "known"]]],
    ] }

    private static var drillSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["items"],
        "properties": ["items": [
            "type": "array",
            "items": [
                "type": "object", "additionalProperties": false,
                "required": ["key", "wordClass", "style", "prompt", "text", "english", "answer",
                             "distractors", "why", "web"],
                "properties": [
                    "key": str,
                    "wordClass": ["type": "string", "enum": WordClass.allCases.map(\.rawValue)],
                    "style": ["type": "string", "enum": DrillStyle.allCases.map(\.rawValue)],
                    "prompt": str, "text": str, "english": str, "answer": str,
                    "distractors": ["type": "array", "items": str],
                    "why": str,
                    "web": ["type": "array", "items": nodeSchema],
                ],
            ],
        ]],
    ] }

    private static var webSchema: [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["nodes"],
        "properties": ["nodes": ["type": "array", "items": nodeSchema]],
    ] }

    /// One item to write an exercise for.
    struct Request: Codable, Sendable {
        let key: String
        let item: String
        let meaning: String
        let kind: String
        let wordClass: String
        let lastStyle: String
        let previous: [String]
        /// Use this style if not empty (Simulator demos).
        var askStyle: String = ""
    }

    /// One written exercise.
    struct Written: Codable, Sendable {
        let key: String
        let wordClass: String
        let style: DrillStyle
        let prompt: String
        let text: String
        let english: String
        let answer: String
        let distractors: [String]
        let why: String
        let web: [WebNode]

        var drill: Drill {
            Drill(style: style, prompt: prompt, text: text, english: english, answer: answer,
                  distractors: distractors, why: why, web: web)
        }
    }

    // MARK: - Exercises

    /// Writes exercises for the given items that don't have one yet.
    func prepare(_ items: [LearningItem], context: ModelContext) async {
        guard let key = KeychainStore.loadKey() else { return }
        var seen = Set<String>()
        let todo = items.filter { $0.drill == nil && !loading.contains($0.key) && seen.insert($0.key).inserted }
        guard !todo.isEmpty else { return }
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        let shared = Self.sharedInput(all, aboutMe: UserDefaults.standard.string(forKey: DrillSettings.aboutMeKey) ?? "")
        loading.formUnion(todo.map(\.key))
        defer { loading.subtract(todo.map(\.key)) }

        let byKey = Dictionary(todo.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        guard let schema = try? JSONSerialization.data(withJSONObject: Self.drillSchema) else { return }
        let chunks = stride(from: 0, to: todo.count, by: Self.chunkSize).map {
            todo[$0..<min($0 + Self.chunkSize, todo.count)].map(\.drillRequest)
        }
        var failure: Error?
        await withTaskGroup(of: Result<[Written], Error>.self) { group in
            for chunk in chunks {
                group.addTask {
                    do { return .success(try await Self.write(chunk, shared: shared, schema: schema, key: key)) }
                    catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let written):
                    for w in written { if let item = byKey[w.key] { Self.apply(w, to: item) } }
                    try? context.save()
                case .failure(let error):
                    failure = error
                }
            }
        }
        lastError = failure?.localizedDescription
    }

    /// Stores a written exercise on its item (if it can be shown) and the word's type.
    static func apply(_ written: Written, to item: LearningItem) {
        if WordClass(rawValue: written.wordClass) != nil { item.wordClass = written.wordClass }
        let drill = written.drill.withSafePrompt(item: item.dutch)
        guard drill.isValid else { return }
        item.drill = drill
        if drill.style == .web, item.wordWeb == nil { item.wordWeb = drill.web }
    }

    struct SharedInput: Encodable, Sendable {
        let aboutMe: String
        let known: [String]
        let pool: [String]
    }

    /// What every request shares: the learner's note, familiar words and confusable words.
    static func sharedInput(_ all: [LearningItem], aboutMe: String, now: Date = .now) -> SharedInput {
        let known = all.filter { $0.isFamiliar(now: now) }
            .sorted { $0.frequencyRank < $1.frequencyRank }
            .prefix(knownLimit).map(\.dutch)
        let pool = all.filter { $0.status == .learning && $0.hasBeenReviewed }
            .sorted { ($1.isTricky ? 1 : 0, $1.lapses) < ($0.isTricky ? 1 : 0, $0.lapses) }
            .prefix(poolLimit).map(\.dutch)
        return SharedInput(aboutMe: aboutMe.trimmingCharacters(in: .whitespacesAndNewlines),
                           known: Array(known), pool: Array(pool))
    }

    nonisolated static func write(_ requests: [Request], shared: SharedInput, schema: Data,
                                  key: String) async throws -> [Written] {
        struct Input: Encodable { let aboutMe: String; let known: [String]; let pool: [String]; let items: [Request] }
        let input = Input(aboutMe: shared.aboutMe, known: shared.known, pool: shared.pool, items: requests)
        let user = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        struct Items: Decodable { let items: [Written] }
        let result: Items = try await OpenAIClient.structured(
            system: drillPrompt, user: user, name: "exercises",
            schema: schema, key: key, effort: "medium")
        return result.items
    }

    // MARK: - Word web

    /// Draws the item's word web (once) and stores it on the item.
    func web(for item: LearningItem, context: ModelContext) async throws {
        guard item.wordWeb == nil, !loading.contains(item.key) else { return }
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        loading.insert(item.key)
        defer { loading.remove(item.key) }
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        let shared = Self.sharedInput(all, aboutMe: "")
        struct Input: Encodable { let item: String; let meaning: String; let known: [String] }
        let user = String(decoding: try JSONEncoder().encode(
            Input(item: item.dutch, meaning: item.english, known: shared.known)), as: UTF8.self)
        struct Nodes: Decodable { let nodes: [WebNode] }
        let result: Nodes = try await OpenAIClient.structured(
            system: Self.webPrompt, user: user, name: "word_web",
            schema: try JSONSerialization.data(withJSONObject: Self.webSchema), key: key)
        item.wordWeb = Array(result.nodes.prefix(6))
        try? context.save()
    }
}

extension LearningItem {
    var drillRequest: DrillService.Request {
        var request = DrillService.Request(
            key: key, item: dutch, meaning: english, kind: kind.rawValue,
            wordClass: wordClass, lastStyle: lastDrillStyle,
            previous: Array(Set(pastSentences + examples.prefix(1).map(\.dutch))))
        #if DEBUG
        // `-drillStyle gap|meaning|order|web`: ask for that style (Simulator demos).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-drillStyle"), i + 1 < args.count { request.askStyle = args[i + 1] }
        #endif
        return request
    }
}
