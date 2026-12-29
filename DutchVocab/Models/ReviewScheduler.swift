import Foundation
import SwiftData

/// Answer to "Did you know it?" in a review (S2).
enum ReviewAnswer: CaseIterable {
    case no, almost, yes

    var title: String {
        switch self {
        case .no: "No"
        case .almost: "Kinda"
        case .yes: "Got it"
        }
    }
}

/// Reviews are split into short lessons with a clear end.
enum LessonSettings {
    static let storageKey = "lessonSize"
    static let options = [5, 10, 15, 20, 30]
    static let defaultSize = 10

    static let newPerDayKey = "newPerDay"
    static let newPerDayOptions = [5, 10, 20, 30, 50]
    static let defaultNewPerDay = 20

    static var newPerDay: Int {
        let stored = UserDefaults.standard.integer(forKey: newPerDayKey)
        return newPerDayOptions.contains(stored) ? stored : defaultNewPerDay
    }
    static let cardsPerDayKey = "cardsPerDay"
    /// 0 = no limit.
    static let cardsPerDayOptions = [20, 30, 40, 50, 70, 0]
    /// About 10 minutes a day (20 seconds a card).
    static let defaultCardsPerDay = 30
    /// The most cards in a day's plan, reviews first (0 = no limit).
    static var cardsPerDay: Int {
        let stored = UserDefaults.standard.object(forKey: cardsPerDayKey) as? Int
        return stored.map { cardsPerDayOptions.contains($0) ? $0 : defaultCardsPerDay } ?? defaultCardsPerDay
    }
    static let spotChecksKey = "spotChecksPerDay"
    static let spotChecksOptions = [0, 5, 10, 15, 20]
    static let defaultSpotChecks = 10
    /// Known and mastered words re-tested per day (S6).
    static var spotChecksPerDay: Int {
        let stored = UserDefaults.standard.object(forKey: spotChecksKey) as? Int
        return stored.map { spotChecksOptions.contains($0) ? $0 : defaultSpotChecks } ?? defaultSpotChecks
    }

    /// A missed card comes back after this many other cards in the same lesson.
    static let requeueGap = 3

    static var size: Int {
        let stored = UserDefaults.standard.integer(forKey: storageKey)
        return options.contains(stored) ? stored : defaultSize
    }

    static func lessons(for cards: Int, size: Int = size) -> Int {
        cards == 0 ? 0 : (cards + size - 1) / size
    }
}

/// Simple spaced-repetition schedule: gaps grow with each "Got it", shrink back on "No".
/// Nothing leaves the rotation: known and mastered words come back as spot checks (S6).
enum ReviewScheduler {
    /// An item whose gap reaches this many days counts as mastered.
    static let masteredDays = 60.0
    /// "No" brings the item back after this delay (and once more in the same session).
    static let soonDelay: TimeInterval = 10 * 60

    /// Next gap in days. 0 means "again soon".
    static func nextInterval(after answer: ReviewAnswer, interval: Double) -> Double {
        switch answer {
        case .no:
            return 0
        case .almost:
            // Not solid yet: a short ladder (1 → 2 → 4 → 8 days), and half the gap
            // for a card that had already reached a long one.
            if interval < 1 { return 1 }
            if interval < kindaCeiling { return min(interval * 2, kindaCeiling) }
            return max(kindaCeiling, (interval * 0.5).rounded())
        case .yes:
            return interval < 1 ? 3 : (interval * 2.5).rounded()
        }
    }

    /// "Kinda" never schedules a card further out than this, unless halving a longer gap.
    static let kindaCeiling = 8.0

    /// First spot check for a word marked "Know it" in Check: 2–5 weeks out,
    /// spread by word so a big Check session doesn't all come due on one day.
    static func firstCheckDays(for key: String) -> Double {
        Double(14 + stableHash(key) % 22)
    }

    /// Same answer on every launch (Swift's `hashValue` is randomised per process).
    static func stableHash(_ text: String) -> Int {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return Int(hash % 1_000_003)
    }

