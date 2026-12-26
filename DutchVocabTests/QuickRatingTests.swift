import Foundation
import Testing
@testable import DutchVocab

struct QuickRatingTests {
    private func item() -> LearningItem {
        LearningItem(key: "zin", dutch: "de zin", english: "sentence", kind: .word, cefr: "A2", frequencyRank: 1)
    }

    @Test func uncheckedCardIsCheckedLikeInCheck() {
        let known = item(), unsure = item(), unknown = item()
        known.applyQuick(.yes)
        unsure.applyQuick(.unsure)
        unknown.applyQuick(.no)
        #expect(known.status == .known && known.mapState() == .likely)
        #expect(unsure.status == .learning && !unsure.hasBeenReviewed)
        #expect(unknown.status == .learning)
    }

    @Test func practisedCardIsReviewedAndKeepsItsPreparedSentence() {
        let it = item()
        it.applyCheck(.unknown)
        it.applyReview(.yes)                                  // gap 3 days
        it.nextExample = GeneratedExample(dutch: "Heb je zin?", english: "Fancy it?", target: "zin")
        it.applyQuick(.yes)
        #expect(it.intervalDays == 8)
        #expect(it.nextExample != nil)                         // no sentence was shown, so it stays
        it.applyQuick(.no)
        #expect(it.intervalDays == 0 && it.lapses == 1)
    }

    @Test func changingTheAnswerReplacesIt() {
        let it = item()
        it.applyCheck(.unknown)
        it.applyReview(.yes)
        let before = ScheduleSnapshot(it)
        it.applyQuick(.no)                                     // mis-tap
        before.restore(to: it)
        it.applyQuick(.yes)                                    // the answer meant
        #expect(it.intervalDays == 8 && it.lapses == 0)        // as if only "yes" was given
    }
}

@MainActor
struct UndoAnswerTests {
    @Test func snapshotRestoresScheduleAndSentence() {
        let item = LearningItem(key: "zin", dutch: "de zin", english: "sentence", kind: .word, cefr: "A2", frequencyRank: 1)
        item.applyCheck(.unknown)
        item.applyReview(.yes)
        item.nextExample = GeneratedExample(dutch: "Ik heb een zin.", english: "I have a sentence.", target: "zin")
        let before = ScheduleSnapshot(item)
        item.applyReview(.no)                       // the mistake
        #expect(item.nextExample == nil && item.lapses == 1)
        before.restore(to: item)
        #expect(item.nextExample?.dutch == "Ik heb een zin.")
        #expect(item.lapses == 0 && item.repetitions == before.repetitions)
        #expect(item.dueDate == before.dueDate && item.pastSentences == before.pastSentences)
    }
}
