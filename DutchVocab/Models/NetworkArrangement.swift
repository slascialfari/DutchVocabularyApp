import Foundation

/// N9: what pulls the words together in the network. Meaning is the built layout (links);
/// the others place every word by its labels, keeping words of similar meaning near each other
/// where they can. Words a view doesn't cover fade.
enum Arrangement: String, CaseIterable, Sendable {
    case meaning, opposites, feeling, type

    var label: String {
        switch self {
        case .meaning: "Meaning"
        case .opposites: "Opposites"
        case .feeling: "Positive ↔ negative"
        case .type: "Word type"
        }
    }

    /// For the menu button, so the word count beside it keeps its room.
    var shortLabel: String {
        switch self {
        case .meaning: "Meaning"
        case .opposites: "Opposites"
        case .feeling: "Feeling"
        case .type: "Type"
        }
    }

    var symbol: String {
        switch self {
        case .meaning: "point.3.connected.trianglepath.dotted"
        case .opposites: "arrow.left.and.right"
        case .feeling: "plusminus"
        case .type: "square.grid.2x2"
        }
    }

    /// One line for the legend.
    var blurb: String {
        switch self {
        case .meaning: "Linked words pull together."
        case .opposites: "Each line is a scale: its two ends pull apart."
        case .feeling: "Negative words on the left, positive on the right."
        case .type: "Words grouped by what kind of word they are."
        }
    }
}

/// Where every word sits in one arrangement, which words it covers, its captions, and which
/// links it draws when nothing is focused.
struct ArrangedLayout: Sendable {
    struct Guide: Sendable, Hashable {
        let text: String
        let position: SIMD3<Float>
        /// A heading (Negative, Positive) rather than a group's name.
        var heading = false
        /// A word's own name (the ends of a scale), drawn brighter.
        var word = false
    }

    let positions: [SIMD3<Float>]
    let covered: [Bool]
    let guides: [Guide]
    let showLinks: [Bool]

    static func make(_ network: WordNetwork, _ arrangement: Arrangement) -> ArrangedLayout {
        switch arrangement {
        case .meaning:
            return ArrangedLayout(positions: network.positions, covered: network.keys.map { _ in true }, guides: [],
                                  showLinks: network.links.map { _ in true })
        case .opposites: return opposites(network)
        case .feeling: return feeling(network)
        case .type: return type(network)
        }
    }

    /// A small fixed offset per word, so words in the same spot don't sit exactly on top of each other.
    private static func jitter(_ key: String, _ amount: Float) -> SIMD3<Float> {
        WordNetwork.direction(key) * amount
    }

    // MARK: Opposites

    /// Scales in two columns, biggest first; on each, the "less" end left, the "more" end right.
    private static func opposites(_ network: WordNetwork) -> ArrangedLayout {
        let labels = network.labels
        var members: [String: [Int]] = [:]
        for i in network.keys.indices where !labels[i].scale.isEmpty { members[labels[i].scale, default: []].append(i) }
        let scales = members.keys.sorted { (members[$0]!.count, $1) > (members[$1]!.count, $0) }
        let rows = max(1, (scales.count + 1) / 2)
        let spacing: Float = rows > 1 ? min(0.2, 2.3 / Float(rows - 1)) : 0
        var positions = faded(network)
        var covered = network.keys.map { _ in false }
        var guides: [Guide] = [], ends: [Guide] = []
        for (s, scale) in scales.enumerated() {
            let column: Float = s % 2 == 0 ? -0.62 : 0.62
            let y = Float(rows - 1) / 2 * spacing - Float(s / 2) * spacing
            guides.append(Guide(text: scale, position: SIMD3(column, y + 0.06, 0)))
            // Each end fills outward from near the middle, in meaning order so close words sit together.
            let byPole = Dictionary(grouping: members[scale]!, by: { labels[$0].pole })
            for (pole, words) in byPole {
                // The most common word sits at the very end and is named there (hoog, laag).
                let sorted = words.sorted()
                if pole != 0, let first = sorted.first {
                    ends.append(Guide(text: network.keys[first], position: SIMD3(column + Float(pole) * 0.46, y + 0.06, 0),
                                      word: true))
                }
                for (k, i) in sorted.enumerated() {
                    let step: Float = min(0.09, 0.36 / Float(max(1, sorted.count - 1)))
                    let x: Float = pole == 0
                        ? (Float(k) - Float(sorted.count - 1) / 2) * min(0.06, 0.2 / Float(max(1, sorted.count)))
                        : Float(pole) * (0.46 - Float(k) * step)
                    positions[i] = SIMD3(column + x, y, 0) + jitter(network.keys[i], 0.012)
                    covered[i] = true
                }
            }
        }
        // Only links along a scale: across scales they'd cut through the chart.
        let showLinks = network.links.map {
            covered[$0.a] && covered[$0.b] && $0.group == .describe && labels[$0.a].scale == labels[$0.b].scale
        }
        return ArrangedLayout(positions: positions, covered: covered, guides: ends + guides, showLinks: showLinks)
    }

