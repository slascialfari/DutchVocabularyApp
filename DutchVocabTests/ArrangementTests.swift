import simd
import Testing
@testable import DutchVocab

struct FocusLayoutTests {
    /// lang with kort (opposite, describe), groot (similar, describe, positive), hoe lang (phrase)
    /// and duren (action); kort is known, duren not seen.
    private func sample() -> (WordNetwork, WordNetwork.Focus, [MapState]) {
        let keys = ["lang", "kort", "groot", "hoe lang", "duren"]
        let labels = [
            WordLabels(type: "adjective", polarity: 0, scale: "length", pole: 1, theme: ""),
            WordLabels(type: "adjective", polarity: 0, scale: "length", pole: -1, theme: ""),
            WordLabels(type: "adjective", polarity: 1, scale: "size", pole: 1, theme: ""),
            WordLabels(type: "expression", polarity: 0, scale: "", pole: 0, theme: ""),
            WordLabels(type: "verb", polarity: -1, scale: "", pole: 0, theme: ""),
        ]
        let positions = keys.indices.map { SIMD3<Float>(Float($0) * 0.1, Float($0) * 0.05, 0) }
        let links = [WordNetwork.Link(a: 0, b: 1, kind: .opposite, reason: ""),
                     WordNetwork.Link(a: 0, b: 2, kind: .similar, reason: ""),
                     WordNetwork.Link(a: 0, b: 3, kind: .phrase, reason: ""),
                     WordNetwork.Link(a: 0, b: 4, kind: .action, reason: "")]
        let network = WordNetwork(keys: keys, positions: positions, links: links, labels: labels)
        let states: [MapState] = [.notKnown, .known, .notKnown, .notKnown, .unseen]
        return (network, network.focus(on: 0, states: states), states)
    }

    private func layout(_ arrangement: Arrangement) -> FocusLayout {
        let (network, focus, states) = sample()
        return FocusLayout.make(network, focus: focus, states: states, positions: network.positions,
                                arrangement: arrangement, base: 0)
    }

    @Test func eachGroupGetsItsOwnFaceTheFirstFacingMe() {
        let l = layout(.meaning)
        #expect(l.faces.map(\.group) == [.describe, .phrases, .actions])
        #expect(l.faceOf[1] == 0 && l.faceOf[2] == 0 && l.faceOf[3] == 1 && l.faceOf[4] == 2)
        #expect(l.visibility(face: 0, yaw: 0) == 1)
        #expect(l.visibility(face: 1, yaw: 0) == 0)          // turned away
        // Turning to the phrases face shows it square on and hides describe.
        let yaw = l.yaw(showing: 1, near: 0)
        #expect(l.visibility(face: 1, yaw: yaw) == 1 && l.visibility(face: 0, yaw: yaw) == 0)
        #expect(l.front(yaw: yaw) == 1)
        #expect(l.captions.contains { $0.title && $0.text == "Describe with it" && $0.face == 0 })
    }

    @Test func knownWordsSitNearerThanNewOnes() {
        let l = layout(.meaning)
        // Describe faces +z at base 0: kort (known) is in front of groot (learning).
        #expect(l.positions[1]!.z > l.positions[2]!.z)
        #expect(l.positions[0] == .zero)
    }

    @Test func oppositesGoLeftSimilarRight() {
        let l = layout(.opposites)
        #expect(l.positions[1]!.x < -0.3)     // kort
        #expect(l.positions[2]!.x > 0.3)      // groot
        #expect(l.captions.contains { $0.text == "Opposite" })
    }

    @Test func feelingAndTypeSortTheFace() {
        let feeling = layout(.feeling)
        #expect(feeling.positions[2]!.x > 0.3)               // groot is positive
        let type = layout(.type)
        #expect(type.captions.contains { $0.text == "Describing words" })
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
