import simd
import Testing
@testable import DutchVocab

struct ArrangementTests {
    /// hoog and laag on the height scale, blij positive, ziek negative, de fiets a neutral noun.
    private func sample() -> WordNetwork {
        let keys = ["hoog", "laag", "blij", "ziek", "de fiets"]
        let labels = [
            WordLabels(type: "adjective", polarity: 0, scale: "height", pole: 1, theme: ""),
            WordLabels(type: "adjective", polarity: 0, scale: "height", pole: -1, theme: ""),
            WordLabels(type: "adjective", polarity: 1, scale: "mood", pole: 1, theme: ""),
            WordLabels(type: "adjective", polarity: -1, scale: "health", pole: -1, theme: ""),
            WordLabels(type: "noun", polarity: 0, scale: "", pole: 0, theme: ""),
        ]
        let positions = keys.indices.map { SIMD3<Float>(Float($0) * 0.1, 0.2, 0) }
        let links = [WordNetwork.Link(a: 0, b: 1, kind: .opposite, reason: ""),
                     WordNetwork.Link(a: 0, b: 4, kind: .similar, reason: ""),
                     WordNetwork.Link(a: 0, b: 2, kind: .similar, reason: "")]
        return WordNetwork(keys: keys, positions: positions, links: links, labels: labels)
    }

    @Test func meaningKeepsTheBuiltLayout() {
        let network = sample()
        let layout = ArrangedLayout.make(network, .meaning)
        #expect(layout.positions == network.positions)
        #expect(layout.covered.allSatisfy { $0 })
        #expect(layout.showLinks.allSatisfy { $0 })
    }

    @Test func oppositesPutTheEndsOfAScaleApartOnOneLine() {
        let layout = ArrangedLayout.make(sample(), .opposites)
        let hoog = layout.positions[0], laag = layout.positions[1]
        #expect(abs(hoog.y - laag.y) < 0.05)
        #expect(hoog.x - laag.x > 0.7)
        #expect(layout.covered == [true, true, true, true, false])
        // Only the link along the height scale is drawn.
        #expect(layout.showLinks == [true, false, false])
        #expect(layout.guides.contains { $0.text == "height" })
        #expect(layout.guides.contains { $0.text == "hoog" && $0.word })
    }

    @Test func feelingSplitsNegativeFromPositive() {
        let layout = ArrangedLayout.make(sample(), .feeling)
        #expect(layout.positions[2].x > 0.4)       // blij
        #expect(layout.positions[3].x < -0.4)      // ziek
        #expect(layout.covered == [false, false, true, true, false])
        #expect(layout.showLinks.allSatisfy { !$0 })
    }

    @Test func wordTypeGroupsNounsApartFromDescribingWords() {
        let layout = ArrangedLayout.make(sample(), .type)
        let adjective = layout.positions[0], noun = layout.positions[4]
        #expect(simd_distance(adjective, noun) > 0.5)
        #expect(simd_distance(layout.positions[0], layout.positions[1]) < 0.3)
        #expect(layout.guides.contains { $0.text.hasPrefix("Nouns") })
    }
}

struct WordFieldTests {
    @Test func cleanedDropsTheWordItselfRepeatsAndEmptyContexts() {
        let e = { (d: String) in WordField.Entry(dutch: d, english: "") }
        let raw = WordField(contexts: [
            .init(name: "Size", describe: [e("kort"), e("Lang"), e("kort"), e("groot")], phrases: [e("lang haar")],
                  actions: (1...7).map { e("doe \($0)") }),
            .init(name: "Empty", describe: [e("lang")], phrases: [], actions: []),
            .init(name: "Time", describe: [], phrases: [e("lang geleden")], actions: []),
            .init(name: "Fourth", describe: [e("x")], phrases: [], actions: []),
        ])
        let field = WordFieldService.cleaned(raw, word: "lang")
        #expect(field.contexts.map(\.name) == ["Size", "Time"])
        #expect(field.contexts[0].describe.map(\.dutch) == ["kort", "groot"])
        #expect(field.contexts[0].actions.count == 5)
    }
}

struct GroupGlowTests {
    @Test func aGroupGlowsWhereMostOfItsWordsSit() {
        // Eight words of one group close together at x = 0.5, and one stray far away.
        var keys: [String] = [], positions: [SIMD3<Float>] = [], labels: [WordLabels] = []
        for i in 0..<8 {
            keys.append("w\(i)"); positions.append(SIMD3(0.5 + Float(i) * 0.01, 0, 0))
            labels.append(WordLabels(type: "noun", polarity: 0, scale: "", pole: 0, theme: "food & drink"))
        }
        keys.append("far"); positions.append(SIMD3(-1, 0, 0))
        labels.append(WordLabels(type: "noun", polarity: 0, scale: "", pole: 0, theme: "food & drink"))
        keys.append("alone"); positions.append(.zero)
        labels.append(WordLabels(type: "noun", polarity: 0, scale: "", pole: 0, theme: "time & dates"))
        let network = WordNetwork(keys: keys, positions: positions, links: [], labels: labels)
        let glows = GroupGlow.make(network, positions: positions, visible: keys.map { _ in true })
        #expect(glows.count == 1)                    // "time & dates" has too few words
        #expect(glows[0].name == "food & drink" && glows[0].count == 9)
        #expect(abs(glows[0].centre.x - 0.535) < 0.05)
    }
}
