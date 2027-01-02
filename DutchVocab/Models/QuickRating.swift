import Foundation

/// Rating a card straight from a list (the map's region sheet): ✕ / ? / ✓.
/// An unchecked card is checked (as in Check); a practised one is reviewed (as in a lesson).
enum QuickAnswer: CaseIterable {
    case no, unsure, yes

    var symbol: String {
        switch self {
        case .no: "xmark"
        case .unsure: "questionmark"
        case .yes: "checkmark"
        }
    }

    var label: String {
        switch self {
        case .no: "Don't know"
        case .unsure: "Not sure"
        case .yes: "Know it"
        }
    }
}

/// The scheduling fields of a card, so a quick rating can be changed without counting twice.
struct ScheduleSnapshot {
    let status: KnowledgeStatus
    let checkedAt: Date?
    let dueDate: Date?
    let intervalDays: Double
    let repetitions: Int
    let lapses: Int
    let firstReviewedAt: Date?
    let lastReviewedAt: Date?
    let spotCheckedAt: Date?
    /// The sentence the card showed, which an answer moves into `pastSentences`.
    let nextExample: GeneratedExample?
    let pastSentences: [String]
    let kindaStreak: Int
    let drill: Drill?
    let drillsPassed: Int
    let drillsFailed: Int
    let lastDrillStyle: String
    let sayIt: (prompt: SayItPrompt?, due: Date?, interval: Double, at: Date?, passes: Int, misses: Int)

    init(_ item: LearningItem) {
        status = item.status
        checkedAt = item.checkedAt
        dueDate = item.dueDate
        intervalDays = item.intervalDays
        repetitions = item.repetitions
        lapses = item.lapses
        firstReviewedAt = item.firstReviewedAt
        lastReviewedAt = item.lastReviewedAt
        spotCheckedAt = item.spotCheckedAt
        nextExample = item.nextExample
        pastSentences = item.pastSentences
        kindaStreak = item.kindaStreak
        drill = item.drill
        drillsPassed = item.drillsPassed
        drillsFailed = item.drillsFailed
        lastDrillStyle = item.lastDrillStyle
        sayIt = (item.sayItPrompt, item.sayItDue, item.sayItInterval, item.sayItAt, item.sayItPasses, item.sayItMisses)
    }

    func restore(to item: LearningItem) {
        item.status = status
        item.checkedAt = checkedAt
        item.dueDate = dueDate
        item.intervalDays = intervalDays
        item.repetitions = repetitions
        item.lapses = lapses
        item.firstReviewedAt = firstReviewedAt
        item.lastReviewedAt = lastReviewedAt
        item.spotCheckedAt = spotCheckedAt
        item.nextExample = nextExample
        item.pastSentences = pastSentences
        item.kindaStreak = kindaStreak
        item.drill = drill
        item.drillsPassed = drillsPassed
        item.drillsFailed = drillsFailed
        item.lastDrillStyle = lastDrillStyle
        (item.sayItPrompt, item.sayItDue, item.sayItInterval) = (sayIt.prompt, sayIt.due, sayIt.interval)
        (item.sayItAt, item.sayItPasses, item.sayItMisses) = (sayIt.at, sayIt.passes, sayIt.misses)
    }
}

extension LearningItem {
    func applyQuick(_ answer: QuickAnswer, now: Date = .now) {
        if status == .unseen {
            switch answer {
            case .no: applyCheck(.unknown, now: now)
            case .unsure: applyCheck(.unsure, now: now)
            case .yes: applyCheck(.known, now: now)
            }
        } else {
            switch answer {
            case .no: applyReview(.no, now: now, sentenceShown: false)
            case .unsure: applyReview(.almost, now: now, sentenceShown: false)
            case .yes: applyReview(.yes, now: now, sentenceShown: false)
            }
        }
    }
}
