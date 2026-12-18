import Foundation
import SwiftData

/// What kind of vocabulary unit an item is. Expressions and separable verbs
/// are first-class items, not just single words.
enum ItemKind: String, Codable, CaseIterable {
    case word
    case expression
    case separableVerb
    case particle
}

/// What the app believes the learner knows about an item.
enum KnowledgeStatus: String, Codable {
    case unseen      // never shown
    case known       // marked "Know it" in the check
    case learning    // in spaced repetition ("Not sure" / "Don't know")
    case mastered    // long review interval reached
}

struct ExampleSentence: Codable, Hashable {
    var dutch: String
    var english: String
}

@Model
final class LearningItem {
    /// Stable key, e.g. the lemma or the normalised expression.
    @Attribute(.unique) var key: String
    var dutch: String
    var english: String
    var kind: ItemKind
    /// CEFR level of the item (A1–C1), not of the learner.
    var cefr: String
    /// Rank in the frequency list; lower is more common.
    var frequencyRank: Int
    var examples: [ExampleSentence]

    var status: KnowledgeStatus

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
        examples: [ExampleSentence] = []
    ) {
        self.key = key
        self.dutch = dutch
        self.english = english
        self.kind = kind
        self.cefr = cefr
        self.frequencyRank = frequencyRank
        self.examples = examples
        self.status = .unseen
        self.dueDate = nil
        self.intervalDays = 0
        self.repetitions = 0
        self.lapses = 0
    }
}
