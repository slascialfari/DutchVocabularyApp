import Foundation
import SwiftData

/// What kind of vocabulary unit an item is. Expressions and separable verbs
/// are first-class items, not just single words.
enum ItemKind: String, Codable, CaseIterable {
    case word
    case expression
    case separableVerb
    case particle

    var label: String {
        switch self {
        case .word: "Word"
        case .expression: "Expression"
        case .separableVerb: "Separable verb"
        case .particle: "Particle"
        }
    }
}

/// What the app believes the learner knows about an item.
enum KnowledgeStatus: String, Codable {
    case unseen      // never shown
    case known       // marked "Know it" in the check
    case learning    // in spaced repetition ("Not sure" / "Don't know")
    case mastered    // long review interval reached
}

/// Answer given on a flashcard in the vocabulary check (S1).
enum CheckAnswer {
    case known
    case unsure
    case unknown
}

struct ExampleSentence: Codable, Hashable {
    var dutch: String
    var english: String
}

/// A fresh AI sentence prepared for the item's next review.
struct GeneratedExample: Codable, Hashable {
    var dutch: String
    var english: String
    /// The item exactly as it appears in the sentence, for highlighting.
    var target: String
}

@Model
final class LearningItem {
    /// Check order given to words the learner adds (after the whole core list).
    static let userAddedCheckOrder = 999_999

    /// Stable key: the lowercased lemma or expression.
    @Attribute(.unique) var key: String
    var dutch: String
    var english: String
    var kind: ItemKind
    /// CEFR level of the item (A1–C2), not of the learner.
    var cefr: String
    /// Rank in the frequency list (`FrequencyTable`); lower is more common.
    var frequencyRank: Int
    /// Added by the learner (tapped in a sentence or story, or found by search), not from the core list.
    var isUserAdded: Bool = false
    /// Meaning group (`Themes.all`), "" until known.
    var theme: String = ""
    /// 1–5: how useful for everyday family and daily-life conversation.
    var usefulness: Int = 3
    /// Order in which the check shows items (frequency order, expressions right after their word).
    var checkOrder: Int = 0
    var examples: [ExampleSentence]

    var status: KnowledgeStatus
    var checkedAt: Date?

    /// Fresh sentence for the next review (S2b); nil until generated.
    var nextExample: GeneratedExample? = nil
    /// Sentences already shown in reviews, so new ones differ.
    var pastSentences: [String] = []
    /// First and latest lesson practice (used by the daily lesson plan).
    var firstReviewedAt: Date? = nil
    var lastReviewedAt: Date? = nil
    /// "Explain this" (expressions, separable verbs, particles); nil until asked.
    var explanation: ItemExplanation? = nil
    /// Last time this card came up as a spot check (known word re-tested), for the daily limit.
    var spotCheckedAt: Date? = nil

    /// Say it (R2): the question ready for the next time, its own schedule, and whether I added
    /// the card to Say it myself.
    var sayItPrompt: SayItPrompt? = nil
    var sayItDue: Date? = nil
    var sayItInterval: Double = 0
    var sayItAt: Date? = nil
    var sayItPasses: Int = 0
    var sayItMisses: Int = 0
    var sayItPinned: Bool = false

    /// "Kinda" answers in a row (reset by "No" or "Got it"); two make the word tricky (R1).
    var kindaStreak: Int = 0
    /// Practice exercise ready for the next time this tricky word slips; nil until written.
    var drill: Drill? = nil
    var drillsPassed: Int = 0
    var drillsFailed: Int = 0
    /// Style of the last exercise used, so the next one can vary.
    var lastDrillStyle: String = ""
    /// Part of speech (`WordClass` raw value), "" until an exercise is first written.
    var wordClass: String = ""
    /// Word web: words around this one (family, phrases, words the learner knows); nil until asked.
    var wordWeb: [WebNode]? = nil
    /// Meaning vector (512 numbers) of a word I added, so later words can link to it (N1a); nil for core words.
    var meaningVector: [Float]? = nil

    // Spaced repetition state (used from S2).
    var dueDate: Date?
    var intervalDays: Double
    var repetitions: Int
    var lapses: Int

    init(
        key: String,
        dutch: String,
        english: String,
        kind: ItemKind,
        cefr: String,
        frequencyRank: Int,
        usefulness: Int = 3,
        checkOrder: Int = 0,
        examples: [ExampleSentence] = []
    ) {
        self.key = key
        self.dutch = dutch
        self.english = english
        self.kind = kind
        self.cefr = cefr
        self.frequencyRank = frequencyRank
        self.usefulness = usefulness
        self.checkOrder = checkOrder
        self.examples = examples
        self.status = .unseen
        self.checkedAt = nil
        self.dueDate = nil
        self.intervalDays = 0
        self.repetitions = 0
        self.lapses = 0
    }

    /// Records the learner's answer in the vocabulary check.
    /// "Know it" marks the item known; "Not sure" and "Don't know" queue it for review now.
    func applyCheck(_ answer: CheckAnswer, now: Date = .now) {
        checkedAt = now
        switch answer {
        case .known:
            // A claim, not a fact: tested later by a spot check.
            status = .known
            intervalDays = ReviewScheduler.firstCheckDays(for: key)
            dueDate = Calendar.current.startOfDay(for: now).addingTimeInterval(intervalDays * 86_400)
        case .unsure, .unknown:
            status = .learning
            dueDate = now
        }
    }
}

extension LearningItem {
    /// A word I looked up and chose to add: into my lessons straight away, as not known yet.
    @MainActor
    @discardableResult
    static func addLookedUp(_ result: WordLookup.Result, in context: ModelContext) -> LearningItem {
        let item = LearningItem(
            key: result.lemma.lowercased(), dutch: result.lemma, english: result.english,
            kind: ItemKind(rawValue: result.kind) ?? .word,
            cefr: result.cefr, frequencyRank: FrequencyTable.shared.rank(result.lemma),
            checkOrder: userAddedCheckOrder, examples: [])
        item.isUserAdded = true
        item.theme = result.theme
        context.insert(item)
        item.markNotKnown()
        try? context.save()
        return item
    }
}
