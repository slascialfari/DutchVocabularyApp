import Foundation
import SwiftData

/// Answer to "Did you know it?" in a review (S2).
enum ReviewAnswer: CaseIterable {
    case no, almost, yes

    var title: String {
        switch self {
        case .no: "No"
        case .almost: "Almost"
        case .yes: "Yes"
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

/// Simple spaced-repetition schedule: gaps grow with each "Yes", shrink back on "No".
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
            return interval < 1 ? 1 : max(1, (interval * 1.2).rounded())
        case .yes:
            return interval < 1 ? 3 : (interval * 2.5).rounded()
        }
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

    func applyReview(_ answer: ReviewAnswer, now: Date = .now) {
        // Remember the sentence just shown, and use a new one next time.
        if let shown = reviewSentence?.dutch {
            pastSentences = Array((pastSentences + [shown]).suffix(8))
        }
        nextExample = nil
        if firstReviewedAt == nil { firstReviewedAt = now }
        lastReviewedAt = now
        let next = ReviewScheduler.nextInterval(after: answer, interval: intervalDays)
        switch answer {
        case .no:
            lapses += 1
            repetitions = 0
        case .almost:
            break
        case .yes:
            repetitions += 1
        }
        intervalDays = next
        dueDate = next == 0
            ? now.addingTimeInterval(ReviewScheduler.soonDelay)
            : Calendar.current.startOfDay(for: now).addingTimeInterval(next * 86_400)
        status = next >= ReviewScheduler.masteredDays ? .mastered : .learning
    }

    /// Practised in a lesson at least once (older data has no dates, so also look at the schedule).
    var hasBeenReviewed: Bool {
        firstReviewedAt != nil || repetitions > 0 || lapses > 0 || intervalDays > 0
    }

    func isDue(at date: Date = .now) -> Bool {
        status == .learning && (dueDate ?? .distantPast) <= date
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
