import Foundation
import Testing
@testable import DutchVocab

struct LinkItSearchTests {
    private func word(_ dutch: String, _ english: String, known: Bool = false) -> LearningItem {
        let item = LearningItem(key: dutch.lowercased(), dutch: dutch, english: english, kind: .word, cefr: "A2", frequencyRank: 100)
        if known { item.status = .known }
        return item
    }

    @Test func matchScorePrefersDutchPrefixThenEnglish() {
        let prefix = WordNetwork.matchScore("huis", label: "het huis", gloss: "house")
        let inside = WordNetwork.matchScore("huis", label: "het ziekenhuis", gloss: "hospital")
        let english = WordNetwork.matchScore("house", label: "het huis", gloss: "house")
        #expect(prefix != nil && inside != nil && english != nil)
        #expect(prefix! < inside!)
        #expect(inside! < english!)
        #expect(WordNetwork.matchScore("fiets", label: "het huis", gloss: "house") == nil)
        #expect(WordNetwork.matchScore("  ", label: "het huis", gloss: "house") == nil)
    }

    @Test func partnerMatchesSkipTheWordItselfAndPutKnownFirst() {
        let items = [
            word("de kassa", "till"),
            word("de kast", "cupboard", known: true),
            word("het kasteel", "castle"),
            word("de kat", "cat", known: true),
        ]
        let found = LinkItSheet.partnerMatches("kas", in: items, excluding: "de kassa")
        #expect(found.map(\.dutch) == ["de kast", "het kasteel"])
    }

    @Test func partnerMatchesFindExpressionsAndEnglish() {
        let items = [word("op tijd", "on time"), word("de tijd", "time", known: true), word("het huis", "house")]
        #expect(LinkItSheet.partnerMatches("op t", in: items, excluding: "").map(\.dutch) == ["op tijd"])
        #expect(LinkItSheet.partnerMatches("time", in: items, excluding: "").map(\.dutch) == ["de tijd", "op tijd"])
    }

    @Test func exactMatchIgnoresArticleAndCase() {
        let item = word("de Kassa", "till")
        #expect(LinkItSheet.isExact("kassa", item))
        #expect(LinkItSheet.isExact("De kassa ", item))
        #expect(!LinkItSheet.isExact("kas", item))
    }
}
