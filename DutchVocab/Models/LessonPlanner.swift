import Foundation
import SwiftData

/// Today's work, rebuilt from the data whenever it's needed (app launch, lesson start, Home).
///
/// - Reviews: cards already practised before today whose scheduled day is today or earlier.
/// - New: cards marked "Not sure" / "Don't know" in Check but never practised,
///   up to a daily limit so a big Check session can't flood the day.
/// - Cards practised today don't come back today (a missed card repeats inside its lesson).
struct DailyPlan {
    let reviews: [LearningItem]
    let new: [LearningItem]
    /// New cards waiting beyond today's limit (offered as an optional extra lesson).
    let extraNew: [LearningItem]

    var cardCount: Int { reviews.count + new.count }
    var isEmpty: Bool { cardCount == 0 }

    /// Reviews and new cards spread evenly, so no lesson is only hard new words.
    var cards: [LearningItem] { Self.interleave(reviews, new) }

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
    static func plan(_ items: [LearningItem], now: Date = .now, newPerDay: Int, calendar: Calendar = .current) -> DailyPlan {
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

        return DailyPlan(
            reviews: reviews,
            new: Array(waitingNew.prefix(budget)),
            extraNew: Array(waitingNew.dropFirst(budget))
        )
    }

    @MainActor
    static func today(in context: ModelContext, now: Date = .now) -> DailyPlan {
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        return plan(all, now: now, newPerDay: LessonSettings.newPerDay)
    }
}
