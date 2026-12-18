import Foundation
import Testing
@testable import DutchVocab

@MainActor
struct StoryTests {
    private let content = StoryContent(
        title: "Op bezoek", titleEnglish: "Visiting",
        lines: [.init(speaker: "Anna", text: "Hoi! Kom je ’s avonds even langs?")],
        glossary: [
            .init(form: "hoi", lemma: "hoi", english: "hi"),
            .init(form: "’s", lemma: "'s avonds", english: "in the"),
            .init(form: "langs", lemma: "langskomen", english: "drop by"),
        ],
        targetsUsed: ["langskomen"],
        questions: [.init(question: "Who speaks?", options: ["Anna", "Piet", "Oma"], answerIndex: 0)])

    @Test func normalisesTokens() {
        #expect(StoryContent.normalise("Hoi!") == "hoi")
        #expect(StoryContent.normalise("“langs?”") == "langs")
        #expect(StoryContent.normalise("’s") == "'s")
        #expect(StoryContent.normalise("—").isEmpty)
    }

    @Test func findsGlossForPunctuatedWord() {
        #expect(content.gloss(for: "Hoi!")?.english == "hi")
        #expect(content.gloss(for: "langs?")?.lemma == "langskomen")
        #expect(content.gloss(for: "’s")?.lemma == "'s avonds")
    }

    @Test func storyRoundTripsThroughStorage() {
        let story = Story(setting: .inLaws, format: .dialogue, content: content)
        #expect(story.content == content)
        #expect(story.setting == .inLaws)
        #expect(story.isRead == false)
    }

    @Test func matchesLemmaToDeckItemWithOrWithoutArticle() {
        let items = [
            LearningItem(key: "de afspraak", dutch: "de afspraak", english: "appointment", kind: .word, cefr: "A2", frequencyRank: 1),
            LearningItem(key: "langskomen", dutch: "langskomen", english: "drop by", kind: .separableVerb, cefr: "A2", frequencyRank: 2),
        ]
        #expect(LearningItem.match(lemma: "afspraak", in: items)?.key == "de afspraak")
        #expect(LearningItem.match(lemma: "De afspraak", in: items)?.key == "de afspraak")
        #expect(LearningItem.match(lemma: "langskomen", in: items)?.key == "langskomen")
        #expect(LearningItem.match(lemma: "fiets", in: items) == nil)
    }

    @Test func didntKnowPutsWordBackIntoTodaysLessons() {
        let item = LearningItem(key: "zin", dutch: "de zin", english: "x", kind: .word, cefr: "A2", frequencyRank: 1)
        item.applyCheck(.known)
        item.markNotKnown()
        let plan = LessonPlanner.plan([item], newPerDay: 20)
        #expect(item.status == .learning)
        #expect(plan.new.map(\.key) == ["zin"])
    }

    @Test func picksKnownWordsAndPractisedTargets() {
        let known = LearningItem(key: "a", dutch: "a", english: "", kind: .word, cefr: "A1", frequencyRank: 1)
        known.applyCheck(.known)
        let practised = LearningItem(key: "b", dutch: "b", english: "", kind: .word, cefr: "A1", frequencyRank: 2)
        practised.applyCheck(.unknown)
        practised.applyReview(.almost)
        let fresh = LearningItem(key: "c", dutch: "c", english: "", kind: .word, cefr: "A1", frequencyRank: 3)
        fresh.applyCheck(.unknown)
        let words = StoryService.words(from: [known, practised, fresh])
        #expect(words.known == ["a"])
        #expect(words.targets == ["b"])
    }

    @Test func splitsPunctuationAroundWord() {
        let p = StoryView.splitPunctuation("\u{201C}Over?")
        #expect(p.lead == "\u{201C}" && p.word == "Over" && p.trail == "?")
        let q = StoryView.splitPunctuation("dit.")
        #expect(q.lead == "" && q.word == "dit" && q.trail == ".")
    }
}
