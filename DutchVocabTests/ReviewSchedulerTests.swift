import Foundation
import Testing
@testable import DutchVocab

struct ReviewSchedulerTests {
    private func item() -> LearningItem {
        let item = LearningItem(key: "zin", dutch: "de zin", english: "sentence", kind: .word, cefr: "A2", frequencyRank: 1,
                                examples: [.init(dutch: "Ik heb geen zin.", english: "a"), .init(dutch: "Wat een zin!", english: "b")])
        item.applyCheck(.unknown, now: Date(timeIntervalSince1970: 0))
        return item
    }

    @Test func yesGrowsTheGap() {
        let it = item()
        let now = Date(timeIntervalSince1970: 1_000_000)
        var gaps: [Double] = []
        for _ in 0..<4 {
            it.applyReview(.yes, now: now)
            gaps.append(it.intervalDays)
        }
        #expect(gaps == [3, 8, 20, 50])
        #expect(it.status == .learning)
        it.applyReview(.yes, now: now)
        #expect(it.status == .mastered) // 125 days
    }

    @Test func noComesBackSoonAndResets() {
        let it = item()
        let now = Date(timeIntervalSince1970: 1_000_000)
        it.applyReview(.yes, now: now)
        it.applyReview(.no, now: now)
        #expect(it.intervalDays == 0)
        #expect(it.repetitions == 0)
        #expect(it.lapses == 1)
        #expect(it.dueDate == now.addingTimeInterval(ReviewScheduler.soonDelay))
        #expect(it.isDue(at: now.addingTimeInterval(11 * 60)))
    }

    @Test func almostIsTomorrowFromScratch() {
        let it = item()
        #expect(it.previewLabel(for: .almost) == "Tomorrow")
        #expect(it.previewLabel(for: .yes) == "In 3 days")
        #expect(it.previewLabel(for: .no) == "Again soon")
    }

    @Test func newlyCheckedItemIsDue() {
        #expect(item().isDue(at: Date(timeIntervalSince1970: 10)))
    }

    @Test func examplesRotate() {
        let it = item()
        let first = it.reviewExample
        it.applyReview(.yes)
        #expect(it.reviewExample != first)
    }

    @Test func highlightFindsWordWithoutArticle() {
        #expect(ReviewView.highlight("de zin", in: "Ik heb geen zin.") != nil)
        #expect(ReviewView.highlight("denken", in: "Ik dacht het al.") == nil)
        #expect(ReviewView.highlight("zin", in: "We gaan zingen.") == nil)
    }
}
