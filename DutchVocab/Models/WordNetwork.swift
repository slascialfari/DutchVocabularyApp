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

    /// What stays sharp when I focus on a word: the word, every word linked to it, and the shortest
    /// paths to it from words I know (as memory recalls it: from the familiar towards the new).
    struct Focus: Sendable, Equatable {
        let node: Int
        let members: Set<Int>
        /// Links on a path from a familiar word.
        let pathLinks: Set<Int>
        /// Each path runs from a familiar word to `node`.
        let paths: [[Int]]
        /// Links away from `node`: 1 for its own links, more for words further along a path.
        let hops: [Int: Int]
        /// For a word further along a path: the word linked to `node` that the path goes through.
        let via: [Int: Int]
    }

    func focus(on node: Int, states: [MapState], maxPaths: Int = 3, maxDepth: Int = 4) -> Focus {
        var members: Set<Int> = [node]
        for l in linksOf[node] { members.insert(links[l].other(node)) }
        let paths = pathsToFamiliar(from: node, states: states, limit: maxPaths, maxDepth: maxDepth)
        var pathLinks = Set<Int>()
        var hops: [Int: Int] = [node: 0]
        var via: [Int: Int] = [:]
        for l in linksOf[node] { hops[links[l].other(node)] = 1 }
        for path in paths {
            let back = Array(path.reversed())          // node, its neighbour, …, the familiar word
            for (k, n) in back.enumerated() where k >= 2 && hops[n] == nil {
                hops[n] = k
                via[n] = back[1]
            }
            members.formUnion(path)
            for (a, b) in zip(path, path.dropFirst()) {
                if let l = linksOf[a].first(where: { links[$0].other(a) == b }) { pathLinks.insert(l) }
            }
        }
        return Focus(node: node, members: members, pathLinks: pathLinks, paths: paths, hops: hops, via: via)
    }

    /// Shortest paths (fewest links) from known words to `node`, passing only through words I've seen.
    /// Empty when the word itself is known. Each path starts at the familiar word and ends at `node`.
    func pathsToFamiliar(from node: Int, states: [MapState], limit: Int, maxDepth: Int) -> [[Int]] {
        guard !states[node].isGreen else { return [] }
        var parent: [Int: Int] = [node: node]
        var frontier = [node]
        var found: [Int] = []
        for _ in 0..<maxDepth where found.count < limit && !frontier.isEmpty {
            var next: [Int] = []
            for current in frontier {
                // Stronger links first, so ties prefer the solid route.
                let ordered = linksOf[current].sorted {
                    LinkState(states[links[$0].a], states[links[$0].b]) < LinkState(states[links[$1].a], states[links[$1].b])
                }
                for l in ordered {
                    let other = links[l].other(current)
                    guard parent[other] == nil, states[other] != .unseen else { continue }
                    parent[other] = current
                    if states[other].isGreen {
                        if found.count < limit { found.append(other) }
                    } else {
                        next.append(other)
                    }
                }
            }
            frontier = next
        }
        return found.map { start in
            var path = [start]
            while let p = parent[path.last!], p != path.last! { path.append(p) }
            return path
        }
    }

    /// Words whose Dutch or English starts with (then contains) the query, for search.
    func search(_ query: String, labels: [String], glosses: [String], limit: Int = 8) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        func bare(_ s: String) -> String {
            let lower = s.lowercased()
            for article in ["de ", "het ", "een "] where lower.hasPrefix(article) { return String(lower.dropFirst(article.count)) }
            return lower
        }
        var scored: [(Int, Int)] = []
        for i in keys.indices {
            let dutch = labels[i].lowercased(), word = bare(labels[i]), english = glosses[i].lowercased()
            let score = if word.hasPrefix(q) || dutch.hasPrefix(q) { 0 }
                else if dutch.contains(q) { 1 }
                else if english.hasPrefix(q) { 2 }
                else if english.contains(q) { 3 }
                else { -1 }
            if score >= 0 { scored.append((score * 1000 + min(labels[i].count, 999), i)) }
        }
        return scored.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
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
