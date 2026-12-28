import Foundation

/// Why two words are linked in the network.
enum LinkKind: String, CaseIterable, Sendable {
    case family, together, scene, close, opposite

    var label: String {
        switch self {
        case .family: "family"
        case .together: "said together"
        case .scene: "same scene"
        case .close: "close in meaning"
        case .opposite: "opposite"
        }
    }
}

/// How strong a link is right now. For now it follows the weaker of its two words
/// (links get their own schedule in N1): both known → solid, one still red → new,
/// one not seen yet → a thin grey link waiting to light up.
enum LinkState: Int, CaseIterable, Comparable, Sendable {
    case solid, growing, fading, new, unseen

    static func < (a: LinkState, b: LinkState) -> Bool { a.rawValue < b.rawValue }

    init(_ a: MapState, _ b: MapState) {
        switch max(a, b) {
        case .solid, .known: self = .solid
        case .likely: self = .growing
        case .fading: self = .fading
        case .notKnown: self = .new
        case .unseen: self = .unseen
        }
    }

    var label: String {
        switch self {
        case .solid: "Solid"
        case .growing: "Growing"
        case .fading: "Fading"
        case .new: "New"
        case .unseen: "Not lit yet"
        }
    }
}

/// N0: the network of the core cards that ships with the app (built by tools/build_network.swift):
/// a fixed place in 3D for every card and the links between them, each with a kind and a reason.
struct WordNetwork: Sendable {
    struct Link: Sendable, Hashable {
        let a: Int
        let b: Int
        let kind: LinkKind
        let reason: String

        func other(_ node: Int) -> Int { node == a ? b : a }
    }

    let keys: [String]
    /// Positions inside a unit sphere (95% of words within radius 1).
    let positions: [SIMD3<Float>]
    let links: [Link]
    let index: [String: Int]
    /// Link indices touching each node.
    let linksOf: [[Int]]

    static let shared: WordNetwork = {
        guard let url = Bundle.main.url(forResource: "network", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let network = try? decode(data) else { return WordNetwork(keys: [], positions: [], links: []) }
        return network
    }()

    init(keys: [String], positions: [SIMD3<Float>], links: [Link]) {
        self.keys = keys
        self.positions = positions
        self.links = links
        index = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var linksOf = [[Int]](repeating: [], count: keys.count)
        for (i, link) in links.enumerated() {
            linksOf[link.a].append(i)
            linksOf[link.b].append(i)
        }
        self.linksOf = linksOf
    }

    /// `{"nodes": [[key, x, y, z], …], "links": [[keyA, keyB, kind, reason], …]}`
    static func decode(_ data: Data) throws -> WordNetwork {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = json["nodes"] as? [[Any]], let rawLinks = json["links"] as? [[String]] else {
            throw CocoaError(.coderReadCorrupt)
        }
        var keys: [String] = [], positions: [SIMD3<Float>] = []
        for node in nodes {
            guard node.count == 4, let key = node[0] as? String,
                  let x = (node[1] as? NSNumber)?.floatValue, let y = (node[2] as? NSNumber)?.floatValue,
                  let z = (node[3] as? NSNumber)?.floatValue else { continue }
            keys.append(key)
            positions.append(SIMD3(x, y, z))
        }
        let index = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let links = rawLinks.compactMap { row -> Link? in
            guard row.count == 4, let a = index[row[0]], let b = index[row[1]], a != b,
                  let kind = LinkKind(rawValue: row[2]) else { return nil }
            return Link(a: a, b: b, kind: kind, reason: row[3])
        }
        return WordNetwork(keys: keys, positions: positions, links: links)
    }

    /// Which words to draw: every word I've seen, plus the grey ones linked to one of them
    /// (the frontier), or every grey word when `all` is on.
    func visible(states: [MapState], all: Bool) -> [Bool] {
        if all { return Array(repeating: true, count: keys.count) }
        var shown = states.map { $0 != .unseen }
        for link in links where states[link.a] != .unseen || states[link.b] != .unseen {
            shown[link.a] = true
            shown[link.b] = true
        }
        return shown
    }
}
