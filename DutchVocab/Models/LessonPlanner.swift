import Foundation
import SwiftData

/// How much to practise each day and in what mix (Settings). The day's cards follow from it.
struct DailyMix: Equatable {
    static let secondsPerCard = 20

    /// Cards in a day's session.
    var cards: Int
    /// Share of the day for new words and for spot checks (percent); reviews get the rest.
    var newPercent: Int
    var spotPercent: Int
    /// When more reviews are due than their share, new words pause and reviews take their room.
    var pauseNewWhenBehind = true
    /// Say it cards a day (R2), on top of the cards.
    var sayIt = 0

    init(cards: Int, newPercent: Int, spotPercent: Int, pauseNewWhenBehind: Bool = true, sayIt: Int = 0) {
        self.cards = max(0, cards)
        self.newPercent = newPercent
        self.spotPercent = spotPercent
        self.pauseNewWhenBehind = pauseNewWhenBehind
        self.sayIt = max(0, sayIt)
    }

    init(minutes: Int, newPercent: Int, spotPercent: Int, pauseNewWhenBehind: Bool = true, sayIt: Int = 0) {
        self.init(cards: minutes * 60 / Self.secondsPerCard, newPercent: newPercent,
                  spotPercent: spotPercent, pauseNewWhenBehind: pauseNewWhenBehind, sayIt: sayIt)
    }

    /// The day's cards split by the mix: (reviews, new, spot checks).
    var shares: (reviews: Int, new: Int, spot: Int) {
        let new = Int((Double(cards) * Double(newPercent) / 100).rounded())
        let spot = min(cards - new, Int((Double(cards) * Double(spotPercent) / 100).rounded()))
        return (cards - new - spot, new, spot)
    }
}

/// Today's work, rebuilt from the data whenever it's needed (app launch, the session, Home).
/// One session a day: close it any time; reopened, it picks up with what's left.
///
/// - The day holds `DailyMix.cards` cards (time per day), cards already done today included.
/// - New words: at most their share, oldest marked first; paused when reviews are behind.
/// - Spot checks: known and mastered words that are due, at most their share, never-tested first (S6).
/// - Reviews: cards practised before today that are due, shortest gap first (the easiest to
///   forget), their share plus any room the others leave. Reviews that don't fit wait for
///   tomorrow, or a "Keep going" round once the day is done.
/// - Cards practised today don't come back today (a missed card repeats inside the session).
struct DailyPlan {
    let reviews: [LearningItem]
    let new: [LearningItem]
    var spotChecks: [LearningItem] = []
    /// New cards waiting beyond today's share (offered once the day is done).
    let extraNew: [LearningItem]
    /// Reviews due that didn't fit today: tomorrow, or a "Keep going" round now.
    var laterReviews: [LearningItem] = []
    /// Cards already practised today.
    var doneToday = 0
    /// Say it cards for today (R2), and how many are done.
    var sayIt: [LearningItem] = []
    var doneSayIt = 0

    var cardCount: Int { reviews.count + new.count + spotChecks.count + sayIt.count }
    var isEmpty: Bool { cardCount == 0 }
    /// Today's whole session: done plus still to do.
    var total: Int { doneToday + doneSayIt + cardCount }

    /// What a "Keep going" round offers once today's cards are done: waiting reviews first.
    var extra: [LearningItem] { laterReviews + extraNew }

    /// Reviews and new cards spread evenly, so no stretch is only hard new words;
    /// spot checks spread through the session too.
    var cards: [LearningItem] { Self.interleave(Self.interleave(reviews, new), spotChecks) }