    // MARK: Positive ↔ negative

    /// Negative left, positive right, neutral faded in the middle; within a column the meaning layout,
    /// squeezed, so words about the same thing stay together.
    private static func feeling(_ network: WordNetwork) -> ArrangedLayout {
        let labels = network.labels
        var positions = network.positions
        var covered = network.keys.map { _ in false }
        for i in network.keys.indices {
            let p = network.positions[i]
            let polarity = Float(max(-1, min(1, labels[i].polarity)))
            positions[i] = SIMD3(polarity * 0.78 + p.x * 0.24, p.y * 0.95, p.z * 0.3)
            covered[i] = polarity != 0
        }
        let guides = [
            Guide(text: "Negative", position: SIMD3(-0.78, 1.12, 0), heading: true),
            Guide(text: "Positive", position: SIMD3(0.78, 1.12, 0), heading: true),
        ]
        return ArrangedLayout(positions: positions, covered: covered, guides: guides,
                              showLinks: network.links.map { _ in false })
    }

    // MARK: Word type

    static let typeGroups: [(name: String, types: Set<String>)] = [
        ("Nouns", ["noun"]),
        ("Verbs", ["verb"]),
        ("Describing words", ["adjective", "adverb"]),
        ("Expressions", ["expression"]),
        ("Small words", ["pronoun", "preposition", "conjunction", "number", "interjection", "other"]),
    ]

    /// A cloud per kind of word around a ring facing me, each the meaning layout shrunk to fit.
    private static func type(_ network: WordNetwork) -> ArrangedLayout {
        let labels = network.labels
        var counts = [Int](repeating: 0, count: typeGroups.count)
        let groupOf = network.keys.indices.map { i in
            typeGroups.firstIndex { $0.types.contains(labels[i].type) } ?? typeGroups.count - 1
        }
        for g in groupOf { counts[g] += 1 }
        let average = Float(max(1, network.keys.count)) / Float(typeGroups.count)
        let centres = typeGroups.indices.map { g -> SIMD3<Float> in
            let angle = Float.pi / 2 - 2 * Float.pi * Float(g) / Float(typeGroups.count)
            return SIMD3(cos(angle) * 0.72, sin(angle) * 0.72, 0)
        }
        let size = counts.map { min(0.36, 0.22 * (Float(max($0, 1)) / average).squareRoot()) }
        var positions = network.positions
        for i in network.keys.indices {
            let g = groupOf[i]
            positions[i] = centres[g] + network.positions[i] * size[g]
        }
        let guides = typeGroups.indices.map { g in
            Guide(text: "\(typeGroups[g].name) · \(counts[g])", position: centres[g] + SIMD3(0, size[g] + 0.1, 0))
        }
        return ArrangedLayout(positions: positions, covered: network.keys.map { _ in true }, guides: guides,
                              showLinks: network.links.map { _ in false })
    }

    /// Words a view doesn't cover: pushed out to a faint shell around it.
    private static func faded(_ network: WordNetwork) -> [SIMD3<Float>] {
        network.keys.indices.map { i in WordNetwork.direction(network.keys[i]) * 2.6 }
    }
}

/// N11: a meaning group's soft glow on the zoomed-out network, centred on where most of its
/// words sit (its densest part, not its average: groups overlap a lot).
struct GroupGlow: Sendable, Hashable {
    let name: String
    let centre: SIMD3<Float>
    let radius: Float
    let count: Int
    /// 0…1 around the colour wheel, fixed per group.
    let hue: Double

    /// The glows for the words on show, biggest group first; groups with fewer than `minimum` words are left out.
    static func make(_ network: WordNetwork, positions: [SIMD3<Float>], visible: [Bool], minimum: Int = 8) -> [GroupGlow] {
        var members: [String: [Int]] = [:]
        for i in network.keys.indices where visible[i] && !network.labels[i].theme.isEmpty {
            members[network.labels[i].theme, default: []].append(i)
        }
        func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
            let d = a - b
            return (d * d).sum().squareRoot()
        }
        var glows: [GroupGlow] = []
        for (name, words) in members where words.count >= minimum {
            // Mean shift: start at the average, then move to the average of the closest half, three times.
            var centre = words.map { positions[$0] }.reduce(.zero, +) / Float(words.count)
            var core = words
            for _ in 0..<3 {
                core = words.sorted { distance(positions[$0], centre) < distance(positions[$1], centre) }
                    .prefix(max(minimum / 2, words.count / 2)).map { $0 }
                centre = core.map { positions[$0] }.reduce(.zero, +) / Float(core.count)
            }
            let spread = core.map { distance(positions[$0], centre) }.sorted()
            let radius = spread.isEmpty ? 0.1 : spread[spread.count * 3 / 4]
            let hue = Double(Themes.all.firstIndex(of: name) ?? 0) / Double(max(1, Themes.all.count))
            glows.append(GroupGlow(name: name, centre: centre, radius: max(0.08, min(0.4, radius)),
                                   count: words.count, hue: hue))
        }
        return glows.sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }
}
