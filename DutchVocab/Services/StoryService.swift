import Foundation
import Observation
import SwiftData

/// Writes short stories and dialogues from the learner's known words (S3).
@MainActor
@Observable
final class StoryService {
    static let shared = StoryService()

    private(set) var isWriting = false
    private(set) var lastError: String?

    /// Most frequent familiar (green or yellow) words sent to the model.
    static let knownWordLimit = 1200
    static let targetCount = 3

    static let prompt = """
    You write graded reading texts for one Dutch learner: an English speaker who lives in the \
    Netherlands with a Dutch partner. Each text should feel like a real piece of Dutch the \
    learner could meet in daily life, made readable for their level.

    Priorities, in this order:
    1. It makes complete sense. A native speaker would find it natural and believable: a real
       situation, consistent people and facts, every sentence following logically from the one
       before, and a clear point (something happens, gets decided or gets solved). Nothing
       absurd, no random details, no English words.
    2. It fits the LEVEL (length, sentence length, grammar, how much is implied).
    3. Mostly familiar words. Build it as far as you can from the KNOWN words (any inflected
       form) and common function words. When the text needs a word that is not in KNOWN, use
       the plain, common word a native speaker would use; the learner can tap it. Aim for
       roughly 90-95% known words, but never twist the meaning or the situation to avoid a
       new word, and never drag in a KNOWN word just because it is on the list.
    4. TARGET words (being learned): use each where it fits naturally, in its normal meaning.
       Leave a target out rather than force it into a sentence where it would sound odd.

    Work like a writer: first decide who, where, what they want, what happens and how it ends.
    Write it. Then reread it as a native speaker and an editor, and fix anything unnatural,
    illogical or inconsistent before answering.

    Natural Netherlands Dutch (not Flemish). Stick to the given SETTING.
    Formats:
    - story: third-person narration; EVERY speaker field is the empty string (speech goes in
      quotes inside the narration); 1-3 sentences per line.
    - dialogue: 2-3 people with Dutch first names, one line per turn, real spoken Dutch.
    - message: a WhatsApp chat, email or letter as people really write them (greeting,
      sign-off); speaker = the sender's first name for a chat, the empty string for an email
      or letter (one paragraph per line).
    - news: a short local news article as on nu.nl or regional news: who, what, where, when,
      a quote from someone involved; EVERY speaker field is the empty string; one paragraph
      per line.
    title: a short Dutch title; titleEnglish: its translation.
    glossary: one entry for EVERY distinct word form in the text (including the title):
      form = the word as written, lowercased, without punctuation;
      lemma = dictionary form, nouns with their article ("de afspraak"), verbs in the infinitive;
      english = its meaning in this context (1-4 words);
      isName = true for names of people, places, streets, brands and organisations, else false.
    targetsUsed: the TARGET words you used, exactly as given.
    questions: exactly 2 multiple-choice comprehension questions in English about the content,
      3 options each, answerIndex = index of the correct option.
    """

    private static var schema: [String: Any] {
        let str: [String: Any] = ["type": "string"]
        return [
            "type": "object", "additionalProperties": false,
            "required": ["title", "titleEnglish", "lines", "glossary", "targetsUsed", "questions"],
            "properties": [
                "title": str, "titleEnglish": str,
                "lines": ["type": "array", "items": [
                    "type": "object", "additionalProperties": false, "required": ["speaker", "text"],
                    "properties": ["speaker": str, "text": str],
                ]],
                "glossary": ["type": "array", "items": [
                    "type": "object", "additionalProperties": false, "required": ["form", "lemma", "english", "isName"],
                    "properties": ["form": str, "lemma": str, "english": str, "isName": ["type": "boolean"]],
                ]],
                "targetsUsed": ["type": "array", "items": str],
                "questions": ["type": "array", "items": [
                    "type": "object", "additionalProperties": false,
                    "required": ["question", "options", "answerIndex"],
                    "properties": ["question": str, "options": ["type": "array", "items": str],
                                   "answerIndex": ["type": "integer"]],
                ]],
            ],
        ]
    }

