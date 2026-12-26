import Testing
@testable import DutchVocab

@MainActor
struct WordSearchTests {
    private func item(_ dutch: String, _ english: String, _ order: Int) -> LearningItem {
        LearningItem(key: dutch, dutch: dutch, english: english, kind: .word, cefr: "A1",
                     frequencyRank: order, checkOrder: order)
    }

    @Test func dutchBeforeEnglishAndExactFirst() {
        let items = [
            item("'s nachts", "at night", 1),
            item("de nachtdienst", "night shift", 2),
            item("de nacht", "night", 3),
            item("laat", "late", 4),
        ]
        #expect(WordSearch.results("nacht", in: items).map(\.dutch) == ["de nacht", "de nachtdienst", "'s nachts"])
        #expect(WordSearch.results("night", in: items).first?.dutch == "de nacht")
        #expect(WordSearch.results("  ", in: items).isEmpty)
        #expect(WordSearch.results("xyz", in: items).isEmpty)
    }

    @Test func ignoresCaseAndAccents() {
        let items = [item("één", "one", 1), item("het café", "the cafe", 2)]
        #expect(WordSearch.results("een", in: items).first?.dutch == "één")
        #expect(WordSearch.results("CAFE", in: items).first?.dutch == "het café")
        #expect(WordSearch.hasExactMatch("Cafe", in: items))
        #expect(!WordSearch.hasExactMatch("caf", in: items))
    }
}
