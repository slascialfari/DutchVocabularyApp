import Foundation

/// Why two words are linked in the network: what the other word does for this one.
enum LinkKind: String, CaseIterable, Sendable {
    /// Describe with it: about the same quality, or describes it (lang, hoog; het huis, groot).
    case similar
    /// Describe with it: the other end (lang, kort).
    case opposite
    /// Phrases with it: an expression or compound it is in (lang, lang geleden).
    case phrase
    /// Actions with it: a verb from the same situations (de fiets, fietsen).
    case action
    /// A memory of mine: my own link that isn't any of the above (Link it only).
    case memory

    /// The kinds the AI may pick; `memory` is only mine.
    static let aiKinds: [LinkKind] = [.similar, .opposite, .phrase, .action]

    /// Reads a stored kind, including those from before the word fields (28–31 Dec).
    init?(stored raw: String) {
        switch raw {
        case "close": self = .similar
        case "family", "together": self = .phrase
        case "scene": self = .action
        case "moment": self = .memory
        default: self.init(rawValue: raw)
        }
    }

    var group: LinkGroup {
        switch self {
        case .similar, .opposite: .describe
        case .phrase: .phrases
        case .action: .actions
        case .memory: .memory
        }
    }

    var label: String {
        switch self {
        case .similar: "similar"
        case .opposite: "opposite"
        case .phrase: "phrase"
        case .action: "action"
        case .memory: "a memory of mine"
        }
    }
}

/// The job a linked word does for the word in focus; links are coloured by it.
/// Whether I made a link is separate (a marker), not a group.
enum LinkGroup: Int, CaseIterable, Comparable, Sendable {
    case describe, phrases, actions, memory

    static func < (a: LinkGroup, b: LinkGroup) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .describe: "Describe with it"
        case .phrases: "Phrases with it"
        case .actions: "Actions with it"
        case .memory: "Memories"
        }
    }

    var shortLabel: String {
        switch self {
        case .describe: "Describe"
        case .phrases: "Phrases"
        case .actions: "Actions"
        case .memory: "Memory"
        }
    }
}

/// What the rescan says about a word, for arranging the network (N9): its type, the feeling it
/// carries, the scale an adjective sits on and its end of it, and its meaning group.
struct WordLabels: Sendable, Hashable {
    var type = "other"
    /// -1 negative, 0 neutral, 1 positive.
    var polarity = 0
    /// "height" for hoog and laag; empty when the word is on no scale.
    var scale = ""
    /// 1 the "more" end (hoog), -1 the "less" end (laag), 0 between or none.
    var pole = 0
    var theme = ""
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
        /// Made by me with Link it.
        var mine = false

