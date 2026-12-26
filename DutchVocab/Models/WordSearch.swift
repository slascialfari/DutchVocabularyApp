import Foundation

/// Search over the word list, in Dutch or English, best matches first.
enum WordSearch {
    static func results(_ query: String, in items: [LearningItem], limit: Int = 50) -> [LearningItem] {
        let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        let scored: [(score: Int, item: LearningItem)] = items.compactMap { item in
            score(q, dutch: fold(item.dutch), english: fold(item.english)).map { ($0, item) }
        }
        return scored
            .sorted { ($0.score, $0.item.checkOrder) < ($1.score, $1.item.checkOrder) }
            .prefix(limit)
            .map(\.item)
    }

    /// True when some item is exactly the query (with or without its article).
    static func hasExactMatch(_ query: String, in items: [LearningItem]) -> Bool {
        let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return items.contains { score(q, dutch: fold($0.dutch), english: "") == 0 }
    }

    /// Lower is better; nil = no match.
    static func score(_ q: String, dutch: String, english: String) -> Int? {
        let bare = ["de ", "het ", "een "].reduce(dutch) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        if dutch == q || bare == q { return 0 }
        if dutch.hasPrefix(q) || bare.hasPrefix(q) { return 1 }
        if words(dutch).contains(where: { $0.hasPrefix(q) }) { return 2 }
        if dutch.contains(q) { return 3 }
        let englishWords = words(english)
        let meanings = english.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if meanings.contains(where: { $0 == q || $0 == "to " + q || $0 == "the " + q || $0 == "a " + q }) { return 4 }
        if englishWords.contains(where: { $0 == q }) { return 5 }
        if englishWords.contains(where: { $0.hasPrefix(q) }) { return 6 }
        if english.contains(q) { return 7 }
        return nil
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nl_NL"))
    }

    private static func words(_ s: String) -> [Substring] {
        s.split(whereSeparator: { !$0.isLetter && $0 != "'" })
    }
}
