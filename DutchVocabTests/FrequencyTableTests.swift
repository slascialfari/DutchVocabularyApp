import Foundation
import SwiftData
import Testing
@testable import DutchVocab

@MainActor
struct FrequencyTableTests {
    private let table = FrequencyTable(words: ["ik", "de", "in", "nacht", "midden", "gaat", "het", "paspoort"])

    @Test func ranksWordsIgnoringArticles() {
        #expect(table.rank("ik") == 1)
        #expect(table.rank("de nacht") == 4)
        #expect(table.rank("het paspoort") == 8)
        #expect(table.rank("het") == 7)          // a bare article is still a word
        #expect(table.rank("zorgverzekering") == FrequencyTable.notListed)
    }

    @Test func expressionIsAsRareAsItsRarestWord() {
        #expect(table.rank("midden in de nacht") == 5)
        #expect(table.rank("het gaat") == 6)     // "gaat" is the rarer word
        #expect(table.rank("in de nacht slapen") == FrequencyTable.notListed)
    }

    @Test func bundledTableIsLoaded() {
        #expect(FrequencyTable.shared.rank("ik") < 20)
        #expect(FrequencyTable.shared.rank("gemeente") < 1_000)
    }

    @Test func rebaseOnceAndMarksUserWords() throws {
        let container = try ModelContainer(for: LearningItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let core = LearningItem(key: "de nacht", dutch: "de nacht", english: "night", kind: .word, cefr: "A1",
                                frequencyRank: 300, checkOrder: 10)
        let mine = LearningItem(key: "het paspoort", dutch: "het paspoort", english: "passport", kind: .word, cefr: "–",
                                frequencyRank: 99_999, checkOrder: LearningItem.userAddedCheckOrder)
        context.insert(core); context.insert(mine)
        let defaults = UserDefaults(suiteName: "freq-\(UUID())")!
        FrequencyTable.rebaseIfNeeded(in: context, table: table, defaults: defaults)
        #expect(core.frequencyRank == 4 && !core.isUserAdded)
        #expect(mine.frequencyRank == 8 && mine.isUserAdded)
        core.frequencyRank = 1
        FrequencyTable.rebaseIfNeeded(in: context, table: table, defaults: defaults)
        #expect(core.frequencyRank == 1)        // only once per version
    }

    @Test func frequencyLensBands() {
        func band(_ rank: Int) -> Int {
            MapLens.frequency.region(for: LearningItem(key: "x", dutch: "x", english: "", kind: .word, cefr: "A1",
                                                       frequencyRank: rank)).order
        }
        let bands: [Int] = [1, 300, 1_000, 3_000, 10_000, FrequencyTable.notListed].map(band)
        #expect(bands == [0, 1, 2, 3, 4, 5])
    }
}
