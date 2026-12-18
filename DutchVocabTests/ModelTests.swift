import SwiftData
import Testing
@testable import DutchVocab

@MainActor
struct ModelTests {
    @Test func learningItemPersists() throws {
        let container = try ModelContainer(
            for: LearningItem.self, SavedText.self, Story.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let item = LearningItem(
            key: "ik heb er zin in",
            dutch: "ik heb er zin in",
            english: "I'm looking forward to it",
            kind: .expression,
            cefr: "B1",
            frequencyRank: 1200,
            examples: [ExampleSentence(dutch: "Morgen naar oma? Ik heb er zin in!", english: "Grandma's tomorrow? I'm looking forward to it!")]
        )
        context.insert(item)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<LearningItem>())
        #expect(fetched.count == 1)
        #expect(fetched.first?.kind == .expression)
        #expect(fetched.first?.status == .unseen)
        #expect(fetched.first?.examples.count == 1)
    }

    @Test func savedTextDefaultsToNotBenchmark() throws {
        let text = SavedText(title: "Easy Dutch #12", type: .easyDutch, body: "Hallo!")
        #expect(text.isBenchmark == false)
        #expect(text.coverage == nil)
    }
}
