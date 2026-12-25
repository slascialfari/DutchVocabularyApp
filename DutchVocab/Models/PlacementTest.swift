import Foundation

/// S8: a 5-minute placement test instead of checking every card by hand.
/// Unchecked cards (in Check order, so most common first) are split into frequency bands;
/// a few cards per band are asked. The bands where most answers were "Know it" are
/// marked known as a claim; spot checks then test those words over the coming weeks.
enum PlacementTest {
    static let bandCount = 8
    static let perBand = 5
    /// A band counts as known when at least this share of its sample was known (3 of 5).
    static let passShare = 0.6

    struct Band {
        /// Every unchecked card in the band.
        let items: [LearningItem]
        /// The cards asked in the test.
        let sample: [LearningItem]
    }

    struct Outcome: Equatable {
        /// Leading bands that passed.
        let passedBands: Int
        /// Cards up to the end of the last passed band (for "you know most of the first N").
        let cardsCovered: Int
        /// Cards that will be marked known (passed bands, minus answered "Don't know").
        let toMarkKnown: Int
        /// Answered "Don't know": they go into lessons as new cards.
        let toLearn: Int
    }

    /// Splits unchecked cards into equal bands, most common first, with evenly spaced samples.
    static func bands(from items: [LearningItem]) -> [Band] {
        let unseen = items.filter { $0.status == .unseen }.sorted { $0.checkOrder < $1.checkOrder }
        guard !unseen.isEmpty else { return [] }
        let count = min(bandCount, max(1, unseen.count / perBand))
        var result: [Band] = []
        for b in 0..<count {
            let lower: Int = unseen.count * b / count
            let upper: Int = unseen.count * (b + 1) / count
            let band: [LearningItem] = Array(unseen[lower..<upper])
            let n: Int = min(perBand, band.count)
            var sample: [LearningItem] = []
            for i in 0..<n {
                sample.append(band[(band.count * (2 * i + 1)) / (2 * n)])
            }
            result.append(Band(items: band, sample: sample))
        }
        return result
    }

    /// Number of leading bands that passed: scanning from the most common band,
    /// stop at the first band with too few known answers.
    static func passedBands(_ bands: [Band], answers: [String: Bool]) -> Int {
        var passed = 0
        for band in bands {
            let asked = band.sample.filter { answers[$0.key] != nil }
            guard !asked.isEmpty else { break }
            let known = asked.filter { answers[$0.key] == true }.count
            guard Double(known) / Double(asked.count) >= passShare else { break }
            passed += 1
        }
        return passed
    }

    static func outcome(_ bands: [Band], answers: [String: Bool]) -> Outcome {
        let passed = passedBands(bands, answers: answers)
        let covered = bands.prefix(passed).reduce(0) { $0 + $1.items.count }
        let markKnown = bands.prefix(passed).flatMap(\.items).filter { answers[$0.key] != false }.count
        // Known answers outside the passed bands are also marked known (they're single cards).
        let extraKnown = bands.dropFirst(passed).flatMap(\.sample).filter { answers[$0.key] == true }.count
        let learn = answers.values.filter { !$0 }.count
        return Outcome(passedBands: passed, cardsCovered: covered, toMarkKnown: markKnown + extraKnown, toLearn: learn)
    }

    /// Applies the result: passed bands → known (to be spot-checked); every answered card gets its answer.
    static func apply(_ bands: [Band], answers: [String: Bool], now: Date = .now) {
        let passed = passedBands(bands, answers: answers)
        for item in bands.prefix(passed).flatMap(\.items) where answers[item.key] == nil {
            item.applyCheck(.known, now: now)
        }
        for item in bands.flatMap(\.sample) {
            guard let knew = answers[item.key] else { continue }
            item.applyCheck(knew ? .known : .unknown, now: now)
        }
    }
}
