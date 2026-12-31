import Foundation

/// N9: how a focused word's linked words are sorted on each face of its prism. Meaning keeps the
/// directions they had; the others sort them by their labels.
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

    /// One line under the menu.
    var blurb: String {
        switch self {
        case .meaning: "Around the word, the way they sit in the network."
        case .opposites: "Opposites on the left, similar words on the right."
        case .feeling: "Negative left, neutral in the middle, positive right."
        case .type: "A row for each kind of word."
        }
    }
}

/// A focused word's words in 3D: one face per link group (Describe, Phrases, Actions, Memories)
/// around the word like the sides of a prism, the first facing me; turning brings the next one
/// round. On a face, words I know well sit nearer me and new ones further back.
struct FocusLayout: Sendable, Equatable {
    struct Face: Sendable, Equatable {
        let group: LinkGroup
        /// Around the vertical axis: the face looks along (sin, 0, cos) of this.
        let angle: Double
    }

    struct Caption: Sendable, Equatable {
        let text: String
        let face: Int
        /// Relative to the focused word.
        let position: SIMD3<Double>
        var title = false
    }

    /// Each word of the focus, relative to the focused word.
    let positions: [Int: SIMD3<Double>]
    let faces: [Face]
    /// The face each word is on (the focused word is on none).
    let faceOf: [Int: Int]
    let captions: [Caption]

    static let empty = FocusLayout(positions: [:], faces: [], faceOf: [:], captions: [])

    /// How much of a face shows with the camera turned to `yaw`: 1 facing me, 0 from side-on.
    func visibility(face: Int, yaw: Double) -> Double {
        guard faces.count > 1, faces.indices.contains(face) else { return 1 }
        return min(1, max(0, (cos(faces[face].angle + yaw) - 0.3) / 0.55))
    }

    func visibility(node: Int, yaw: Double) -> Double {
        guard let face = faceOf[node] else { return 1 }
        return visibility(face: face, yaw: yaw)
    }

    /// The camera turn that shows `face` square on, nearest to `yaw`.
    func yaw(showing face: Int, near yaw: Double) -> Double {
        let target = -faces[face].angle
        return target + 2 * .pi * ((yaw - target) / (2 * .pi)).rounded()
    }

    /// The face most turned towards me.
    func front(yaw: Double) -> Int? {
        faces.indices.max { cos(faces[$0].angle + yaw) < cos(faces[$1].angle + yaw) }
    }

