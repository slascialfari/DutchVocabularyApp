import Foundation
import SwiftData

/// Where a story takes place; chosen by the learner or at random.
enum StorySetting: String, CaseIterable, Codable, Identifiable {
    case random, inLaws, baby, admin, neighbours, shopping, work, friends, doctor, travel, home

    var id: String { rawValue }

    var label: String {
        switch self {
        case .random: "Random"
        case .inLaws: "At the in-laws"
        case .baby: "Baby & verloskundige"
        case .admin: "Gemeente & admin"
        case .neighbours: "Neighbours"
        case .shopping: "Shopping"
        case .work: "Work"
        case .friends: "Friends & going out"
        case .doctor: "Doctor & health"
        case .travel: "Getting around"
        case .home: "Home & repairs"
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
        case .work: "the office or workplace, colleagues, a meeting or lunch break"
        case .friends: "friends, a birthday, drinks, a dinner or a night out"
        case .doctor: "the huisarts, the pharmacy, feeling ill or a check-up"
        case .travel: "the train, bus, bike or car; delays, directions, a day trip"
        case .home: "the house, a repair, a plumber, cleaning or moving furniture"
        }
    }

    /// "Random" picks a setting not used in the recent stories, so topics rotate.
    static func resolved(_ setting: StorySetting, avoiding recent: [StorySetting] = []) -> StorySetting {
        guard setting == .random else { return setting }
        let all = allCases.filter { $0 != .random }
        let fresh = all.filter { !recent.contains($0) }
        return (fresh.isEmpty ? all : fresh).randomElement() ?? .inLaws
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
