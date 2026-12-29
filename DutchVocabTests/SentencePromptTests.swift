import Foundation
import SwiftData
import Testing
@testable import DutchVocab

@MainActor
struct SentencePromptTests {
    @Test func outdatedSentencesAreDroppedOncePerPromptVersion() throws {
        let container = try ModelContainer(for: LearningItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let defaults = try #require(UserDefaults(suiteName: "SentencePromptTests-\(UUID())"))
        let item = LearningItem(key: "nog niet", dutch: "nog niet", english: "not yet", kind: .expression, cefr: "A1", frequencyRank: 1)
        item.nextExample = GeneratedExample(dutch: "Old sentence.", english: "Old.", target: "nog niet")
        context.insert(item)

        SentenceService.discardOutdated(in: context, defaults: defaults)
        #expect(item.nextExample == nil)
        #expect(defaults.integer(forKey: SentenceService.promptVersionKey) == SentenceService.promptVersion)

        // Written with the new prompt: kept.
        item.nextExample = GeneratedExample(dutch: "New sentence.", english: "New.", target: "nog niet")
        SentenceService.discardOutdated(in: context, defaults: defaults)
        #expect(item.nextExample != nil)
    }

    @Test func sentenceWithSceneDecodes() throws {
        let content = #"{"items":[{"key":"k","scene":"At the station","dutch":"De trein is nog niet hier.","english":"The train isn't here yet.","target":"nog niet"}]}"#
        struct Items: Decodable { let items: [GeneratedSentence] }
        let items = try JSONDecoder().decode(Items.self, from: Data(content.utf8))
        #expect(items.items.first?.target == "nog niet")
    }
}
