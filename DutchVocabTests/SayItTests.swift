import Foundation
import Testing
@testable import DutchVocab

struct SayItTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return c
    }()
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))! }

    private func verb(_ n: Int, known: Bool = true) -> LearningItem {
        let it = LearningItem(key: "zz-verb\(n)", dutch: "zzverb\(n)", english: "to x", kind: .separableVerb,
                              cefr: "A2", frequencyRank: n, checkOrder: n)
        it.applyCheck(known ? .known : .unknown, now: now.addingTimeInterval(-86_400))
        return it
    }

    @Test func plannerTakesThreeKnownVerbs() {
        let known = (1...6).map { verb($0) }
        let unseen = (7...9).map { verb($0, known: false) }
        let plan = LessonPlanner.plan(known + unseen, now: now,
                                      mix: DailyMix(cards: 30, newPercent: 20, spotPercent: 0, sayIt: 3), calendar: cal)
        #expect(plan.sayIt.count == 3)
        #expect(plan.sayIt.allSatisfy { known.contains($0) })
    }

    @Test func plannerSkipsVerbsDoneToday() {
        let items = (1...4).map { verb($0) }
        items[0].applySayIt(.passed, now: now, calendar: cal)
        items[1].applySayIt(.missed, now: now, calendar: cal)
        let plan = LessonPlanner.plan(items, now: now,
                                      mix: DailyMix(cards: 30, newPercent: 20, spotPercent: 0, sayIt: 3), calendar: cal)
        #expect(plan.doneSayIt == 2)
        #expect(plan.sayIt.count == 1)
        #expect(!plan.sayIt.contains(items[0]) && !plan.sayIt.contains(items[1]))
    }

    @Test func passesSpaceOutAndMissesComeBackTomorrow() {
        let it = verb(1)
        it.sayItPrompt = SayItPrompt(title: "To keep track", question: "Wat moet je doen?", questionEnglish: "", model: "")
        it.applySayIt(.passed, now: now, calendar: cal)
        #expect(it.sayItInterval == 3)
        #expect(it.sayItPrompt == nil)
        #expect(it.pastSentences.last == "Wat moet je doen?")
        it.applySayIt(.passed, now: now, calendar: cal)
        #expect(it.sayItInterval == 8)
        it.applySayIt(.missed, now: now, calendar: cal)
        #expect(it.sayItInterval == 1)
        #expect(it.sayItDue == cal.startOfDay(for: now).addingTimeInterval(86_400))
    }

    @Test func matcherAcceptsTyposAndSplitVerbs() {
        #expect(SayItMatcher.uses("bijhouden", in: "ik moet het weer bijhoden voor de voetbal"))
        #expect(SayItMatcher.uses("bijhouden", in: "Ik houd het bij."))
        #expect(SayItMatcher.uses("nemen", in: "ik neem de trein"))
        #expect(SayItMatcher.uses("in de gaten houden", in: "ik hou de baby in de gate"))
        #expect(!SayItMatcher.uses("bijhouden", in: "ik ga naar de voetbal"))
        #expect(!SayItMatcher.uses("vergeten", in: "ik weet het niet"))
    }
}