    /// Splits into rounds; a last round under half the size is merged into the previous one.
    static func split<T>(_ cards: [T], size: Int) -> [[T]] {
        guard size > 0, !cards.isEmpty else { return [] }
        var rounds = stride(from: 0, to: cards.count, by: size).map {
            Array(cards[$0..<min($0 + size, cards.count)])
        }
        if rounds.count > 1, let last = rounds.last, last.count * 2 < size {
            rounds.removeLast()
            rounds[rounds.count - 1].append(contentsOf: last)
        }
        return rounds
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
    static func plan(_ items: [LearningItem], now: Date = .now, mix: DailyMix,
                     calendar: Calendar = .current) -> DailyPlan {
        let startOfToday = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)!

        let learning = items.filter { $0.status == .learning }

        // Due reviews, the most fragile (shortest gap) first, then the most overdue.
        let reviews = learning
            .filter { $0.hasBeenReviewed }
            .filter { ($0.lastReviewedAt ?? .distantPast) < startOfToday }
            .filter { ($0.dueDate ?? .distantPast) < endOfToday }
            .sorted {
                ($0.intervalDays, $0.dueDate ?? .distantPast, $0.checkOrder)
                    < ($1.intervalDays, $1.dueDate ?? .distantPast, $1.checkOrder)
            }

        let waitingNew = learning
            .filter { !$0.hasBeenReviewed }
            .sorted { $0.checkOrder < $1.checkOrder }

        let spotPool = items.filter(\.isSpotCheck)
            .filter { ($0.lastReviewedAt ?? .distantPast) < startOfToday }
            .filter { ($0.dueDate ?? .distantFuture) < endOfToday }
            .sorted {
                // Never tested first, then the most overdue.
                ($0.firstReviewedAt == nil ? 0 : 1, $0.dueDate ?? .distantPast, $0.checkOrder)
                    < ($1.firstReviewedAt == nil ? 0 : 1, $1.dueDate ?? .distantPast, $1.checkOrder)
            }

        // What's already done today, by kind.
        let doneToday = items.filter { ($0.lastReviewedAt ?? .distantPast) >= startOfToday }.count
        let doneNew = learning.filter { ($0.firstReviewedAt ?? .distantPast) >= startOfToday }.count
        // Counted by spot-check date, so a word that failed its check (now learning) still counts.
        let doneSpot = items.filter { ($0.spotCheckedAt ?? .distantPast) >= startOfToday }.count
        let doneReviews = max(0, doneToday - doneNew - doneSpot)

        let shares = mix.shares
        var wantReviews = max(0, shares.reviews - doneReviews)
        var wantNew = max(0, shares.new - doneNew)
        let wantSpot = max(0, shares.spot - doneSpot)
        let behind = mix.pauseNewWhenBehind && reviews.count > wantReviews
        if behind {
            wantReviews += wantNew
            wantNew = 0
        }

        var room = max(0, mix.cards - doneToday)
        var takeReviews = min(reviews.count, wantReviews, room)
        room -= takeReviews
        let takeSpot = min(spotPool.count, wantSpot, room)
        room -= takeSpot
        let takeNew = min(waitingNew.count, wantNew, room)
        room -= takeNew
        // Room the others don't use (too few new words or spot checks) goes to reviews.
        takeReviews += min(reviews.count - takeReviews, room)

        // Say it: verbs and expressions I recognise, due, not already on today's cards; the ones I
        // added first, then never tried (most useful, most common), then the most overdue.
        let today = Set((Array(reviews.prefix(takeReviews)) + Array(waitingNew.prefix(takeNew))
                         + Array(spotPool.prefix(takeSpot))).map(\.key))
        let doneSayIt = items.filter { ($0.sayItAt ?? .distantPast) >= startOfToday }.count
        let sayItPool = items
            .filter { $0.isSayItCandidate && $0.isSayItDue(before: endOfToday) && !today.contains($0.key) }
            .filter { ($0.sayItAt ?? .distantPast) < startOfToday }
            .sorted {
                ($0.sayItPinned ? 0 : 1, $0.sayItAt == nil ? 0 : 1, -$0.usefulness, $0.sayItDue ?? .distantPast, $0.frequencyRank)
                    < ($1.sayItPinned ? 0 : 1, $1.sayItAt == nil ? 0 : 1, -$1.usefulness, $1.sayItDue ?? .distantPast, $1.frequencyRank)
            }

        return DailyPlan(
            reviews: Array(reviews.prefix(takeReviews)),
            new: Array(waitingNew.prefix(takeNew)),
            spotChecks: Array(spotPool.prefix(takeSpot)),
            extraNew: Array(waitingNew.dropFirst(takeNew)),
            laterReviews: Array(reviews.dropFirst(takeReviews)),
            doneToday: doneToday,
            sayIt: Array(sayItPool.prefix(max(0, mix.sayIt - doneSayIt))),
            doneSayIt: doneSayIt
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
        return plan(all, now: now, mix: LessonSettings.mix)
    }
}
