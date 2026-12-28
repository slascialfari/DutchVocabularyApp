import Foundation
import SwiftData

/// How common a Dutch word is: its rank in the wordfreq list bundled with the app
/// (100,000 words blended from subtitles, Wikipedia, news, web and social media; CC BY-SA 4.0).
struct FrequencyTable: Sendable {
    /// Rank for words not in the list (rarer than the 100,000th).
    static let notListed = 200_000
    /// Bump when the source or the rule changes: items are re-ranked once on the next launch.
    static let version = "wordfreq-1"
    static let versionKey = "frequencySource"

    static let shared: FrequencyTable = {
        guard let url = Bundle.main.url(forResource: "wordfreq_nl", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return FrequencyTable(words: []) }
        return FrequencyTable(words: text.split(separator: "\n").map(String.init))
    }()

    private let ranks: [String: Int]
    /// The list itself, most frequent first (for search).
    let words: [String]

    /// `words` most frequent first.
    init(words: [String]) {
        self.words = words
        var ranks: [String: Int] = [:]
        ranks.reserveCapacity(words.count)
        for (i, word) in words.enumerated() where ranks[word] == nil { ranks[word] = i + 1 }
        self.ranks = ranks
    }

    /// Rank of a word or expression. Articles and "zich" are ignored; an expression counts
    /// as rare as its rarest word. `notListed` when a word isn't in the list.
    func rank(_ dutch: String) -> Int {
        var words = dutch.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
        if words.count > 1, ["de", "het", "een"].contains(words[0]) { words.removeFirst() }
        if words.count > 1, words[0] == "zich" { words.removeFirst() }
        guard !words.isEmpty else { return Self.notListed }
        return words.map { ranks[$0] ?? Self.notListed }.max() ?? Self.notListed
    }

    /// Words from the list starting with `prefix`, most common first.
    func words(startingWith prefix: String, limit: Int) -> [(word: String, rank: Int)] {
        let p = prefix.lowercased()
        guard p.count >= 2 else { return [] }
        var found: [(String, Int)] = []
        for (i, word) in words.enumerated() where word.hasPrefix(p) {
            found.append((word, i + 1))
            if found.count == limit { break }
        }
        return found
    }

    /// Re-ranks every card once per `version` (progress and check order are untouched).
    /// Also marks words added by the learner, from before `isUserAdded` existed.
    @MainActor
    static func rebaseIfNeeded(in context: ModelContext, table: FrequencyTable = .shared,
                               defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: versionKey) != version else { return }
        let items = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        for item in items {
            if item.checkOrder >= LearningItem.userAddedCheckOrder { item.isUserAdded = true }
            item.frequencyRank = table.rank(item.dutch)
        }
        try? context.save()
        defaults.set(version, forKey: versionKey)
    }
}
