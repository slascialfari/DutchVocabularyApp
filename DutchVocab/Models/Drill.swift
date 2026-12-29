import Foundation

/// How a practice exercise is answered. All are tap-only.
enum DrillStyle: String, Codable, CaseIterable {
    /// A Dutch sentence with one gap: pick the word that fits (verbs, connectors, adjectives…).
    case gap
    /// A Dutch line or mini-dialogue: pick what it means, its tone, or where you'd hear it
    /// (modal particles, expressions, adjective contrasts).
    case meaning
    /// Tap the tiles in order to build the chunk (expressions).
    case order
    /// A word web around the item with one node missing: pick the missing word (concrete nouns).
    case web
}

/// One word around the item in its word web.
struct WebNode: Codable, Hashable {
    var dutch: String
    var english: String
    /// How it links to the item: family, phrase, related, known (a word the learner knows),
    /// or situation.
    var link: String
}

/// A tap-only practice exercise for a tricky word (R1–R4). Written by the AI ahead of time and
/// kept on the item until it's used.
struct Drill: Codable, Hashable {
    var style: DrillStyle
    /// The instruction, short English ("Pick the word that fits", "What does **toch** add?").
    var prompt: String
    /// gap: the Dutch sentence with `Drill.gap`; meaning: the Dutch line(s) being asked about;
    /// order: the English meaning of the chunk to build; web: "".
    var text: String
    /// English translation of the complete Dutch sentence or line ("" for web).
    var english: String
    /// The correct option; for order, the chunk with its words in the right order.
    var answer: String
    /// Wrong options (gap, meaning, web: exactly two); for order, up to two decoy tiles.
    var distractors: [String]
    /// One short English sentence: why the answer is right.
    var why: String
    /// web: the nodes around the item, the answer among them; empty for the other styles.
    var web: [WebNode]

    static let gap = "___"

    /// The answer and distractors in a fixed mixed order (the same on every redraw).
    var options: [String] { Self.mixed([answer] + distractors, seed: text + prompt) }

    /// order: the chunk's words plus decoys, mixed.
    var tiles: [String] { Self.mixed(answerWords + distractors, seed: text + prompt) }

    var answerWords: [String] { answer.split(separator: " ").map(String.init) }

    /// gap: the sentence with the answer in the gap.
    var filled: String { text.replacingOccurrences(of: Self.gap, with: answer) }

    /// gap: the sentence split around the gap, for drawing it.
    var parts: (before: String, after: String) {
        guard let range = text.range(of: Self.gap) else { return (text, "") }
        return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
    }

    /// A sentence to remember in `pastSentences`, so later sentences differ.
    var memory: String {
        switch style {
        case .gap: filled
        case .meaning: text
        case .order: answer
        case .web: ""
        }
    }

    func isCorrect(_ option: String) -> Bool { Self.norm(option) == Self.norm(answer) }

    /// A gap or chunk prompt that names the item or answer gives it away: use a neutral one.
    func withSafePrompt(item: String) -> Drill {
        guard style == .gap || style == .order else { return self }
        let prompt = Self.norm(self.prompt.replacingOccurrences(of: "**", with: ""))
        let bare = ["de ", "het ", "een "].reduce(Self.norm(item)) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        let giveaways = [Self.norm(answer), bare] + (style == .order ? [] : answerWords.map(Self.norm).filter { $0.count > 3 })
        guard giveaways.contains(where: { !$0.isEmpty && prompt.contains($0) }) else { return self }
        var safe = self
        safe.prompt = style == .gap ? "Which word fits?" : "Build the Dutch expression"
        return safe
    }

