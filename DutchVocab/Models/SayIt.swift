import Foundation

/// R2 "Say it": recall by use. A card gives the meaning ("To keep track") and an everyday Dutch
/// question; I type any answer that uses the word. Only the word counts: typos, grammar and word
/// order don't. The AI checks it and shows my sentence corrected.
struct SayItPrompt: Codable, Hashable, Sendable {
    /// The meaning in English, as a short title ("To keep track").
    var title: String
    /// A short everyday question in simple Dutch that's naturally answered with the word.
    var question: String
    var questionEnglish: String
    /// A short answer that uses the word, shown when I can't find it.
    var model: String
}

/// How the AI read an answer.
struct SayItCheck: Codable, Hashable, Sendable {
    /// The word is in the answer, in any form, typos allowed.
    var used: Bool
    /// My answer in correct, natural Dutch, keeping what I meant and using the word.
    var corrected: String
    /// The word exactly as it appears in `corrected`, for highlighting.
    var target: String
    /// At most one short sentence about the word itself (how it splits, a typo in it); "" if none.
    var note: String
}

enum SayItOutcome: Equatable, Sendable {
    /// Used the word without help.
    case passed
    /// Used it after seeing it, or needed the second try.
    case helped
    /// Skipped, or didn't use it.
    case missed
}

enum SayItSettings {
    static let perDayKey = "sayItPerDay"
    static let perDayOptions = [0, 3, 5]
    static let defaultPerDay = 3

    static var perDay: Int {
        let stored = UserDefaults.standard.object(forKey: perDayKey) as? Int
        return stored.map { perDayOptions.contains($0) ? $0 : defaultPerDay } ?? defaultPerDay
    }
}

extension LearningItem {
    /// A verb or expression from the core list that I already recognise, or one I added to Say it
    /// myself.
    var isSayItCandidate: Bool {
        if sayItPinned { return true }
        guard !isUserAdded, isVerbOrExpression else { return false }
        return status == .known || status == .mastered || (status == .learning && repetitions > 0)
    }

    /// Expressions, separable verbs and verbs (from the network's labels or an exercise).
    var isVerbOrExpression: Bool {
        if kind == .expression || kind == .separableVerb { return true }
        if wordClass == "verb" { return true }
        let network = WordNetwork.shared
        guard let node = network.index[key], node < network.labels.count else { return false }
        return network.labels[node].type == "verb" || network.labels[node].type == "expression"
    }

    /// Due for Say it by the end of `day` (never tried counts as due).
    func isSayItDue(before end: Date) -> Bool {
        (sayItDue ?? .distantPast) < end
    }

    /// Records a Say it answer: a pass without help spaces it out (3 days, then ×2.5);
    /// help or a miss brings it back tomorrow. The next time gets a new question.
    func applySayIt(_ outcome: SayItOutcome, now: Date = .now, calendar: Calendar = .current) {
        switch outcome {
        case .passed:
            sayItInterval = sayItInterval < 1 ? 3 : min(180, (sayItInterval * 2.5).rounded())
            sayItPasses += 1
        case .helped:
            sayItInterval = 1
            sayItPasses += 1
        case .missed:
            sayItInterval = 1
            sayItMisses += 1
        }
        sayItAt = now
        sayItDue = calendar.startOfDay(for: now).addingTimeInterval(sayItInterval * 86_400)
        if let question = sayItPrompt?.question {
            pastSentences = Array((pastSentences + [question]).suffix(8))
        }
        sayItPrompt = nil
    }
}

/// Finds the word in an answer without the AI (when it can't be reached): any word in the answer
/// close to the target's main word counts, and a separable verb may be split (houd … bij).
enum SayItMatcher {
    static let particles = ["terug", "samen", "thuis", "tegen", "langs", "door", "over", "voor", "weg",
                            "mee", "bij", "aan", "uit", "toe", "op", "af", "in", "na", "om"]

    static func uses(_ target: String, in answer: String) -> Bool {
        let words = tokens(answer)
        guard !words.isEmpty else { return false }
        let main = tokens(target).filter { !["de", "het", "een", "je", "zich", "iets", "iemand"].contains($0) }
            .max { $0.count < $1.count } ?? ""
        guard main.count >= 2 else { return false }
        if words.contains(where: { close($0, main) }) { return true }
        // A separable verb split in the sentence: "bijhouden" → "houd … bij".
        for particle in particles where main.hasPrefix(particle) && main.count > particle.count + 3 {
            let verb = String(main.dropFirst(particle.count))
            let stem = String(verb.dropLast(verb.hasSuffix("en") ? 2 : 0))
            let hasVerb = words.contains { $0.hasPrefix(String(stem.prefix(3))) && abs($0.count - stem.count) <= 3 }
            if hasVerb && words.contains(particle) { return true }
        }
        return false
    }

    static func tokens(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter }.map(String.init)
    }

    /// Same word allowing a typo or an ending: edit distance within 1 per 4 letters, or a shared stem.
    static func close(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let limit = max(1, b.count / 4)
        if distance(a, b) <= limit { return true }
        let stem = b.hasSuffix("en") ? String(b.dropLast(2)) : b
        if stem.count >= 4 && a.hasPrefix(stem) { return true }
        // A conjugated form near the stem: neem / nemen, hou / houden.
        return b.hasSuffix("en") && stem.count >= 3 && a.first == stem.first && distance(a, stem) <= 1
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let saved = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = saved
            }
        }
        return row[b.count]
    }
}
