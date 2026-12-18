import Foundation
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

    @Test func newCardsAreCappedPerDay() {
        let items = (1...30).map(item)
        let plan = LessonPlanner.plan(items, now: now, newPerDay: 20, calendar: cal)
        #expect(plan.new.count == 20)
        #expect(plan.extraNew.count == 10)
        #expect(plan.reviews.isEmpty)
    }

    @Test func newCardsIntroducedTodayCountTowardsTheCap() {
        let items = (1...30).map(item)
        for it in items.prefix(15) { it.applyReview(.yes, now: now) }
        let plan = LessonPlanner.plan(items, now: now, newPerDay: 20, calendar: cal)
        #expect(plan.new.count == 5)
    }

    @Test func reviewsDueTodayAreIncludedButNotOnesPractisedToday() {
        let dueToday = item(1)
        dueToday.applyReview(.yes, now: now.addingTimeInterval(-3 * day))   // due today
        let dueLater = item(2)
        dueLater.applyReview(.yes, now: now.addingTimeInterval(-1 * day))   // due in 2 days
        let missedToday = item(3)
        missedToday.applyReview(.no, now: now)                              // repeats tomorrow, not today
        let plan = LessonPlanner.plan([dueToday, dueLater, missedToday], now: now, newPerDay: 20, calendar: cal)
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
}
