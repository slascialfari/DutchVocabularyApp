import Foundation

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

    func isDue(at date: Date = .now) -> Bool {
        status == .learning && (dueDate ?? .distantPast) <= date
    }

    /// Example sentence for the n-th review, rotating so the learner doesn't memorise one sentence.
    var reviewExample: ExampleSentence? {
        guard !examples.isEmpty else { return nil }
        return examples[(repetitions + lapses) % examples.count]
    }
}
