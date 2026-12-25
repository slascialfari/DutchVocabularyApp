import Foundation
import Testing
@testable import DutchVocab

struct PlacementTestTests {
    private func deck(_ n: Int) -> [LearningItem] {
        (0..<n).map { LearningItem(key: "w\($0)", dutch: "w\($0)", english: "x", kind: .word, cefr: "A1",
                                   frequencyRank: $0, checkOrder: $0) }
    }

    /// Answers like someone who knows the first `known` bands (4 of 5) and little after (1 of 5).
    private func answers(_ bands: [PlacementTest.Band], knownBands: Int) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for (b, band) in bands.enumerated() {
            for (j, item) in band.sample.enumerated() { result[item.key] = b < knownBands ? j != 2 : j == 0 }
        }
        return result
    }

    @Test func splitsUncheckedCardsIntoEightBandsOfFive() {
        let items = deck(800)
        items[0].applyCheck(.known)                         // already checked: not tested again
        let bands = PlacementTest.bands(from: items)
        #expect(bands.count == 8)
        #expect(bands.allSatisfy { $0.sample.count == 5 })
        #expect(bands.reduce(0) { $0 + $1.items.count } == 799)
        #expect(bands[0].items.first?.key == "w1")
        #expect(bands[0].sample.allSatisfy { bands[0].items.contains($0) })
    }

    @Test func stopsAtTheFirstWeakBand() {
        let bands = PlacementTest.bands(from: deck(800))
        let result = PlacementTest.outcome(bands, answers: answers(bands, knownBands: 3))
        #expect(result.passedBands == 3)
        #expect(result.cardsCovered == 300)
        #expect(result.toLearn == 3 + 5 * 4)                // 1 miss per known band, 4 per weak band
        #expect(result.toMarkKnown == 300 - 3 + 5)          // passed bands minus misses, plus lucky knowns later
    }

    @Test func applyMarksPassedBandsKnownAndAnswersTheRest() {
        let items = deck(800)
        let bands = PlacementTest.bands(from: items)
        let given = answers(bands, knownBands: 2)
        PlacementTest.apply(bands, answers: given)
        let missed = bands[0].sample[2]
        #expect(missed.status == .learning)                  // answered Don't know
        #expect(bands[0].items.filter { $0.key != missed.key }.allSatisfy { $0.status == .known })
        #expect(bands[0].items.first { $0.status == .known }?.mapState() == .likely)   // to be spot-checked
        #expect(bands[5].items.filter { given[$0.key] == nil }.allSatisfy { $0.status == .unseen })
    }

    @Test func nothingPassesForABeginner() {
        let bands = PlacementTest.bands(from: deck(400))
        let all = Dictionary(uniqueKeysWithValues: bands.flatMap(\.sample).map { ($0.key, false) })
        #expect(PlacementTest.outcome(bands, answers: all).passedBands == 0)
    }
}
