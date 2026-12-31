import Foundation
import Testing
@testable import DutchVocab

struct NetworkTests {
    private let sample = """
    {"version":1,
     "nodes":[["het huis",0,0,0],["de tuin",1,0,0],["de sleutel",0,1,0],["de maan",0,0,1]],
     "links":[["het huis","de tuin","scene","a house has a garden"],
              ["het huis","de sleutel","together","the key to the house"],
              ["het huis","onbekend","close","dropped: not a node"]]}
    """

    @Test func decodesNodesAndDropsUnknownLinks() throws {
        let network = try WordNetwork.decode(Data(sample.utf8))
        #expect(network.keys.count == 4)
        #expect(network.links.count == 2)
        #expect(network.links[0].kind == .scene)
        #expect(network.linksOf[0].count == 2)
        #expect(network.positions[3] == SIMD3(0, 0, 1))
    }

    @Test func linksAreGroupedByWhatTheWordDoes() {
        #expect(LinkGroup(kind: .close, mine: false) == .describe)
        #expect(LinkGroup(kind: .opposite, mine: false) == .describe)
        #expect(LinkGroup(kind: .family, mine: false) == .phrases)
        #expect(LinkGroup(kind: .together, mine: false) == .phrases)
        #expect(LinkGroup(kind: .scene, mine: false) == .actions)
        #expect(LinkGroup(kind: .scene, mine: true) == .mine)
        #expect(LinkGroup(kind: .moment, mine: false) == .mine)
    }

    @Test func aFocusWordTakesTheGroupOfItsLink() {
        // huis — tuin (scene), huis — sleutel (together, and my own close link), sleutel — maan.
        let network = WordNetwork(
            keys: ["het huis", "de tuin", "de sleutel", "de maan"],
            positions: Array(repeating: .zero, count: 4),
            links: [.init(a: 0, b: 1, kind: .scene, reason: ""),
                    .init(a: 0, b: 2, kind: .together, reason: ""),
                    .init(a: 2, b: 0, kind: .close, reason: "", mine: true),
                    .init(a: 2, b: 3, kind: .opposite, reason: "")])
        let focus = WordNetwork.Focus(node: 0, members: [0, 1, 2, 3], pathLinks: [], paths: [],
                                      hops: [0: 0, 1: 1, 2: 1, 3: 2], via: [3: 2])
        #expect(network.group(of: 0, in: focus) == nil)
        #expect(network.group(of: 1, in: focus) == .actions)
        #expect(network.group(of: 2, in: focus) == .mine)      // my link wins over "together"
        #expect(network.group(of: 3, in: focus) == .mine)      // reached through sleutel
    }

    @Test func linkTakesTheWeakerWord() {
        #expect(LinkState(.solid, .known) == .solid)
        #expect(LinkState(.known, .likely) == .growing)
        #expect(LinkState(.solid, .fading) == .fading)
        #expect(LinkState(.likely, .notKnown) == .new)
        #expect(LinkState(.solid, .unseen) == .unseen)
    }

    @Test func frontierShowsGreyWordsNextToMine() throws {
        let network = try WordNetwork.decode(Data(sample.utf8))
        // Only "de tuin" is seen: the house (linked) shows, the key and the moon don't.
        let states: [MapState] = [.unseen, .known, .unseen, .unseen]
        #expect(network.visible(states: states, all: false) == [true, true, false, false])
        #expect(network.visible(states: states, all: true) == [true, true, true, true])
    }

    /// huis — tuin — sleutel — maan in a line, plus huis — maan.
    private let chain = """
    {"version":1,
     "nodes":[["het huis",0,0,0],["de tuin",1,0,0],["de sleutel",2,0,0],["de maan",3,0,0]],
     "links":[["het huis","de tuin","scene","a"],["de tuin","de sleutel","scene","b"],
              ["de sleutel","de maan","scene","c"],["het huis","de maan","scene","d"]]}
    """

    @Test func pathsRunFromKnownWordsThroughSeenOnes() throws {
        let network = try WordNetwork.decode(Data(chain.utf8))
        // Known: huis. Learning: tuin, sleutel. Focus: sleutel (red).
        let states: [MapState] = [.known, .notKnown, .notKnown, .unseen]
        let focus = network.focus(on: 2, states: states)
        #expect(focus.paths == [[0, 1, 2]])                 // huis → tuin → sleutel, not through the unseen maan
        #expect(focus.members == [0, 1, 2, 3])               // maan is linked, so it shows
        #expect(focus.pathLinks.count == 2)
        #expect(focus.hops[0] == 2 && focus.via[0] == 1)
        // A known word needs no path.
        #expect(network.focus(on: 0, states: states).paths.isEmpty)
    }

    @Test func searchFindsDutchBeforeEnglish() throws {
        let network = try WordNetwork.decode(Data(chain.utf8))
        let labels = ["het huis", "de tuin", "de sleutel", "de maan"]
        let glosses = ["house", "garden", "key", "moon"]
        #expect(network.search("tu", labels: labels, glosses: glosses) == [1])
        #expect(network.search("moon", labels: labels, glosses: glosses) == [3])
        #expect(network.search("  ", labels: labels, glosses: glosses).isEmpty)
    }

    @Test func addedWordsJoinNearTheirLinksOrFloatLoose() throws {
        let network = try WordNetwork.decode(Data(chain.utf8))
        let merged = network.merged(
            extras: [.init(key: "de kassa"), .init(key: "het nachtje"), .init(key: "het huis")],
            links: [.init(a: "de kassa", b: "het huis", kind: .scene, reason: "x"),
                    .init(a: "de kassa", b: "de tuin", kind: .scene, reason: "y"),
                    .init(a: "de kassa", b: "het huis", kind: .close, reason: "duplicate")])
        #expect(merged.keys.count == 6)                     // het huis was already there
        let kassa = try #require(merged.index["de kassa"])
        let nachtje = try #require(merged.index["het nachtje"])
        #expect(merged.linksOf[kassa].count == 2)
        #expect(!merged.isLoose(kassa))
        #expect(merged.isLoose(nachtje))
        // Between huis (0,0,0) and tuin (1,0,0), give or take the small offset.
        #expect(abs(merged.positions[kassa].x - 0.5) < 0.15)
        // Loose words sit on the outside.
        let p = merged.positions[nachtje]
        #expect(abs((p * p).sum().squareRoot() - 1.3) < 0.01)
    }

    @Test func linkerCandidatesAddSpellingMatches() {
        let picked = NetworkLinker.candidates(
            for: (key: "de kassabon", dutch: "de kassabon"),
            nearest: ["betalen", "de kassabon"], others: ["de kassa", "de bon", "het huis"])
        #expect(picked == ["betalen", "de kassa"])            // itself left out; "bon" is too short to match
    }

    @Test func bundledNetworkMatchesTheSeed() throws {
        let network = WordNetwork.shared
        #expect(network.keys.count > 1500)
        #expect(network.links.count > 3000)
        let url = try #require(Bundle.main.url(forResource: "seed", withExtension: "json"))
        let seed = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let cards = try #require(seed?["items"] as? [[String: Any]])
        var keys = Set<String>()
        for card in cards {
            if let lemma = card["lemma"] as? String { keys.insert(lemma.lowercased()) }
            for expr in (card["expressions"] as? [[String: Any]] ?? []).prefix(9) {
                if let dutch = expr["dutch"] as? String { keys.insert(dutch.lowercased()) }
            }
        }
        #expect(network.keys.allSatisfy(keys.contains))
        // Every word has at least one link.
        #expect(network.linksOf.allSatisfy { !$0.isEmpty })
    }
}
