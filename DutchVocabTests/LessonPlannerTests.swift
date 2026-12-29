import Foundation
import SwiftData
import Testing
@testable import DutchVocab

struct LessonPlannerTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return c
    }()
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))! }
    private var day: TimeInterval { 86_400 }

    private func item(_ n: Int) -> LearningItem {
        let it = LearningItem(key: "w\(n)", dutch: "w\(n)", english: "x", kind: .word, cefr: "A1", frequencyRank: n, checkOrder: n)
        it.applyCheck(.unknown, now: now.addingTimeInterval(-2 * day))
        return it
    }

    private func mix(_ cards: Int = 30, new: Int = 20, spot: Int = 0, pause: Bool = true) -> DailyMix {
        DailyMix(cards: cards, newPercent: new, spotPercent: spot, pauseNewWhenBehind: pause)
    }

    @Test func newCardsTakeTheirShare() {
        let items = (1...30).map(item)
        let plan = LessonPlanner.plan(items, now: now, mix: mix(), calendar: cal)
        #expect(plan.new.count == 6)          // 20% of 30
        #expect(plan.extraNew.count == 24)
        #expect(plan.reviews.isEmpty)
    }

    @Test func newCardsIntroducedTodayCountTowardsTheirShare() {
        let items = (1...30).map(item)
        for it in items.prefix(10) { it.applyReview(.yes, now: now) }
        let plan = LessonPlanner.plan(items, now: now, mix: mix(new: 50), calendar: cal)
        #expect(plan.new.count == 5)          // 15 of 30, 10 already done
        #expect(plan.doneToday == 10)
        #expect(plan.total == 15)
    }

    @Test func reviewsDueTodayAreIncludedButNotOnesPractisedToday() {
        let dueToday = item(1)
        dueToday.applyReview(.yes, now: now.addingTimeInterval(-3 * day))   // due today
        let dueLater = item(2)
        dueLater.applyReview(.yes, now: now.addingTimeInterval(-1 * day))   // due in 2 days
        let missedToday = item(3)
        missedToday.applyReview(.no, now: now)                              // repeats tomorrow, not today
        let plan = LessonPlanner.plan([dueToday, dueLater, missedToday], now: now, mix: mix(), calendar: cal)
        #expect(plan.reviews.map(\.key) == ["w1"])
        #expect(plan.new.isEmpty)
    }

    @Test func smallLastLessonIsMerged() {
        #expect(DailyPlan.split(Array(1...23), size: 10).map(\.count) == [10, 13])
        #expect(DailyPlan.split(Array(1...26), size: 10).map(\.count) == [10, 10, 6])
        #expect(DailyPlan.split(Array(1...3), size: 10).map(\.count) == [3])
    }

    @Test func reviewsAndNewAreMixed() {
        let mixed = DailyPlan.interleave(["r1", "r2", "r3", "r4"], ["n1", "n2"])
        #expect(mixed.count == 6)
        #expect(mixed.firstIndex(of: "n1")! < 3) // a new card appears early, not only at the end
    }

    // MARK: S6 — spot checks

    private func known(_ n: Int, checkedDaysAgo: Double = 40) -> LearningItem {
        let it = LearningItem(key: "k\(n)", dutch: "k\(n)", english: "x", kind: .word, cefr: "A1", frequencyRank: n, checkOrder: n)
        it.applyCheck(.known, now: now.addingTimeInterval(-checkedDaysAgo * day))
        return it
    }

    @Test func dueKnownWordsBecomeSpotChecksUpToTheLimit() {
        let items = (1...15).map { known($0) } + [known(99, checkedDaysAgo: 1)]   // the last isn't due yet
        let plan = LessonPlanner.plan(items, now: now, mix: mix(new: 20, spot: 20), calendar: cal)
        #expect(plan.spotChecks.count == 6)   // 20% of 30
        #expect(!plan.spotChecks.contains { $0.key == "k99" })
        #expect(plan.cardCount == 6)          // nothing else to do: the day is shorter, not padded
        #expect(LessonPlanner.plan(items, now: now, mix: mix(spot: 0), calendar: cal).spotChecks.isEmpty)
    }

    @Test func neverTestedWordsAreSpotCheckedFirst() {
        let tested = known(1, checkedDaysAgo: 200)
        tested.applyReview(.yes, now: now.addingTimeInterval(-100 * day))   // confirmed once, due again
        let untested = known(2)
        let plan = LessonPlanner.plan([tested, untested], now: now, mix: mix(spot: 20), calendar: cal)
        #expect(plan.spotChecks.map(\.key) == ["k2", "k1"])
    }

    @Test func spotChecksDoneTodayCountTowardsTheLimit() {
        let items = (1...15).map { known($0) }
        for it in items.prefix(3) { it.applyReview(.yes, now: now) }
        items[3].applyReview(.almost, now: now)   // failed its check: now learning, still counts
        let plan = LessonPlanner.plan(items, now: now, mix: mix(spot: 20), calendar: cal)
        #expect(plan.spotChecks.count == 2)   // 6, of which 4 done today
    }

    @Test func spotChecksAreSpreadThroughTheSession() {
        let items = (1...16).map(item) + (1...4).map { known($0) }
        let plan = LessonPlanner.plan(items, now: now, mix: mix(new: 50, spot: 20), calendar: cal)
        let spots = plan.cards.enumerated().filter { $0.element.isSpotCheck }.map(\.offset)
        #expect(spots.count == 4)
        #expect(spots.first! < 6 && spots.last! > 12)
    }

    @MainActor @Test func existingKnownWordsGetAFirstCheckWithinFourWeeks() throws {
        let container = try ModelContainer(for: LearningItem.self, SavedText.self, Story.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let old = LearningItem(key: "oud", dutch: "oud", english: "old", kind: .word, cefr: "A1", frequencyRank: 1)
        old.status = .known   // marked known before S6, no schedule
        context.insert(old)
        ReviewScheduler.scheduleUntestedKnown(in: context, now: now, calendar: cal)
        let due = try #require(old.dueDate)
        #expect(due >= cal.startOfDay(for: now) && due < now.addingTimeInterval(28 * day))
        // Running it again changes nothing.
        ReviewScheduler.scheduleUntestedKnown(in: context, now: now.addingTimeInterval(5 * day), calendar: cal)
        #expect(old.dueDate == due)
    }
}