    /// Known words from before S6 had no schedule: give each a first spot check within the
    /// next four weeks (spread by word). Safe to run on every launch.
    @MainActor
    static func scheduleUntestedKnown(in context: ModelContext, now: Date = .now, calendar: Calendar = .current) {
        let all = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        let start = calendar.startOfDay(for: now)
        var changed = false
        for item in all where (item.status == .known || item.status == .mastered) && item.dueDate == nil {
            item.intervalDays = max(item.intervalDays, firstCheckDays(for: item.key))
            item.dueDate = start.addingTimeInterval(Double(stableHash(item.key) % 28) * 86_400)
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Short text under each answer button, e.g. "Tomorrow" or "In 8 days".
    static func label(forInterval days: Double) -> String {
        switch days {
        case ..<1: return "Again soon"
        case ..<2: return "Tomorrow"
        case ..<14: return "In \(Int(days)) days"
        case ..<60: return "In \(Int((days / 7).rounded())) weeks"
        default: return "In \(Int((days / 30).rounded())) months"
        }
    }
}

extension LearningItem {
    func previewLabel(for answer: ReviewAnswer) -> String {
        ReviewScheduler.label(forInterval: ReviewScheduler.nextInterval(after: answer, interval: intervalDays))
    }

    /// `sentenceShown: false` when rated without a sentence (the map's word list): the prepared
    /// fresh sentence is kept for the next lesson.
    func applyReview(_ answer: ReviewAnswer, now: Date = .now, sentenceShown: Bool = true) {
        // Remember the sentence just shown, and use a new one next time.
        if sentenceShown {
            if let shown = reviewSentence?.dutch {
                pastSentences = Array((pastSentences + [shown]).suffix(8))
            }
            nextExample = nil
        }
        if firstReviewedAt == nil { firstReviewedAt = now }
        lastReviewedAt = now
        let wasSolid = isSpotCheck
        if wasSolid { spotCheckedAt = now }
        let next = ReviewScheduler.nextInterval(after: answer, interval: intervalDays)
        switch answer {
        case .no:
            lapses += 1
            repetitions = 0
            kindaStreak = 0
        case .almost:
            kindaStreak += 1
        case .yes:
            repetitions += 1
            kindaStreak = 0
        }
        intervalDays = next
        dueDate = next == 0
            ? now.addingTimeInterval(ReviewScheduler.soonDelay)
            : Calendar.current.startOfDay(for: now).addingTimeInterval(next * 86_400)
        if next >= ReviewScheduler.masteredDays, answer == .yes {
            status = .mastered
        } else if answer == .yes, wasSolid {
            status = .known   // confirmed by a spot check
        } else {
            status = .learning
        }
    }

    /// An answer in a practice lesson (early, outside the daily plan). "Got it" only moves on to a new
    /// sentence, so practising early never pushes a word further out; "No" and "Kinda" count as usual.
    func applyPractice(_ answer: ReviewAnswer, now: Date = .now) {
        guard answer == .yes else { return applyReview(answer, now: now) }
        if let shown = reviewSentence?.dutch {
            pastSentences = Array((pastSentences + [shown]).suffix(8))
        }
        nextExample = nil
    }

    /// A known or mastered word being re-tested: is it really known?
    var isSpotCheck: Bool { status == .known || status == .mastered }

    /// Learning card missed at least twice: gets priority in stories (S6).
    var isSticky: Bool { status == .learning && lapses >= 2 }

    /// Practised in a lesson at least once (older data has no dates, so also look at the schedule).
    var hasBeenReviewed: Bool {
        firstReviewedAt != nil || repetitions > 0 || lapses > 0 || intervalDays > 0
    }

    func isDue(at date: Date = .now) -> Bool {
        guard status != .unseen else { return false }
        return (dueDate ?? (status == .learning ? .distantPast : .distantFuture)) <= date
    }

    /// Sentence for this review: the fresh AI one if ready, otherwise a stored example
    /// (rotating, and never the first one, which the Check screen already showed).
    var reviewSentence: ReviewSentence? {
        if let fresh = nextExample {
            return ReviewSentence(dutch: fresh.dutch, english: fresh.english, target: fresh.target, isFresh: true)
        }
        guard !examples.isEmpty else { return nil }
        let pool = examples.count > 1 ? Array(examples.dropFirst()) : examples
        let pick = pool[(repetitions + lapses) % pool.count]
        return ReviewSentence(dutch: pick.dutch, english: pick.english, target: dutch, isFresh: false)
    }
}

struct ReviewSentence: Equatable {
    let dutch: String
    let english: String
    /// What to highlight in the sentence.
    let target: String
    let isFresh: Bool
}
