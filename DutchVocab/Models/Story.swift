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
    case story, dialogue, message, news
    var id: String { rawValue }
    var label: String {
        switch self {
        case .story: "Story"
        case .dialogue: "Dialogue"
        case .message: "Message"
        case .news: "News"
        }
    }
}

/// How hard a text is, set by how many words are green or yellow on the map.
/// Texts grow longer and closer to real Dutch (letters, local news) as vocabulary grows.
enum ReadingLevel: String, CaseIterable, Codable {
    case a2 = "A2", a2plus = "A2+", b1 = "B1", b1plus = "B1+"

    static func forFamiliar(_ count: Int) -> ReadingLevel {
        switch count {
        case ..<700: .a2
        case ..<1400: .a2plus
        case ..<2200: .b1
        default: .b1plus
        }
    }

    /// Description given to the model.
    var prompt: String {
        switch self {
        case .a2:
            "A2: 140-180 words. Short sentences, mostly main clauses with some simple subclauses (omdat, als, dat, want); present and perfect tense; concrete everyday content."
        case .a2plus:
            "A2+: 180-240 words. Short and medium sentences; subclauses and the simple past (was, had, ging); a little opinion or feeling; a few common fixed expressions."
        case .b1:
            "B1: 240-320 words. Natural sentence length; all common tenses, split separable verbs, er-constructions, some passive; like a free local paper, a school newsletter or a letter from the gemeente."
        case .b1plus:
            "B1+: 300-400 words. Close to real texts: news-style phrasing, linking words (daarom, toch, bovendien, terwijl), some meaning the reader has to infer."
        }
    }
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
        /// A name (person, place, brand): not counted as vocabulary. Nil in older texts.
        var isName: Bool? = nil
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

    /// Share of the words in the text that are green or yellow on the map (`familiarKeys`).
    /// Words not in the deck count as unfamiliar; nil for an empty text.
    func familiarShare(_ familiarKeys: Set<String>) -> Double? {
        let tokens = lines.flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
            .map { Self.normalise(String($0)) }
            .filter { !$0.isEmpty && gloss(for: $0)?.isName != true }
        guard !tokens.isEmpty else { return nil }
        let known = tokens.filter { token in
            let lemma = gloss(for: token)?.lemma ?? token
            return !LearningItem.keyCandidates(lemma).isDisjoint(with: familiarKeys)
                || familiarKeys.contains(token)
        }
        return Double(known.count) / Double(tokens.count)
    }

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
    /// ReadingLevel raw value when written ("" for stories from before levels).
    var levelRaw: String = ""

    init(setting: StorySetting, format: StoryFormat, content: StoryContent, level: ReadingLevel? = nil) {
        self.levelRaw = level?.rawValue ?? ""
        self.createdAt = .now
        self.settingRaw = setting.rawValue
        self.formatRaw = format.rawValue
        self.contentData = (try? JSONEncoder().encode(content)) ?? Data()
        self.isRead = false
    }

    var setting: StorySetting { StorySetting(rawValue: settingRaw) ?? .random }
    var format: StoryFormat { StoryFormat(rawValue: formatRaw) ?? .story }
    var content: StoryContent? { try? JSONDecoder().decode(StoryContent.self, from: contentData) }
    var level: ReadingLevel? { ReadingLevel(rawValue: levelRaw) }
}
