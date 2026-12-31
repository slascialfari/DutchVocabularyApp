import Foundation
import SwiftData
import Testing
@testable import DutchVocab

@MainActor
struct SeedAndCheckTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: LearningItem.self, SavedText.self, Story.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private let seed = """
    {"model": "test", "items": [
      {"lemma": "de zin", "kind": "word", "english": "sentence; desire", "cefr": "A2", "usefulness": 5, "rank": 300,
       "examples": [{"dutch": "Ik heb geen zin.", "english": "I don't feel like it."}],
       "expressions": [
         {"dutch": "ik heb er zin in", "english": "I'm looking forward to it", "cefr": "B1", "kind": "expression",
          "example": {"dutch": "Morgen naar oma? Ik heb er zin in!", "english": "Grandma's tomorrow? Can't wait!"}},
         {"dutch": "Ik heb er zin in", "english": "duplicate with different case", "cefr": "B1", "kind": "expression",
          "example": {"dutch": "x", "english": "x"}}
       ]},
      {"lemma": "even", "kind": "particle", "english": "just, for a moment", "cefr": "A2", "usefulness": 5, "rank": 40,
       "examples": [], "expressions": []}
    ]}
    """

    @Test func fieldWordsJoinOnceAfterTheCoreList() throws {
        let context = try makeContext()
        try SeedImporter.importSeed(Data(seed.utf8), into: context)
        let fieldWords = """
        {"version":1,"words":[{"dutch":"kort","english":"short","cefr":"A1","rank":629},
                              {"dutch":"de zin","english":"already a core card","cefr":"A1","rank":600},
                              {"dutch":"de fiets","english":"bike","cefr":"A1","rank":1410}]}
        """
        #expect(try SeedImporter.importFieldWords(Data(fieldWords.utf8), into: context) == 2)
        #expect(try SeedImporter.importFieldWords(Data(fieldWords.utf8), into: context) == 0)   // never twice
        let items = try context.fetch(FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)]))
        #expect(items.suffix(2).map(\.dutch) == ["kort", "de fiets"])
        #expect(items.suffix(2).allSatisfy { $0.status == .unseen && !$0.isUserAdded })
    }

    @Test func importsCardsAndExpressionsInCheckOrder() throws {
        let context = try makeContext()
        let count = try SeedImporter.importSeed(Data(seed.utf8), into: context)
        #expect(count == 3) // duplicate expression is skipped

        let items = try context.fetch(FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)]))
        #expect(items.map(\.dutch) == ["even", "de zin", "ik heb er zin in"])
        #expect(items[0].kind == .particle)
        #expect(items[2].kind == .expression)
        // Ranks come from the bundled wordfreq table, not the seed: an expression is as rare as its rarest word.
        #expect(items[2].frequencyRank == FrequencyTable.shared.rank("ik heb er zin in"))
        #expect(items[2].frequencyRank >= items[1].frequencyRank)
        #expect(items.allSatisfy { $0.status == .unseen })
    }

    @Test func checkAnswersSetStatusAndDueDate() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let known = LearningItem(key: "a", dutch: "a", english: "a", kind: .word, cefr: "A1", frequencyRank: 1)
        let unsure = LearningItem(key: "b", dutch: "b", english: "b", kind: .word, cefr: "A1", frequencyRank: 2)
        let unknown = LearningItem(key: "c", dutch: "c", english: "c", kind: .word, cefr: "A1", frequencyRank: 3)

        known.applyCheck(.known, now: now)
        unsure.applyCheck(.unsure, now: now)
        unknown.applyCheck(.unknown, now: now)

        #expect(known.status == .known)
        // "Know it" is tested later by a spot check, 2–5 weeks out.
        let days = known.dueDate!.timeIntervalSince(Calendar.current.startOfDay(for: now)) / 86_400
        #expect((14...35).contains(Int(days.rounded())))
        #expect(unsure.status == .learning && unsure.dueDate == now)
        #expect(unknown.status == .learning && unknown.dueDate == now)
        #expect(known.checkedAt == now)
    }
}