    /// Whether the exercise can be shown as written.
    var isValid: Bool {
        let all = ([answer] + distractors).map(Self.norm)
        guard !Self.norm(answer).isEmpty, !all.contains(""), Set(all).count == all.count else { return false }
        switch style {
        case .gap:
            return text.components(separatedBy: Self.gap).count == 2 && distractors.count == 2
        case .meaning:
            return !Self.norm(text).isEmpty && distractors.count == 2
        case .order:
            let words = answerWords.map(Self.norm)
            return (2...7).contains(words.count) && distractors.count <= 2
                && distractors.allSatisfy { !$0.contains(" ") && !words.contains(Self.norm($0)) }
                && !Self.norm(text).isEmpty
        case .web:
            let nodes = web.map { Self.norm($0.dutch) }
            return (4...6).contains(web.count) && distractors.count == 2
                && nodes.filter { $0 == Self.norm(answer) }.count == 1
                && Set(nodes).count == nodes.count
                && distractors.allSatisfy { !nodes.contains(Self.norm($0)) }
        }
    }

    static func norm(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
    }

    static func mixed(_ items: [String], seed: String) -> [String] {
        items.enumerated()
            .sorted { ReviewScheduler.stableHash(seed + "\($0.offset)" + $0.element)
                < ReviewScheduler.stableHash(seed + "\($1.offset)" + $1.element) }
            .map(\.element)
    }
}

/// The learner's part of speech for a word, filled in when an exercise is first written.
enum WordClass: String, CaseIterable {
    case concreteNoun = "concrete noun"
    case abstractNoun = "abstract noun"
    case verb
    case adjective
    case adverb
    case connector
    case preposition
    case pronoun
    case particle = "modal particle"
    case expression
    case other

    /// The exercise style that suits it best (the AI may pick another when it fits better).
    var preferredStyle: DrillStyle {
        switch self {
        case .concreteNoun: .web
        case .particle: .meaning
        case .expression: .order
        default: .gap
        }
    }
}

/// What happens after a lesson card is answered.
enum FollowUp: Equatable {
    /// Nothing: the card is done for this lesson.
    case none
    /// The same flashcard comes back a few cards later (a missed card).
    case requeue
    /// A practice exercise comes a few cards later (a tricky word not answered "Got it").
    case drill
}

enum DrillSettings {
    /// At most this many exercises per 10 cards of a session, so it stays quick.
    static let perLesson = 3

    /// "About me" note (Settings), so verb scenarios are about the learner's own life.
    static let aboutMeKey = "aboutMe"

    /// What follows a card: a tricky word missed or half-known gets an exercise (in place of the
    /// repeat flashcard); any other missed card comes back as a flashcard; one follow-up per card.
    static func followUp(after answer: ReviewAnswer, isTricky: Bool, alreadyFollowed: Bool,
                         drillsInLesson: Int, limit: Int = perLesson) -> FollowUp {
        guard answer != .yes, !alreadyFollowed else { return .none }
        if isTricky, drillsInLesson < limit { return .drill }
        return answer == .no ? .requeue : .none
    }
}

extension LearningItem {
    /// Keeps tripping the learner up: missed at least twice, or "Kinda" twice in a row.
    var isTricky: Bool { lapses >= 2 || kindaStreak >= 2 }

    /// Could become tricky after one more bad answer: worth writing an exercise ahead of time.
    var mayNeedDrill: Bool { isTricky || lapses == 1 || kindaStreak == 1 }

    /// Records a practice exercise. A wrong tap after "Kinda" means it wasn't really known:
    /// it counts as "No" (a lapse, and the card comes back soon). A right tap changes nothing.
    func applyDrill(correct: Bool, after cardAnswer: ReviewAnswer, now: Date = .now) {
        if correct {
            drillsPassed += 1
            return
        }
        drillsFailed += 1
        guard cardAnswer == .almost else { return }
        lapses += 1
        repetitions = 0
        kindaStreak = 0
        intervalDays = 0
        dueDate = now.addingTimeInterval(ReviewScheduler.soonDelay)
        status = .learning
    }

    /// Done with the exercise: remember it (so later ones differ) and clear it for a fresh one.
    func finishDrill() {
        guard let drill else { return }
        if !drill.memory.isEmpty {
            pastSentences = Array((pastSentences + [drill.memory]).suffix(8))
        }
        lastDrillStyle = drill.style.rawValue
        self.drill = nil
    }
}
