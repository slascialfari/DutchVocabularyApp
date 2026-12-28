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