struct DailyMixTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return c
    }()
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))! }
    private var day: TimeInterval { 86_400 }

    private func waiting(_ n: Int) -> LearningItem {
        let it = LearningItem(key: "w\(n)", dutch: "w\(n)", english: "x", kind: .word, cefr: "A1", frequencyRank: n, checkOrder: n)
        it.applyCheck(.unknown, now: now.addingTimeInterval(-10 * day))
        return it
    }

    /// A card first practised `daysAgo` days ago with Yes, so it's due today.
    private func due(_ n: Int, daysAgo: Double = 3) -> LearningItem {
        let it = waiting(n)
        it.applyReview(.yes, now: now.addingTimeInterval(-daysAgo * day))
        return it
    }

    private func mix(_ cards: Int = 30, new: Int = 20, spot: Int = 0, pause: Bool = true) -> DailyMix {
        DailyMix(cards: cards, newPercent: new, spotPercent: spot, pauseNewWhenBehind: pause)
    }

    @Test func theDayFollowsTheMix() {
        let items = (1...40).map { due($0) } + (41...60).map(waiting)
        let plan = LessonPlanner.plan(items, now: now, mix: mix(pause: false), calendar: cal)
        #expect(plan.cardCount == 30)
        #expect(plan.reviews.count == 24)
        #expect(plan.new.count == 6)
        #expect(plan.laterReviews.count == 16)
    }

    @Test func newWordsPauseWhenReviewsPileUp() {
        let items = (1...40).map { due($0) } + (41...60).map(waiting)
        let plan = LessonPlanner.plan(items, now: now, mix: mix(), calendar: cal)
        #expect(plan.reviews.count == 30)
        #expect(plan.new.isEmpty)
        #expect(plan.laterReviews.count == 10)
        #expect(plan.extra.count == 30)          // 10 reviews, then the 20 new words
        let reviewsFirst = plan.extra.prefix(10).allSatisfy { $0.hasBeenReviewed }
        #expect(reviewsFirst)
    }

    @Test func newWordsDontGoBeyondTheirShare() {
        let items = (1...5).map { due($0) } + (6...45).map(waiting)
        let plan = LessonPlanner.plan(items, now: now, mix: mix(), calendar: cal)
        #expect(plan.reviews.count == 5)
        #expect(plan.new.count == 6)
        #expect(plan.cardCount == 11)            // a short day rather than a pile of new words
    }

    @Test func roomNewWordsDontUseGoesToReviews() {
        let items = (1...40).map { due($0) } + (41...42).map(waiting)
        let plan = LessonPlanner.plan(items, now: now, mix: mix(pause: false), calendar: cal)
        #expect(plan.new.count == 2)
        #expect(plan.reviews.count == 28)
    }

    @Test func reopeningPicksUpWhatsLeft() {
        let items = (1...40).map { due($0) }
        let first = LessonPlanner.plan(items, now: now, mix: mix(), calendar: cal)
        for it in first.cards.prefix(12) { it.applyReview(.yes, now: now) }
        let later = LessonPlanner.plan(items, now: now.addingTimeInterval(3600), mix: mix(), calendar: cal)
        #expect(later.doneToday == 12)
        #expect(later.cardCount == 18)
        #expect(later.total == 30)
        #expect(Set(later.cards.map(\.key)).isDisjoint(with: first.cards.prefix(12).map(\.key)))
    }

    @Test func shortestGapComesFirstWhenOverTheDay() {
        let fragile = waiting(1)
        fragile.applyReview(.no, now: now.addingTimeInterval(-1 * day))   // gap 0, due again
        let steady = (2...6).map { due($0, daysAgo: 3) }
        let tight = LessonPlanner.plan([fragile] + steady, now: now, mix: mix(1, new: 0), calendar: cal)
        #expect(tight.reviews.map(\.key) == ["w1"])
    }
}
