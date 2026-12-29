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

    @Test func fallbackNeverRepeatsTheCheckSentence() {
        let it = item()
        // Item has 2 stored examples; the first was shown in Check, so reviews use the second.
        #expect(it.reviewSentence?.dutch == "Wat een zin!")
        #expect(it.reviewSentence?.isFresh == false)
    }

    @Test func freshSentenceIsUsedOnceThenRemembered() {
        let it = item()
        it.nextExample = GeneratedExample(dutch: "Heb je zin in koffie?", english: "Fancy a coffee?", target: "zin")
        #expect(it.reviewSentence?.isFresh == true)
        #expect(it.reviewSentence?.target == "zin")
        it.applyReview(.yes)
        #expect(it.nextExample == nil)
        #expect(it.pastSentences.contains("Heb je zin in koffie?"))
        #expect(it.sentenceRequest.previous.contains("Heb je zin in koffie?"))
        #expect(it.sentenceRequest.previous.contains("Ik heb geen zin.")) // the Check sentence
    }

    @Test func decodesOpenAIResponse() throws {
        let content = #"{"items":[{"key":"zin","dutch":"Heb je zin?","english":"Fancy it?","target":"zin"}]}"#
        let body = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let sentences = try OpenAIClient.decodeSentences(body)
        #expect(sentences.count == 1)
        #expect(sentences[0].target == "zin")
    }

    @Test func highlightFindsWordWithoutArticle() {
        #expect(ReviewView.highlight("de zin", in: "Ik heb geen zin.") != nil)
        #expect(ReviewView.highlight("denken", in: "Ik dacht het al.") == nil)
        #expect(ReviewView.highlight("zin", in: "We gaan zingen.") == nil)
    }
}

struct LessonSettingsTests {
    @Test func minutesBecomeCardsAndTheMixSplitsThem() {
        let mix = DailyMix(minutes: 10, newPercent: 20, spotPercent: 10)
        #expect(mix.cards == 30)
        #expect(mix.shares == (reviews: 21, new: 6, spot: 3))
        #expect(DailyMix(minutes: 5, newPercent: 0, spotPercent: 0).shares == (reviews: 15, new: 0, spot: 0))
        #expect(DailyMix(cards: 3, newPercent: 50, spotPercent: 20).shares.reviews >= 0)
    }
}

struct FadingTests {
    private func item() -> LearningItem {
        let item = LearningItem(key: "zin", dutch: "de zin", english: "sentence", kind: .word, cefr: "A2", frequencyRank: 1)
        item.applyCheck(.unknown, now: Date(timeIntervalSince1970: 0))
        return item
    }

    // MARK: S6 — everything fades, known words get tested

    @Test func kindaClimbsAShortLadder() {
        let it = item()
        let now = Date(timeIntervalSince1970: 1_000_000)
        var gaps: [Double] = []
        for _ in 0..<5 {
            it.applyReview(.almost, now: now)
            gaps.append(it.intervalDays)
        }
        #expect(gaps == [1, 2, 4, 8, 8])
    }

    @Test func kindaHalvesALongGap() {
        #expect(ReviewScheduler.nextInterval(after: .almost, interval: 50) == 25)
        #expect(ReviewScheduler.nextInterval(after: .almost, interval: 10) == 8)
    }

    @Test func labelsAreNoKindaGotIt() {
        #expect(ReviewAnswer.allCases.map(\.title) == ["No", "Kinda", "Got it"])
    }

    @Test func spotCheckConfirmedStaysKnown() {
        let it = LearningItem(key: "ja", dutch: "ja", english: "yes", kind: .word, cefr: "A1", frequencyRank: 1)
        let now = Date(timeIntervalSince1970: 1_000_000)
        it.applyCheck(.known, now: now)
        #expect(it.isSpotCheck)
        #expect(it.isDue(at: it.dueDate!))
        it.applyReview(.yes, now: it.dueDate!)
        #expect(it.isSpotCheck)   // still known (or already mastered for a long first gap)
        #expect(it.intervalDays > 30)
        it.applyReview(.yes, now: it.dueDate!)
        #expect(it.status == .mastered)
        // Mastered words still come back.
        #expect(it.isDue(at: it.dueDate!))
    }

    @Test func shakySpotCheckGoesBackToLearning() {
        let kinda = LearningItem(key: "a", dutch: "a", english: "a", kind: .word, cefr: "A1", frequencyRank: 1)
        kinda.applyCheck(.known)
        kinda.applyReview(.almost)
        #expect(kinda.status == .learning)
        #expect(kinda.intervalDays >= 7 && kinda.intervalDays <= 18) // half of 14–35 days

        let missed = LearningItem(key: "b", dutch: "b", english: "b", kind: .word, cefr: "A1", frequencyRank: 2)
        missed.applyCheck(.known)
        missed.applyReview(.no)
        #expect(missed.status == .learning && missed.intervalDays == 0 && missed.lapses == 1)
    }

    @Test func stickyAfterTwoMisses() {
        let it = item()
        it.applyReview(.no)
        #expect(!it.isSticky)
        it.applyReview(.no)
        #expect(it.isSticky)
    }

    @Test func firstCheckIsStableAndSpread() {
        #expect(ReviewScheduler.firstCheckDays(for: "gezellig") == ReviewScheduler.firstCheckDays(for: "gezellig"))
        let days = Set((0..<200).map { ReviewScheduler.firstCheckDays(for: "w\($0)") })
        #expect(days.allSatisfy { (14...35).contains(Int($0)) })
        #expect(days.count > 15)
    }
}
