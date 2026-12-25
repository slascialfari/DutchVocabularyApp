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

    /// Most frequent known words sent to the model (keeps the request small).
    static let knownWordLimit = 400
    static let targetCount = 3

    static let prompt = """
    You write short reading texts for one Dutch learner: English speaker, about A2, lives in \
    the Netherlands with a Dutch partner. Stick to the given SETTING.

    Write one text in natural spoken Netherlands Dutch (not Flemish), 120-160 words:
    - Build it almost entirely (at least 95% of words) from the KNOWN words, in any inflected
      form, plus very basic function words (de, het, een, en, ik, je, is, ...).
    - Use each TARGET word at least once; these are the words being learned.
    - Short sentences, everyday situations, a small story arc or a natural conversation.
    - For a dialogue: 2-3 speakers with Dutch first names; one line per turn.
      For a story: third-person narration; EVERY speaker field must be the empty string
      (any speech goes in quotes inside the narration), 1-2 sentences per line.
    title: a short Dutch title; titleEnglish: its translation.
    glossary: one entry for EVERY distinct word form in the text (including the title):
      form = the word as written, lowercased, without punctuation;
      lemma = dictionary form, nouns with their article ("de afspraak"), verbs in the infinitive;
      english = its meaning in this context (1-4 words).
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
                    "type": "object", "additionalProperties": false, "required": ["form", "lemma", "english"],
                    "properties": ["form": str, "lemma": str, "english": str],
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
        var recent = FetchDescriptor<Story>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        recent.fetchLimit = 4
        let recentSettings = ((try? context.fetch(recent)) ?? []).compactMap { StorySetting(rawValue: $0.settingRaw) }
        let place = StorySetting.resolved(setting, avoiding: recentSettings)
        let user = """
        FORMAT: \(format == .dialogue ? "dialogue" : "story")
        SETTING: \(place.prompt)
        TARGET words: \(targets.joined(separator: ", "))
        KNOWN words: \(known.joined(separator: ", "))
        """
        do {
            let content: StoryContent = try await OpenAIClient.structured(
                system: Self.prompt, user: user, name: "story",
                schema: try JSONSerialization.data(withJSONObject: Self.schema), key: key)
            let story = Story(setting: place, format: format, content: content)
            context.insert(story)
            try? context.save()
            lastError = nil
            return story
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Keeps one unread story ready, written in the background.
    func prepareIfNeeded(context: ModelContext) async {
        var unread = FetchDescriptor<Story>(predicate: #Predicate { !$0.isRead })
        unread.fetchLimit = 1
        guard KeychainStore.loadKey() != nil, ((try? context.fetch(unread)) ?? []).isEmpty else { return }
        let format: StoryFormat = Bool.random() ? .story : .dialogue
        await write(setting: .random, format: format, context: context)
    }

    /// Known words (most frequent first) and a few learning words to practise.
    static func words(from items: [LearningItem]) -> (known: [String], targets: [String]) {
        let known = items
            .filter { $0.status == .known || $0.status == .mastered }
            .prefix(knownWordLimit)
            .map(\.dutch)
        // Learning words already practised at least once: sticky ones (missed 2+ times) first,
        // then soonest due.
        let targets = items
            .filter { $0.status == .learning && $0.hasBeenReviewed }
            .sorted { ($1.lapses, $0.dueDate ?? .distantPast) < ($0.lapses, $1.dueDate ?? .distantPast) }
            .prefix(targetCount)
            .map(\.dutch)
        return (Array(known), Array(targets))
    }
}

extension LearningItem {
    /// Finds the deck item for a story word's lemma ("afspraak", "de afspraak", "ik heb er zin in").
    static func match(lemma: String, in items: [LearningItem]) -> LearningItem? {
        let key = lemma.lowercased().trimmingCharacters(in: .whitespaces)
        let bare = ["de ", "het ", "een "].reduce(key) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        let candidates = Set([key, bare, "de " + bare, "het " + bare])
        return items.first { candidates.contains($0.key) }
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
