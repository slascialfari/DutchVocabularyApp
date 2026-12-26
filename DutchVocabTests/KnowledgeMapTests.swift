import Foundation
import Testing
@testable import DutchVocab

struct KnowledgeMapTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let day: TimeInterval = 86_400

    private func item(_ key: String, cefr: String = "A1", kind: ItemKind = .word, rank: Int = 1, order: Int = 0) -> LearningItem {
        LearningItem(key: key, dutch: key, english: "x", kind: kind, cefr: cefr, frequencyRank: rank, checkOrder: order)
    }

    @Test func coloursFollowTheSchedule() {
        let unseen = item("a")
        #expect(unseen.mapState(now: now) == .unseen)

        let notPractised = item("b")
        notPractised.applyCheck(.unknown, now: now)
        #expect(notPractised.mapState(now: now) == .notKnown)

        let missed = item("c")
        missed.applyCheck(.unknown, now: now - 2 * day)
        missed.applyReview(.no, now: now - day)
        #expect(missed.mapState(now: now) == .notKnown)

        let claimed = item("d")
        claimed.applyCheck(.known, now: now)
        #expect(claimed.mapState(now: now) == .likely)                 // said known, never tested
        #expect(claimed.mapState(now: now + 40 * day) == .fading)      // past its first spot check

        let confirmed = item("e")
        confirmed.applyCheck(.known, now: now - 60 * day)
        confirmed.applyReview(.yes, now: now - day)
        #expect([.known, .solid].contains(confirmed.mapState(now: now)))

        let kinda = item("f")
        kinda.applyCheck(.unknown, now: now - 3 * day)
        kinda.applyReview(.almost, now: now - 3 * day)                 // due 2 days ago
        #expect(kinda.mapState(now: now) == .fading)
        kinda.applyReview(.almost, now: now)
        #expect(kinda.mapState(now: now) == .likely)
    }

    @Test func regionsFollowTheLensAndListBestFirst() {
        let a = item("a", cefr: "A1", order: 1)
        let b = item("b", cefr: "A1", order: 2)
        b.applyCheck(.known, now: now)
        let c = item("c", cefr: "B2", kind: .expression, rank: 400, order: 3)
        let regions = KnowledgeMap.regions([a, b, c], lens: .level, now: now)
        #expect(regions.map(\.title) == ["A1 · Beginner", "B2+ · Upper intermediate"])
        #expect(regions[0].dots.map(\.key) == ["b", "a"])              // known first, then unseen
        #expect(regions[0].greenShare == 0.5)

        #expect(KnowledgeMap.regions([a, b, c], lens: .type, now: now).map(\.title) == ["Words", "Expressions"])
        #expect(KnowledgeMap.regions([a, c], lens: .frequency, now: now).count == 2)
    }

    @Test func layoutPlacesEveryDotInsideItsRegion() {
        let items = (0..<120).map { item("w\($0)", cefr: $0 < 70 ? "A1" : "A2", order: $0) }
        let regions = KnowledgeMap.regions(items, lens: .level, now: now)
        let layout = MapLayout(regions: regions, width: 350)
        #expect(layout.positions.count == 120)
        #expect(layout.order.count == 120)
        let a2Top = layout.positions["w70"]!.y
        #expect(layout.positions["w0"]!.y < a2Top)
        #expect(layout.region(at: CGPoint(x: 10, y: a2Top)) == regions[1].id)
        #expect(layout.positions.values.allSatisfy { $0.x <= 350 })
    }
}

struct LessonTagTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let day: TimeInterval = 86_400

    private func item() -> LearningItem {
        LearningItem(key: "zin", dutch: "de zin", english: "sentence", kind: .word, cefr: "A2", frequencyRank: 1)
    }

    @Test func tagsSayWhatIsBeingTested() {
        let new = item(); new.applyCheck(.unknown, now: now)
        #expect(new.lessonTag(now: now).text == "New word")
        #expect(new.lessonTag(now: now).state == .notKnown)

        let missed = item(); missed.applyCheck(.unknown, now: now - 2 * day); missed.applyReview(.no, now: now - day)
        #expect(missed.lessonTag(now: now).text == "Missed last time")

        let learning = item(); learning.applyCheck(.unknown, now: now - 4 * day); learning.applyReview(.yes, now: now - 3 * day)
        #expect(learning.lessonTag(now: now).text == "Learning")          // due today, not overdue

        let fading = item(); fading.applyCheck(.unknown, now: now - 10 * day); fading.applyReview(.almost, now: now - 9 * day)
        #expect(fading.lessonTag(now: now).state == .fading)

        let claimed = item(); claimed.applyCheck(.known, now: now)
        #expect(claimed.lessonTag(now: now).text == "Spot check · not proven yet")
        #expect(claimed.lessonTag(now: now + 40 * day).text == "Spot check · fading")
    }
}