        func other(_ node: Int) -> Int { node == a ? b : a }
        var group: LinkGroup { kind.group }
    }

    let keys: [String]
    /// Positions inside a unit sphere (95% of words within radius 1).
    let positions: [SIMD3<Float>]
    let links: [Link]
    /// One per key (defaults for words added after the build).
    let labels: [WordLabels]
    let index: [String: Int]
    /// Link indices touching each node.
    let linksOf: [[Int]]

    static let shared: WordNetwork = {
        guard let url = Bundle.main.url(forResource: "network", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let network = try? decode(data) else { return WordNetwork(keys: [], positions: [], links: []) }
        return network
    }()

    init(keys: [String], positions: [SIMD3<Float>], links: [Link], labels: [WordLabels] = []) {
        self.keys = keys
        self.positions = positions
        self.links = links
        self.labels = keys.indices.map { $0 < labels.count ? labels[$0] : WordLabels() }
        index = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var linksOf = [[Int]](repeating: [], count: keys.count)
        for (i, link) in links.enumerated() {
            linksOf[link.a].append(i)
            linksOf[link.b].append(i)
        }
        self.linksOf = linksOf
    }

    /// `{"nodes": [[key, x, y, z, type, polarity, scale, pole, theme], …], "links": [[keyA, keyB, kind, reason], …]}`
    /// (version 1 nodes have only key and position).
    static func decode(_ data: Data) throws -> WordNetwork {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = json["nodes"] as? [[Any]], let rawLinks = json["links"] as? [[String]] else {
            throw CocoaError(.coderReadCorrupt)
        }
        var keys: [String] = [], positions: [SIMD3<Float>] = [], labels: [WordLabels] = []
        for node in nodes {
            guard node.count >= 4, let key = node[0] as? String,
                  let x = (node[1] as? NSNumber)?.floatValue, let y = (node[2] as? NSNumber)?.floatValue,
                  let z = (node[3] as? NSNumber)?.floatValue else { continue }
            keys.append(key)
            positions.append(SIMD3(x, y, z))
            var label = WordLabels()
            if node.count >= 9 {
                label.type = node[4] as? String ?? "other"
                label.polarity = (node[5] as? NSNumber)?.intValue ?? 0
                label.scale = node[6] as? String ?? ""
                label.pole = (node[7] as? NSNumber)?.intValue ?? 0
                label.theme = node[8] as? String ?? ""
            }
            labels.append(label)
        }
        let index = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let links = rawLinks.compactMap { row -> Link? in
            guard row.count == 4, let a = index[row[0]], let b = index[row[1]], a != b,
                  let kind = LinkKind(stored: row[2]) else { return nil }
            return Link(a: a, b: b, kind: kind, reason: row[3])
        }
        return WordNetwork(keys: keys, positions: positions, links: links, labels: labels)
    }

    // MARK: Words added after the build

    /// A word I added and the links made for it since (stored in SwiftData).
    struct Extra: Sendable {
        let key: String
    }

    struct ExtraLink: Sendable {
        let a: String
        let b: String
        let kind: LinkKind
        let reason: String
        var mine = false
    }

    /// This network plus my own words: a linked word sits among the words it links to, a word
    /// with no links yet floats on the outside, waiting to be linked.
    func merged(extras: [Extra], links extraLinks: [ExtraLink]) -> WordNetwork {
        let newKeys = extras.map(\.key).filter { index[$0] == nil }
        guard !newKeys.isEmpty || !extraLinks.isEmpty else { return self }
        var keys = self.keys
        var positions = self.positions
        var allIndex = index
        for key in newKeys where allIndex[key] == nil {
            allIndex[key] = keys.count
            keys.append(key)
            positions.append(.zero)
        }
        var seen = Set(links.map { Self.pair($0.a, $0.b) })
        var links = self.links
        var neighbours: [Int: [Int]] = [:]
        for link in extraLinks {
            guard let a = allIndex[link.a], let b = allIndex[link.b], a != b, seen.insert(Self.pair(a, b)).inserted else { continue }
            links.append(Link(a: a, b: b, kind: link.kind, reason: link.reason, mine: link.mine))
            neighbours[a, default: []].append(b)
            neighbours[b, default: []].append(a)
        }
        // Place new words: twice, so a word linked only to another new word still finds its spot.
        let base = self.keys.count
        var placed = Set(0..<base)
        for _ in 0..<2 {
            for i in base..<keys.count where !placed.contains(i) {
                let anchors = (neighbours[i] ?? []).filter(placed.contains)
                guard !anchors.isEmpty else { continue }
                let mean = anchors.map { positions[$0] }.reduce(SIMD3<Float>.zero, +) / Float(anchors.count)
                positions[i] = mean + Self.direction(keys[i]) * 0.1
                placed.insert(i)
            }
        }
        for i in base..<keys.count where !placed.contains(i) {
            positions[i] = Self.direction(keys[i]) * 1.3
        }
        return WordNetwork(keys: keys, positions: positions, links: links, labels: self.labels)
    }

    /// Words added after the build with no links yet.
    func isLoose(_ node: Int) -> Bool { linksOf[node].isEmpty }

    private static func pair(_ a: Int, _ b: Int) -> Int { min(a, b) * 1_000_000 + max(a, b) }

    /// A fixed direction for a key (FNV-1a hash), so a word always lands in the same place.
    static func direction(_ key: String) -> SIMD3<Float> {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
        let u = Float(h & 0xFFFF) / 65535, v = Float((h >> 16) & 0xFFFF) / 65535
        let theta = 2 * Float.pi * u, z = 2 * v - 1, r = (1 - z * z).squareRoot()
        return SIMD3(r * cos(theta), r * sin(theta), z)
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

    func focus(on node: Int, states: [MapState], linkStates: [LinkState]? = nil, maxPaths: Int = 3, maxDepth: Int = 4) -> Focus {
        var members: Set<Int> = [node]
        for l in linksOf[node] { members.insert(links[l].other(node)) }
        let paths = pathsToFamiliar(from: node, states: states, linkStates: linkStates, limit: maxPaths, maxDepth: maxDepth)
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

    /// The group a word in a focus belongs to: that of its link to the focused word, or for a word
    /// further along a path, that of the word it is reached through. My own link wins a tie.
    func group(of member: Int, in focus: Focus) -> LinkGroup? {
        let near = focus.via[member] ?? member
        guard near != focus.node else { return nil }
        let between = linksOf[focus.node].map { links[$0] }.filter { $0.other(focus.node) == near }
        return (between.first(where: \.mine) ?? between.min { $0.group < $1.group })?.group
    }

    /// Shortest paths (fewest links) from known words to `node`, passing only through words I've seen.
    /// Empty when the word itself is known. Each path starts at the familiar word and ends at `node`.
    func pathsToFamiliar(from node: Int, states: [MapState], linkStates: [LinkState]? = nil, limit: Int, maxDepth: Int) -> [[Int]] {
        func strength(_ l: Int) -> LinkState { linkStates?[l] ?? LinkState(states[links[l].a], states[links[l].b]) }
        guard !states[node].isGreen else { return [] }
        var parent: [Int: Int] = [node: node]
        var frontier = [node]
        var found: [Int] = []
        for _ in 0..<maxDepth where found.count < limit && !frontier.isEmpty {
            var next: [Int] = []
            for current in frontier {
                // My own links first, then stronger ones, so ties prefer the route I made or the solid one.
                let ordered = linksOf[current].sorted {
                    (links[$0].mine ? 0 : 1, strength($0)) < (links[$1].mine ? 0 : 1, strength($1))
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

    /// Lowercased, without a leading article.
    static func bare(_ s: String) -> String {
        let lower = s.lowercased()
        for article in ["de ", "het ", "een "] where lower.hasPrefix(article) { return String(lower.dropFirst(article.count)) }
        return lower
    }

    /// Words whose Dutch or English starts with (then contains) the query, for search.
    func search(_ query: String, labels: [String], glosses: [String], limit: Int = 8) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        var scored: [(Int, Int)] = []
        for i in keys.indices {
            if let score = Self.matchScore(q, label: labels[i], gloss: glosses[i]) { scored.append((score, i)) }
        }
        return scored.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
    }

    /// How well a word matches a search (lower is better), or nil: Dutch prefix, then Dutch anywhere,
    /// then English prefix, then English anywhere; shorter words first within each.
    static func matchScore(_ query: String, label: String, gloss: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        let dutch = label.lowercased(), english = gloss.lowercased()
        let score = if bare(label).hasPrefix(q) || dutch.hasPrefix(q) { 0 }
            else if dutch.contains(q) { 1 }
            else if english.hasPrefix(q) { 2 }
            else if english.contains(q) { 3 }
            else { -1 }
        return score < 0 ? nil : score * 1000 + min(label.count, 999)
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

/// Meaning vectors of the core words (built with the network, same order as its nodes),
/// to find the closest core words to a word I add.
struct NetworkVectors: Sendable {
    let count: Int
    let dims: Int
    let values: [Int8]

    static let shared: NetworkVectors? = {
        guard let url = Bundle.main.url(forResource: "network_vectors", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        return NetworkVectors(data)
    }()

    init?(_ data: Data) {
        guard data.count >= 15, data.prefix(3) == Data("NV1".utf8) else { return nil }
        func uint32(at offset: Int) -> Int {
            Int(data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
        }
        count = uint32(at: 3)
        dims = uint32(at: 7)
        guard data.count == 15 + count * dims else { return nil }
        values = data.subdata(in: 15..<data.count).map { Int8(bitPattern: $0) }
    }

    /// Node `i`'s vector, scaled to length 1.
    func vector(at i: Int) -> [Float] {
        let raw = values[(i * dims)..<((i + 1) * dims)].map { Float($0) }
        let norm = max(1e-6, raw.reduce(0) { $0 + $1 * $1 }.squareRoot())
        return raw.map { $0 / norm }
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return -1 }
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in a.indices { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        return dot / max(1e-6, (na * nb).squareRoot())
    }

    /// The `limit` nodes whose meaning is closest to `vector`, best first.
    func nearest(to vector: [Float], limit: Int) -> [Int] {
        guard vector.count == dims else { return [] }
        var scores: [(Int, Float)] = []
        scores.reserveCapacity(count)
        for i in 0..<count {
            var dot: Float = 0
            let start = i * dims
            for d in 0..<dims { dot += Float(values[start + d]) * vector[d] }
            scores.append((i, dot))
        }
        return scores.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}
