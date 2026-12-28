import Foundation
import SwiftData
import Testing
@testable import DutchVocab

struct LinkStrengthTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }

    @Test func memoryGivesTheLinkItsState() {
        let soon = now.addingTimeInterval(86_400 * 2), past = now.addingTimeInterval(-86_400 * 2)
        #expect(LinkStrength.memoryState(interval: 0, due: soon, now: now, calendar: calendar) == .new)
        #expect(LinkStrength.memoryState(interval: 3, due: soon, now: now, calendar: calendar) == .growing)
        #expect(LinkStrength.memoryState(interval: 21, due: soon, now: now, calendar: calendar) == .solid)
        #expect(LinkStrength.memoryState(interval: 50, due: past, now: now, calendar: calendar) == .fading)
    }

    @Test func aLinkIsNoStrongerThanItsWordsOrItsMemory() {
        let soon = now.addingTimeInterval(86_400 * 2)
        #expect(LinkStrength.state(words: .solid, memory: nil, now: now) == .solid)
        #expect(LinkStrength.state(words: .solid, memory: (3, soon), now: now) == .growing)
        #expect(LinkStrength.state(words: .new, memory: (30, soon), now: now) == .new)
        #expect(LinkStrength.state(words: .unseen, memory: (30, soon), now: now) == .unseen)
    }

    @Test func gapsGrowLikeCards() {
        #expect(LinkStrength.nextInterval(after: true, current: 0) == 3)
        #expect(LinkStrength.nextInterval(after: true, current: 3) == 8)
        #expect(LinkStrength.nextInterval(after: true, current: 8) == 20)
        #expect(LinkStrength.nextInterval(after: false, current: 20) == 10)
        #expect(LinkStrength.nextInterval(after: false, current: 1) == 1)
    }

    /// "het water" and "het water breekt" are linked in the shipped network.
    @MainActor @Test func wordsRecalledTogetherStrengthenTheirLink() throws {
        let container = try ModelContainer(for: LearningItem.self, NetworkLink.self, LinkMemory.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let water = LearningItem(key: "het water", dutch: "het water", english: "water", kind: .word, cefr: "A1", frequencyRank: 1)
        let breaks = LearningItem(key: "het water breekt", dutch: "het water breekt", english: "the waters break",
                                  kind: .expression, cefr: "B1", frequencyRank: 1)
        for item in [water, breaks] {
            context.insert(item)
            item.status = .learning
            item.lastReviewedAt = now
            item.intervalDays = 3
        }
        try context.save()

        LinkStrength.record(.yes, for: water, in: context, now: now, calendar: calendar)
        let key = LinkStrength.key("het water", "het water breekt")
        var memory = try #require(try context.fetch(FetchDescriptor<LinkMemory>()).first { $0.key == key })
        #expect(memory.intervalDays == 3)
        #expect(memory.reinforcements == 1)

        // Only once a day.
        LinkStrength.record(.yes, for: breaks, in: context, now: now.addingTimeInterval(60), calendar: calendar)
        memory = try #require(try context.fetch(FetchDescriptor<LinkMemory>()).first { $0.key == key })
        #expect(memory.intervalDays == 3)

        // A miss weakens it and brings it back tomorrow.
        LinkStrength.record(.no, for: water, in: context, now: now.addingTimeInterval(120), calendar: calendar)
        memory = try #require(try context.fetch(FetchDescriptor<LinkMemory>()).first { $0.key == key })
        #expect(memory.intervalDays == 2)
        #expect(memory.dueDate == calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)))
    }

    @MainActor @Test func aWordNotRecalledTodayDoesNotStrengthen() throws {
        let container = try ModelContainer(for: LearningItem.self, NetworkLink.self, LinkMemory.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let water = LearningItem(key: "het water", dutch: "het water", english: "water", kind: .word, cefr: "A1", frequencyRank: 1)
        let breaks = LearningItem(key: "het water breekt", dutch: "het water breekt", english: "x", kind: .expression,
                                  cefr: "B1", frequencyRank: 1)
        context.insert(water)
        context.insert(breaks)
        breaks.lastReviewedAt = now.addingTimeInterval(-86_400 * 3)
        breaks.intervalDays = 3
        LinkStrength.record(.yes, for: water, in: context, now: now, calendar: calendar)
        #expect(try context.fetch(FetchDescriptor<LinkMemory>()).isEmpty)
    }
}
