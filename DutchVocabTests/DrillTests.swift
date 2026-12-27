import Foundation
import Testing
@testable import DutchVocab

@MainActor
struct TrickyWordTests {
    private func item(_ key: String = "uitstellen") -> LearningItem {
        let item = LearningItem(key: key, dutch: key, english: "to postpone", kind: .separableVerb, cefr: "B1", frequencyRank: 5000)
        item.applyCheck(.unknown)
        return item
    }

    @Test func twoLapsesOrTwoKindasInARowMakeAWordTricky() {
        let a = item()
        a.applyReview(.no)
        #expect(!a.isTricky && a.mayNeedDrill)
        a.applyReview(.no)
        #expect(a.isTricky)

        let b = item("lastig")
        b.applyReview(.almost)
        #expect(b.kindaStreak == 1 && !b.isTricky && b.mayNeedDrill)
        b.applyReview(.almost)
        #expect(b.isTricky)
        b.applyReview(.yes)                      // "Got it" ends the run
        #expect(b.kindaStreak == 0 && !b.isTricky)
    }

    @Test func followUpReplacesTheRepeatForTrickyWords() {
        #expect(DrillSettings.followUp(after: .no, isTricky: true, alreadyFollowed: false, drillsInLesson: 0) == .drill)
        #expect(DrillSettings.followUp(after: .almost, isTricky: true, alreadyFollowed: false, drillsInLesson: 2) == .drill)
        #expect(DrillSettings.followUp(after: .yes, isTricky: true, alreadyFollowed: false, drillsInLesson: 0) == .none)
        // Plain missed card: the flashcard comes back; a plain "Kinda" doesn't.
        #expect(DrillSettings.followUp(after: .no, isTricky: false, alreadyFollowed: false, drillsInLesson: 0) == .requeue)
        #expect(DrillSettings.followUp(after: .almost, isTricky: false, alreadyFollowed: false, drillsInLesson: 0) == .none)
        // Lesson limit reached: back to the flashcard. One follow-up per card.
        #expect(DrillSettings.followUp(after: .no, isTricky: true, alreadyFollowed: false, drillsInLesson: 3) == .requeue)
        #expect(DrillSettings.followUp(after: .no, isTricky: true, alreadyFollowed: true, drillsInLesson: 0) == .none)
    }

    @Test func wrongTapAfterKindaCountsAsALapse() {
        let a = item()
        a.applyReview(.yes)
        a.applyReview(.almost)
        let interval = a.intervalDays
        a.applyDrill(correct: false, after: .almost)
        #expect(a.lapses == 1 && a.intervalDays == 0 && a.drillsFailed == 1 && a.kindaStreak == 0)
        #expect(interval > 0)
        #expect((a.dueDate ?? .distantFuture) < Date.now.addingTimeInterval(3600))
    }

    @Test func wrongTapAfterNoDoesNotCountTwiceAndRightTapChangesNothing() {
        let a = item()
        a.applyReview(.no)
        a.applyDrill(correct: false, after: .no)
        #expect(a.lapses == 1 && a.drillsFailed == 1)
        let due = a.dueDate
        a.applyDrill(correct: true, after: .no)
        #expect(a.lapses == 1 && a.drillsPassed == 1 && a.dueDate == due)
    }

    @Test func finishingAnExerciseRemembersItAndUndoRestoresIt() {
        let a = item()
        a.drill = Drill(style: .gap, prompt: "Pick the word that fits", text: "Ik wil het niet ___.",
                        english: "I don't want to postpone it.", answer: "uitstellen",
                        distractors: ["bereiken", "afspreken"], why: "", web: [])
        let before = ScheduleSnapshot(a)
        a.applyDrill(correct: false, after: .almost)
        a.finishDrill()
        #expect(a.drill == nil && a.lastDrillStyle == "gap")
        #expect(a.pastSentences.last == "Ik wil het niet uitstellen.")
        before.restore(to: a)
        #expect(a.drill?.answer == "uitstellen" && a.lapses == 0 && a.drillsFailed == 0 && a.pastSentences.isEmpty)
    }
}