    /// Writes a story and saves it. Returns nil (with `lastError` set) on failure.
    @discardableResult
    func write(setting: StorySetting, format: StoryFormat, context: ModelContext) async -> Story? {
        guard !isWriting else { return nil }
        guard let key = KeychainStore.loadKey() else {
            lastError = OpenAIError.noKey.localizedDescription
            return nil
        }
        isWriting = true
        defer { isWriting = false }

        let items = (try? context.fetch(FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)]))) ?? []
        let (known, targets) = Self.words(from: items)
        let level = ReadingLevel.forFamiliar(Self.familiarKeys(items).count)
        var recent = FetchDescriptor<Story>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        recent.fetchLimit = 4
        let recentSettings = ((try? context.fetch(recent)) ?? []).compactMap { StorySetting(rawValue: $0.settingRaw) }
        let place = StorySetting.resolved(setting, avoiding: recentSettings)
        let user = """
        FORMAT: \(format.rawValue)
        SETTING: \(place.prompt)
        LEVEL: \(level.prompt)
        TARGET words: \(targets.joined(separator: ", "))
        KNOWN words: \(known.joined(separator: ", "))
        """
        do {
            let content: StoryContent = try await OpenAIClient.structured(
                system: Self.prompt, user: user, name: "story",
                schema: try JSONSerialization.data(withJSONObject: Self.schema), key: key,
                effort: "medium")
            let story = Story(setting: place, format: format, content: content, level: level)
            context.insert(story)
            try? context.save()
            lastError = nil
            return story
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Deletes texts written before graded reading (no level stored): the old prompt
    /// produced texts that often didn't make sense.
    static func removeTextsWithoutLevel(in context: ModelContext) {
        let old = (try? context.fetch(FetchDescriptor<Story>(predicate: #Predicate { $0.levelRaw == "" }))) ?? []
        guard !old.isEmpty else { return }
        old.forEach(context.delete)
        try? context.save()
    }

    /// Keeps one unread story ready, written in the background.
    func prepareIfNeeded(context: ModelContext) async {
        var unread = FetchDescriptor<Story>(predicate: #Predicate { !$0.isRead })
        unread.fetchLimit = 1
        guard KeychainStore.loadKey() != nil, ((try? context.fetch(unread)) ?? []).isEmpty else { return }
        let format = StoryFormat.allCases.randomElement() ?? .story
        await write(setting: .random, format: format, context: context)
    }

    /// Keys of cards that are green or yellow on the map: the vocabulary texts are built from.
    static func familiarKeys(_ items: [LearningItem], now: Date = .now) -> Set<String> {
        Set(items.filter { $0.isFamiliar(now: now) }.map(\.key))
    }

    /// Familiar words (most frequent first) and a few learning words to practise.
    static func words(from items: [LearningItem], now: Date = .now) -> (known: [String], targets: [String]) {
        // Learning words already practised at least once: sticky ones (missed 2+ times) first,
        // then soonest due.
        let targetItems = items
            .filter { $0.status == .learning && $0.hasBeenReviewed }
            .sorted { ($1.lapses, $0.dueDate ?? .distantPast) < ($0.lapses, $1.dueDate ?? .distantPast) }
            .prefix(targetCount)
        let targetKeys = Set(targetItems.map(\.key))
        let known = items
            .filter { $0.isFamiliar(now: now) && !targetKeys.contains($0.key) }
            .prefix(knownWordLimit)
            .map(\.dutch)
        return (Array(known), targetItems.map(\.dutch))
    }
}

extension LearningItem {
    /// Finds the deck item for a story word's lemma ("afspraak", "de afspraak", "ik heb er zin in").
    static func match(lemma: String, in items: [LearningItem]) -> LearningItem? {
        let candidates = keyCandidates(lemma)
        return items.first { candidates.contains($0.key) }
    }

    /// Deck keys a lemma could have: as given, without its article, or with de/het.
    static func keyCandidates(_ lemma: String) -> Set<String> {
        let key = lemma.lowercased().trimmingCharacters(in: .whitespaces)
        let bare = ["de ", "het ", "een "].reduce(key) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        return [key, bare, "de " + bare, "het " + bare]
    }

    /// Green or yellow on the map (known, not proven yet, fading or solid).
    func isFamiliar(now: Date = .now) -> Bool {
        let state = mapState(now: now)
        return state.isGreen || state == .fading
    }

    /// "Didn't know this one": back into lessons as a new card.
    func markNotKnown(now: Date = .now) {
        status = .learning
        dueDate = now
        intervalDays = 0
        repetitions = 0
        firstReviewedAt = nil
        lastReviewedAt = nil
        if checkedAt == nil { checkedAt = now }
    }
}
