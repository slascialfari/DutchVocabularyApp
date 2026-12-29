import Foundation
import SwiftData

/// Today's work, rebuilt from the data whenever it's needed (app launch, lesson start, Home).
///
/// - Reviews: cards already practised before today whose scheduled day is today or earlier.
/// - New: cards marked "Not sure" / "Don't know" in Check but never practised,
///   up to a daily limit so a big Check session can't flood the day.
/// - Spot checks: known and mastered words that are due, up to a daily limit, words never
///   tested first (S6). Nothing leaves the rotation, so "known" has to stay true.
/// - Cards practised today don't come back today (a missed card repeats inside its lesson).
/// - A daily limit (cards per day) keeps the day doable: cards already done today count towards
///   it; reviews come first (shortest gap first, the easiest to forget), then spot checks, then
///   new words in the room that's left. So on a heavy review day new words pause by themselves.
///   Reviews over the limit wait for tomorrow (or a "Keep going" lesson).
struct DailyPlan {
    let reviews: [LearningItem]
    let new: [LearningItem]
    var spotChecks: [LearningItem] = []
    /// New cards waiting beyond today's limit (offered as an optional extra lesson).
    let extraNew: [LearningItem]
    /// Reviews due that didn't fit today's card limit: tomorrow, or a "Keep going" lesson now.
    var laterReviews: [LearningItem] = []

    /// What a "Keep going" lesson offers once today's cards are done: waiting reviews first.
    var extra: [LearningItem] { laterReviews + extraNew }

    var cardCount: Int { reviews.count + new.count + spotChecks.count }
    var isEmpty: Bool { cardCount == 0 }

    /// Reviews and new cards spread evenly, so no lesson is only hard new words.
    /// Spot checks spread through the day too (about 2 per 10-card lesson by default).
    var cards: [LearningItem] { Self.interleave(Self.interleave(reviews, new), spotChecks) }

    func lessons(size: Int) -> [[LearningItem]] {
        Self.split(cards, size: size)
    }

    /// Splits into lessons; a last lesson under half the size is merged into the previous one.
    static func split<T>(_ cards: [T], size: Int) -> [[T]] {
        guard size > 0, !cards.isEmpty else { return [] }
        var lessons = stride(from: 0, to: cards.count, by: size).map {
            Array(cards[$0..<min($0 + size, cards.count)])
        }
        if lessons.count > 1, let last = lessons.last, last.count * 2 < size {
            lessons.removeLast()
            lessons[lessons.count - 1].append(contentsOf: last)
        }
        return lessons
    }

    static func interleave<T>(_ a: [T], _ b: [T]) -> [T] {
        var result: [T] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            // Take from whichever list is further behind in proportion to its length.
            let aProgress = a.isEmpty ? 1 : Double(i) / Double(a.count)
            let bProgress = b.isEmpty ? 1 : Double(j) / Double(b.count)
            if j >= b.count || (i < a.count && aProgress <= bProgress) {
                result.append(a[i]); i += 1
            } else {
                result.append(b[j]); j += 1
            }
        }
        return result
    }
}

enum LessonPlanner {
    /// `cardsPerDay` 0 means no daily limit.
    static func plan(_ items: [LearningItem], now: Date = .now, newPerDay: Int, spotChecksPerDay: Int = 0,
                     cardsPerDay: Int = 0, calendar: Calendar = .current) -> DailyPlan {
        let startOfToday = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)!

        let learning = items.filter { $0.status == .learning }

        let reviews = learning
            .filter { $0.hasBeenReviewed }
            .filter { ($0.lastReviewedAt ?? .distantPast) < startOfToday }
            .filter { ($0.dueDate ?? .distantPast) < endOfToday }
            .sorted { ($0.dueDate ?? .distantPast, $0.checkOrder) < ($1.dueDate ?? .distantPast, $1.checkOrder) }

        let introducedToday = learning.filter { ($0.firstReviewedAt ?? .distantPast) >= startOfToday }.count
        let budget = max(0, newPerDay - introducedToday)
        let waitingNew = learning
            .filter { !$0.hasBeenReviewed }
            .sorted { $0.checkOrder < $1.checkOrder }

        let solid = items.filter(\.isSpotCheck)
        // Counted by spot-check date, so a word that failed its check (now learning) still counts.
        let spotDoneToday = items.filter { ($0.spotCheckedAt ?? .distantPast) >= startOfToday }.count
        let spotChecks = solid
            .filter { ($0.lastReviewedAt ?? .distantPast) < startOfToday }
            .filter { ($0.dueDate ?? .distantFuture) < endOfToday }
            .sorted {
                // Never tested first, then the most overdue.
                ($0.firstReviewedAt == nil ? 0 : 1, $0.dueDate ?? .distantPast, $0.checkOrder)
                    < ($1.firstReviewedAt == nil ? 0 : 1, $1.dueDate ?? .distantPast, $1.checkOrder)
            }
            .prefix(max(0, spotChecksPerDay - spotDoneToday))

        // Today's limit, less the cards already done today.
        let doneToday = items.filter { ($0.lastReviewedAt ?? .distantPast) >= startOfToday }.count
        var room = cardsPerDay > 0 ? max(0, cardsPerDay - doneToday) : Int.max
        let byRisk = cardsPerDay > 0
            ? reviews.sorted {
                ($0.intervalDays, $0.dueDate ?? .distantPast, $0.checkOrder)
                    < ($1.intervalDays, $1.dueDate ?? .distantPast, $1.checkOrder)
            }
            : reviews
        let todayReviews = Array(byRisk.prefix(room))
        room -= todayReviews.count
        let todaySpot = Array(spotChecks.prefix(room))
        room -= todaySpot.count
        let newCount = min(budget, room)

        return DailyPlan(
            reviews: todayReviews,
            new: Array(waitingNew.prefix(newCount)),
            spotChecks: todaySpot,
            extraNew: Array(waitingNew.dropFirst(newCount)),
            laterReviews: Array(byRisk.dropFirst(todayReviews.count))
        )
    }

    /// A practice lesson outside the daily plan: learning words already reviewed at least once,
    /// trickiest first (tricky, then one slip away, then most missed), so exercises can be tried any time.
    static func practice(_ items: [LearningItem], size: Int) -> [LearningItem] {
        let rank: (LearningItem) -> (Int, Int, Int, Int) = {
            ($0.isTricky ? 0 : 1, $0.mayNeedDrill ? 0 : 1, -$0.lapses, -$0.kindaStreak)
        }
        let seen = items.filter { $0.status == .learning && $0.hasBeenReviewed }
        let sorted = seen.enumerated().sorted { a, b in
            let ra = rank(a.element), rb = rank(b.element)
            return ra != rb ? ra < rb : a.offset < b.offset
        }
        return Array(sorted.prefix(max(0, size)).map(\.element))
    }

    @MainActor
    static func practice(in context: ModelContext, size: Int) -> [LearningItem] {
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        return practice(all.sorted { $0.checkOrder < $1.checkOrder }, size: size)
    }

    @MainActor
    static func today(in context: ModelContext, now: Date = .now) -> DailyPlan {
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        return plan(all, now: now, newPerDay: LessonSettings.newPerDay, spotChecksPerDay: LessonSettings.spotChecksPerDay,
                    cardsPerDay: LessonSettings.cardsPerDay)
    }
}