struct DrillTests {
    private func gap(_ text: String = "Ik wil het niet ___.", answer: String = "uitstellen",
                     distractors: [String] = ["bereiken", "afspreken"]) -> Drill {
        Drill(style: .gap, prompt: "Pick", text: text, english: "", answer: answer,
              distractors: distractors, why: "", web: [])
    }

    @Test func gapNeedsOneGapAndTwoDistinctWrongOptions() {
        #expect(gap().isValid)
        #expect(!gap("Ik wil het niet.").isValid)
        #expect(!gap("___ en ___").isValid)
        #expect(!gap(distractors: ["bereiken"]).isValid)
        #expect(!gap(distractors: ["bereiken", "Uitstellen"]).isValid)
        #expect(gap().parts.before == "Ik wil het niet " && gap().parts.after == ".")
        #expect(gap().filled == "Ik wil het niet uitstellen.")
    }

    @Test func optionsAreMixedTheSameWayEveryTime() {
        let d = gap()
        #expect(Set(d.options) == ["uitstellen", "bereiken", "afspreken"])
        #expect(d.options == gap().options)
        #expect(d.isCorrect("Uitstellen") && !d.isCorrect("bereiken"))
    }

    @Test func orderChunkHasSingleWordDecoysNotInTheChunk() {
        let ok = Drill(style: .order, prompt: "Build it", text: "It's your turn", english: "",
                       answer: "aan de beurt", distractors: ["op"], why: "", web: [])
        #expect(ok.isValid)
        #expect(ok.tiles.sorted() == ["aan", "beurt", "de", "op"])
        var bad = ok
        bad.distractors = ["de"]
        #expect(!bad.isValid)
        bad.distractors = ["op de"]
        #expect(!bad.isValid)
        bad = ok
        bad.answer = "beurt"
        #expect(!bad.isValid)
    }

    @Test func webHidesExactlyOneOfItsNodes() {
        let nodes = [WebNode(dutch: "de tandarts", english: "dentist", link: "family"),
                     WebNode(dutch: "poetsen", english: "to brush", link: "known"),
                     WebNode(dutch: "naar de tandarts gaan", english: "go to the dentist", link: "phrase"),
                     WebNode(dutch: "de mond", english: "mouth", link: "related"),
                     WebNode(dutch: "de praktijk", english: "practice", link: "situation")]
        let ok = Drill(style: .web, prompt: "Which word is missing?", text: "", english: "",
                       answer: "de tandarts", distractors: ["de stoel", "het raam"], why: "", web: nodes)
        #expect(ok.isValid)
        var bad = ok
        bad.answer = "de keuken"
        #expect(!bad.isValid)
        bad = ok
        bad.distractors = ["de mond", "het raam"]
        #expect(!bad.isValid)
        bad = ok
        bad.web = Array(nodes.prefix(3))
        #expect(!bad.isValid)
    }

    @Test func meaningNeedsALineAndTwoWrongOptions() {
        let ok = Drill(style: .meaning, prompt: "What does **toch** add here?",
                       text: "A: Ik kan niet komen.\nB: Kom **toch** even!", english: "",
                       answer: "a friendly push", distractors: ["surprise", "a complaint"], why: "", web: [])
        #expect(ok.isValid)
        var bad = ok
        bad.text = " "
        #expect(!bad.isValid)
    }

    @Test func eachWordClassHasAStyleThatSuitsIt() {
        #expect(WordClass.concreteNoun.preferredStyle == .web)
        #expect(WordClass.verb.preferredStyle == .gap)
        #expect(WordClass.connector.preferredStyle == .gap)
        #expect(WordClass.particle.preferredStyle == .meaning)
        #expect(WordClass.expression.preferredStyle == .order)
    }

    @MainActor
    @Test func writtenExerciseIsStoredOnlyWhenUsable() {
        let item = LearningItem(key: "tand", dutch: "de tand", english: "tooth", kind: .word, cefr: "A2", frequencyRank: 4000)
        let nodes = (0..<5).map { WebNode(dutch: "w\($0)", english: "", link: "related") }
        let good = DrillService.Written(key: "tand", wordClass: "concrete noun", style: .web, prompt: "?", text: "",
                                        english: "", answer: "w1", distractors: ["x", "y"], why: "", web: nodes)
        DrillService.apply(good, to: item)
        #expect(item.drill?.style == .web && item.wordClass == "concrete noun" && item.wordWeb?.count == 5)

        let other = LearningItem(key: "hoewel", dutch: "hoewel", english: "although", kind: .word, cefr: "B1", frequencyRank: 900)
        let broken = DrillService.Written(key: "hoewel", wordClass: "connector", style: .gap, prompt: "?", text: "no gap",
                                          english: "", answer: "hoewel", distractors: ["omdat", "want"], why: "", web: [])
        DrillService.apply(broken, to: other)
        #expect(other.drill == nil && other.wordClass == "connector")
    }

