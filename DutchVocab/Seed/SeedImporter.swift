import Foundation
import SwiftData

/// Shape of `seed.json`, produced by `scripts/generate_seed.py`.
struct SeedFile: Decodable {
    struct Card: Decodable {
        let lemma: String
        let kind: String
        let english: String
        let cefr: String
        let usefulness: Int
        let rank: Int
        let examples: [ExampleSentence]
        let expressions: [Expression]
    }

    struct Expression: Decodable {
        let dutch: String
        let english: String
        let cefr: String
        let kind: String
        let example: ExampleSentence
    }

    let items: [Card]
}

enum SeedImporter {
    /// Loads the bundled starter deck on first launch (when the store has no items yet).
    @MainActor
    static func importIfNeeded(into context: ModelContext, bundle: Bundle = .main) throws {
        var probe = FetchDescriptor<LearningItem>()
        probe.fetchLimit = 1
        guard try context.fetch(probe).isEmpty,
              let url = bundle.url(forResource: "seed", withExtension: "json") else { return }
        try importSeed(Data(contentsOf: url), into: context)
    }

    /// Inserts every card and its expressions as learning items. Returns the number inserted.
    @MainActor
    @discardableResult
    static func importSeed(_ data: Data, into context: ModelContext) throws -> Int {
        let file = try JSONDecoder().decode(SeedFile.self, from: data)
        var seen = Set<String>()
        var inserted = 0

        func insert(_ item: LearningItem) {
            guard !item.key.isEmpty, seen.insert(item.key).inserted else { return }
            context.insert(item)
            inserted += 1
        }

        for card in file.items.sorted(by: { $0.rank < $1.rank }) {
            insert(LearningItem(
                key: card.lemma.lowercased(),
                dutch: card.lemma,
                english: card.english,
                kind: ItemKind(rawValue: card.kind) ?? .word,
                cefr: card.cefr,
                frequencyRank: FrequencyTable.shared.rank(card.lemma),
                usefulness: card.usefulness,
                checkOrder: card.rank * 10,
                examples: card.examples
            ))
            for (i, expr) in card.expressions.prefix(9).enumerated() {
                insert(LearningItem(
                    key: expr.dutch.lowercased(),
                    dutch: expr.dutch,
                    english: expr.english,
                    kind: ItemKind(rawValue: expr.kind) ?? .expression,
                    cefr: expr.cefr,
                    frequencyRank: FrequencyTable.shared.rank(expr.dutch),
                    usefulness: card.usefulness,
                    checkOrder: card.rank * 10 + i + 1,
                    examples: [expr.example]
                ))
            }
        }
        try context.save()
        return inserted
    }

    // MARK: Field words

    /// Field words (31 Dec): basic words outside the core list that the word fields need (kort,
    /// hoog, warm, de fiets), made by tools/build_network.swift. Unseen cards, after the core list.
    static let fieldWordsVersion = 1
    static let fieldWordsVersionKey = "fieldWordsVersion"
    static let fieldWordsCheckOrder = 7_000

    /// Adds the field words once per version, on new and existing installs.
    @MainActor
    @discardableResult
    static func importFieldWordsIfNeeded(into context: ModelContext, bundle: Bundle = .main,
                                         defaults: UserDefaults = .standard) throws -> Int {
        guard defaults.integer(forKey: fieldWordsVersionKey) < fieldWordsVersion,
              let url = bundle.url(forResource: "field_words", withExtension: "json") else { return 0 }
        let inserted = try importFieldWords(Data(contentsOf: url), into: context)
        defaults.set(fieldWordsVersion, forKey: fieldWordsVersionKey)
        return inserted
    }

    /// Inserts the field words that aren't in the list yet (also not as a word I added). Returns the number inserted.
    @MainActor
    @discardableResult
    static func importFieldWords(_ data: Data, into context: ModelContext) throws -> Int {
        struct File: Decodable {
            struct Word: Decodable { let dutch: String; let english: String; let cefr: String; let rank: Int }
            let words: [Word]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        var existing = Set(try context.fetch(FetchDescriptor<LearningItem>()).map(\.key))
        var inserted = 0
        for (i, word) in file.words.enumerated() {
            let key = word.dutch.lowercased()
            guard !key.isEmpty, existing.insert(key).inserted else { continue }
            context.insert(LearningItem(
                key: key, dutch: word.dutch, english: word.english, kind: .word, cefr: word.cefr,
                frequencyRank: FrequencyTable.shared.rank(word.dutch), checkOrder: fieldWordsCheckOrder + i))
            inserted += 1
        }
        try context.save()
        return inserted
    }
}