    /// `base`: the angle of the first face, so it faces the camera as it is now (-yaw).
    static func make(_ network: WordNetwork, focus: WordNetwork.Focus, states: [MapState],
                     positions: [SIMD3<Float>], arrangement: Arrangement, base: Double) -> FocusLayout {
        let node = focus.node
        var byGroup: [LinkGroup: [Int]] = [:]
        for (i, hop) in focus.hops where hop == 1 {
            byGroup[network.group(of: i, in: focus) ?? .describe, default: []].append(i)
        }
        let groups = LinkGroup.allCases.filter { byGroup[$0] != nil }
        let faces = groups.enumerated().map { k, group in
            Face(group: group, angle: base + 2 * .pi * Double(k) / Double(max(groups.count, 1)))
        }
        let offset = groups.count > 1 ? 0.25 : 0

        func depth(_ i: Int) -> Double {
            switch states[i] {
            case .solid, .known, .likely: 0.2
            case .fading, .notKnown: 0
            case .unseen: -0.25
            }
        }
        func point(_ face: Int, _ u: Double, _ v: Double, _ d: Double) -> SIMD3<Double> {
            let a = faces[face].angle
            return SIMD3(sin(a), 0, cos(a)) * (offset + d) + SIMD3(cos(a), 0, -sin(a)) * u + SIMD3(0, v, 0)
        }

        var result: [Int: SIMD3<Double>] = [node: .zero]
        var faceOf: [Int: Int] = [:]
        var uv: [Int: SIMD2<Double>] = [:]
        var captions: [Caption] = []
        for (f, group) in groups.enumerated() {
            let members = byGroup[group]!.sorted()
            captions.append(Caption(text: group.label, face: f, position: point(f, 0, 0.9, 0), title: true))
            let placed = place(members, network: network, focus: node, positions: positions,
                               arrangement: arrangement, describing: group == .describe)
            for (i, spot) in placed.spots {
                uv[i] = spot
                faceOf[i] = f
                result[i] = point(f, spot.x, spot.y, depth(i))
            }
            for caption in placed.captions {
                captions.append(Caption(text: caption.text, face: f, position: point(f, caption.at.x, caption.at.y, 0)))
            }
        }
        // Further words on a path: on the face of the linked word they lead through, further out.
        var used: [Int: Int] = [:]
        for (i, hop) in focus.hops.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) where hop >= 2 {
            guard let through = focus.via[i], let face = faceOf[through], let spot = uv[through] else { continue }
            let n = used[through * 16 + hop, default: 0]
            used[through * 16 + hop] = n + 1
            let angle = atan2(spot.y, spot.x) + Double(n) * 0.28 * (n % 2 == 0 ? 1 : -1)
            let radius = (spot * spot).sum().squareRoot() + 0.3 * Double(hop - 1)
            faceOf[i] = face
            result[i] = point(face, cos(angle) * radius, sin(angle) * radius, depth(i))
        }
        return FocusLayout(positions: result, faces: faces, faceOf: faceOf, captions: captions)
    }

    /// Where each word goes on its face (u right, v up; the focused word at 0, 0), and the face's
    /// own captions (Negative / Positive, word types).
    private static func place(_ members: [Int], network: WordNetwork, focus: Int, positions: [SIMD3<Float>],
                              arrangement: Arrangement, describing: Bool)
        -> (spots: [Int: SIMD2<Double>], captions: [(text: String, at: SIMD2<Double>)]) {
        let labels = network.labels
        func column(_ words: [Int], u: Double, skipMiddle: Bool = false) -> [Int: SIMD2<Double>] {
            var spots: [Int: SIMD2<Double>] = [:]
            if skipMiddle {
                // Around the focused word: alternately above and below it.
                for (j, i) in words.enumerated() {
                    let row = Double(j / 2)
                    spots[i] = SIMD2(u + (j % 4 < 2 ? -0.08 : 0.08), (j % 2 == 0 ? 1 : -1) * (0.24 + 0.14 * row))
                }
            } else {
                for (j, i) in words.enumerated() {
                    spots[i] = SIMD2(u + (j % 2 == 0 ? -0.07 : 0.07), (Double(words.count - 1) / 2 - Double(j)) * 0.14)
                }
            }
            return spots
        }
        func meaning() -> [Int: SIMD2<Double>] {
            let ordered = members.sorted { a, b in
                let da = positions[a] - positions[focus], db = positions[b] - positions[focus]
                return atan2(Double(da.y), Double(da.x)) < atan2(Double(db.y), Double(db.x))
            }
            var spots: [Int: SIMD2<Double>] = [:]
            for (j, i) in ordered.enumerated() {
                let angle = .pi / 2 - 2 * .pi * Double(j) / Double(max(ordered.count, 1))
                let radius = j % 2 == 0 ? 0.5 : 0.64          // staggered, so neighbouring labels don't collide
                spots[i] = SIMD2(cos(angle) * radius, sin(angle) * radius)
            }
            return spots
        }
        switch arrangement {
        case .meaning:
            return (meaning(), [])
        case .opposites:
            func kind(_ i: Int) -> LinkKind? {
                network.linksOf[focus].map { network.links[$0] }.first { $0.other(focus) == i }?.kind
            }
            let opposite = members.filter { kind($0) == .opposite }
            guard describing, !opposite.isEmpty else { return (meaning(), []) }
            let similar = members.filter { kind($0) != .opposite }
            let top = Double(max(opposite.count, similar.count) - 1) / 2 * 0.14 + 0.16
            return (column(opposite, u: -0.55).merging(column(similar, u: 0.55)) { a, _ in a },
                    [("Opposite", SIMD2(-0.55, top)), ("Similar", SIMD2(0.55, top))])
        case .feeling:
            let negative = members.filter { labels[$0].polarity < 0 }
            let positive = members.filter { labels[$0].polarity > 0 }
            let neutral = members.filter { labels[$0].polarity == 0 }
            let top = Double(max(negative.count, positive.count, 1) - 1) / 2 * 0.14 + 0.16
            var captions: [(text: String, at: SIMD2<Double>)] = []
            if !negative.isEmpty { captions.append(("Negative", SIMD2(-0.6, top))) }
            if !positive.isEmpty { captions.append(("Positive", SIMD2(0.6, top))) }
            let spots = column(negative, u: -0.6)
                .merging(column(positive, u: 0.6)) { a, _ in a }
                .merging(column(neutral, u: 0, skipMiddle: true)) { a, _ in a }
            return (spots, captions)
        case .type:
            let kinds = ArrangementTypes.groups
            let rowOf = members.map { i in kinds.firstIndex { $0.types.contains(labels[i].type) } ?? kinds.count - 1 }
            let present = Array(Set(rowOf)).sorted()
            let heights = Array([0.3, -0.3, 0.6, -0.6, 0.9].prefix(present.count)).sorted(by: >)
            var spots: [Int: SIMD2<Double>] = [:]
            var captions: [(text: String, at: SIMD2<Double>)] = []
            for (r, kind) in present.enumerated() {
                let row = zip(members, rowOf).filter { $0.1 == kind }.map(\.0)
                let step = row.count > 1 ? min(0.26, 1.3 / Double(row.count - 1)) : 0
                for (j, i) in row.enumerated() {
                    spots[i] = SIMD2((Double(j) - Double(row.count - 1) / 2) * step, heights[r] + (j % 2 == 0 ? 0.03 : -0.03))
                }
                captions.append((kinds[kind].name, SIMD2(0, heights[r] + 0.11)))
            }
            return (spots, captions)
        }
    }
}

/// The kinds of word the Type arrangement sorts by.
enum ArrangementTypes {
    static let groups: [(name: String, types: Set<String>)] = [
        ("Nouns", ["noun"]),
        ("Verbs", ["verb"]),
        ("Describing words", ["adjective", "adverb"]),
        ("Expressions", ["expression"]),
        ("Small words", ["pronoun", "preposition", "conjunction", "number", "interjection", "other"]),
    ]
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
