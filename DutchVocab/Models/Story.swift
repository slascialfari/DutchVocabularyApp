import Foundation
import SwiftData

/// Where a story takes place; chosen by the learner or at random.
enum StorySetting: String, CaseIterable, Codable, Identifiable {
    case random, inLaws, baby, admin, neighbours, shopping

    var id: String { rawValue }

    var label: String {
        switch self {
        case .random: "Random"
        case .inLaws: "At the in-laws"
        case .baby: "Baby & verloskundige"
        case .admin: "Gemeente & admin"
        case .neighbours: "Neighbours"
        case .shopping: "Shopping"
        }
    }

    /// Description given to the model.
    var prompt: String {
        switch self {
        case .random: "any everyday situation in the Netherlands"
        case .inLaws: "a visit to or call with the Dutch partner's parents or family"
        case .baby: "pregnancy, the verloskundige, kraamzorg or preparing for the baby"
        case .admin: "the gemeente, a letter, an appointment, insurance or other admin"
        case .neighbours: "neighbours, the street, small talk at the door"
        case .shopping: "the supermarket, the market or a shop"
        }
    }

    static func resolved(_ setting: StorySetting) -> StorySetting {
        setting == .random ? (allCases.filter { $0 != .random }.randomElement() ?? .inLaws) : setting
    }
}

enum StoryFormat: String, CaseIterable, Codable, Identifiable {
    case story, dialogue
    var id: String { rawValue }
    var label: String { self == .story ? "Story" : "Dialogue" }
}

/// What the model returns for a story (stored as JSON in `Story.content`).
struct StoryContent: Codable, Hashable {
    struct Line: Codable, Hashable {
        /// Speaker name for dialogue lines; empty for narration.
        let speaker: String
        let text: String
    }

    struct Gloss: Codable, Hashable {
        /// The word exactly as it appears in the text, lowercased.
        let form: String
        /// Dictionary form; nouns with article ("de afspraak").
        let lemma: String
        /// Meaning in this context.
        let english: String
    }

    struct Question: Codable, Hashable {
        let question: String
        let options: [String]
        let answerIndex: Int
    }

    let title: String
    let titleEnglish: String
    let lines: [Line]
    let glossary: [Gloss]
    /// Lemmas of the learning words actually used.
    let targetsUsed: [String]
    let questions: [Question]

    func gloss(for token: String) -> Gloss? {
        let key = Self.normalise(token)
        guard !key.isEmpty else { return nil }
        return glossary.first { Self.normalise($0.form) == key }
    }

    /// Lowercased word without surrounding punctuation ("Hallo," → "hallo", "’s" → "'s").
    static func normalise(_ token: String) -> String {
        var t = Substring(token.replacingOccurrences(of: "’", with: "'"))
        while let c = t.first, !c.isLetter, c != "'" { t.removeFirst() }
        while let c = t.last, !c.isLetter { t.removeLast() }
        return t.lowercased()
    }
}

@Model
final class Story {
    var createdAt: Date
    var settingRaw: String
    var formatRaw: String
    var contentData: Data
    var isRead: Bool

    init(setting: StorySetting, format: StoryFormat, content: StoryContent) {
        self.createdAt = .now
        self.settingRaw = setting.rawValue
        self.formatRaw = format.rawValue
        self.contentData = (try? JSONEncoder().encode(content)) ?? Data()
        self.isRead = false
    }

    var setting: StorySetting { StorySetting(rawValue: settingRaw) ?? .random }
    var format: StoryFormat { StoryFormat(rawValue: formatRaw) ?? .story }
    var content: StoryContent? { try? JSONDecoder().decode(StoryContent.self, from: contentData) }
}