    @MainActor
    @Test func sharedInputSendsFamiliarWordsAndTheLearnersConfusions() {
        let known = LearningItem(key: "huis", dutch: "het huis", english: "house", kind: .word, cefr: "A1", frequencyRank: 100)
        known.applyCheck(.known)
        let tricky = LearningItem(key: "bereiken", dutch: "bereiken", english: "to reach", kind: .word, cefr: "B1", frequencyRank: 3000)
        tricky.applyCheck(.unknown)
        tricky.applyReview(.no)
        tricky.applyReview(.no)
        let unseen = LearningItem(key: "raam", dutch: "het raam", english: "window", kind: .word, cefr: "A1", frequencyRank: 900)
        let input = DrillService.sharedInput([known, tricky, unseen], aboutMe: "  Dutch partner  ")
        #expect(input.known == ["het huis"])
        #expect(input.pool == ["bereiken"])
        #expect(input.aboutMe == "Dutch partner")
    }
}

struct DrillPromptTests {
    @Test func promptsThatGiveTheAnswerAwayAreReplaced() {
        let gap = Drill(style: .gap, prompt: "Fill in **nakijken**.", text: "Kun je het ___?", english: "",
                        answer: "nakijken", distractors: ["snappen", "uitproberen"], why: "", web: [])
        #expect(gap.withSafePrompt(item: "nakijken").prompt == "Which word fits?")
        let order = Drill(style: .order, prompt: "Build er genoeg van hebben.", text: "Fed up", english: "",
                          answer: "er genoeg van hebben", distractors: [], why: "", web: [])
        #expect(order.withSafePrompt(item: "er genoeg van hebben").prompt == "Build the Dutch expression")
        // A noun's article alone doesn't count; a neutral prompt stays.
        var ok = gap
        ok.prompt = "Pick the verb that fits"
        #expect(ok.withSafePrompt(item: "nakijken").prompt == "Pick the verb that fits")
        // Meaning and web prompts may name the item.
        let meaning = Drill(style: .meaning, prompt: "What does **toch** add?", text: "Kom **toch**!", english: "",
                            answer: "a push", distractors: ["a", "b"], why: "", web: [])
        #expect(meaning.withSafePrompt(item: "toch").prompt == "What does **toch** add?")
    }
}

@MainActor
struct PracticeLessonTests {
    private func item(_ key: String) -> LearningItem {
        let item = LearningItem(key: key, dutch: key, english: key, kind: .word, cefr: "A2", frequencyRank: 1000)
        item.applyCheck(.unknown)
        return item
    }

    @Test func practiceTakesSeenLearningWordsTrickiestFirst() {
        let unseen = item("nieuw")                         // never reviewed: not in practice
        let fine = item("goed"); fine.applyReview(.yes)
        let slip = item("bijna"); slip.applyReview(.almost)
        let tricky = item("lastig"); tricky.applyReview(.no); tricky.applyReview(.no)
        let picked = LessonPlanner.practice([unseen, fine, slip, tricky], size: 10)
        #expect(picked.map(\.key) == ["lastig", "bijna", "goed"])
        #expect(LessonPlanner.practice([unseen, fine, slip, tricky], size: 2).map(\.key) == ["lastig", "bijna"])
    }

    @Test func gotItInPracticeLeavesTheScheduleAlone() {
        let a = item("even")
        a.applyReview(.yes)
        let due = a.dueDate, interval = a.intervalDays, reps = a.repetitions
        a.applyPractice(.yes)
        #expect(a.dueDate == due && a.intervalDays == interval && a.repetitions == reps)
        a.applyPractice(.no)                               // a miss still counts
        #expect(a.lapses == 1 && a.intervalDays == 0)
    }
}
