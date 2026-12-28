import Foundation
import SwiftData

/// N1a: links a word I added into the network, the way the build linked the core words:
/// its closest core words in meaning (one embedding call) plus words that share its spelling,
/// then the AI picks 3–6 of them, each with a kind and a short reason. One call per word.
@MainActor
final class NetworkLinker {
    static let shared = NetworkLinker()

    /// Words being linked right now (keys), so the UI can show it.
    private(set) var working: Set<String> = []

    struct Choice: Codable {
        let to: String
        let kind: String
        let reason: String
    }

    private struct Answer: Codable {
        let links: [Choice]
    }

    static let prompt = """
    You connect Dutch words in a learner's memory network (English speaker, about A2, lives in the \
    Netherlands, Dutch partner, baby on the way). Given a NEW word and CANDIDATE words already in \
    the network, choose the 3 to 6 candidates a brain would most naturally connect it to, and say how:
    family: same root or word family (huis, thuis, huisje); together: said together in a common \
    phrase (koffie, zetten); scene: same everyday situation (kassa, bon, pinnen); close: close in \
    meaning or a synonym; opposite: opposite or contrast.
    reason: 3-8 English words a learner would find memorable ("you pay at the kassa").
    Only use candidates from the list, exactly as written.
    """

    private static func schema(_ candidates: [String]) -> [String: Any] { [
        "type": "object", "additionalProperties": false, "required": ["links"],
        "properties": [
            "links": [
                "type": "array",
                "items": [
                    "type": "object", "additionalProperties": false,
                    "required": ["to", "kind", "reason"],
                    "properties": [
                        "to": ["type": "string", "enum": candidates],
                        "kind": ["type": "string", "enum": LinkKind.aiKinds.map(\.rawValue)],
                        "reason": ["type": "string"],
                    ],
                ],
            ],
        ],
    ] }

    /// Candidates: closest core words in meaning, then words sharing a part of the spelling
    /// (a word inside a compound, an expression's words), among the core and my own words.
    nonisolated static func candidates(for item: (key: String, dutch: String), nearest: [String], others: [String]) -> [String] {
        let bare = WordNetwork.bare(item.dutch)
        var spelling: [String] = []
        for key in others where key != item.key {
            let other = WordNetwork.bare(key)
            guard other.count >= 4, bare.count >= 4 else { continue }
            let tokens = Set(bare.split(separator: " ").map(String.init))
            if bare.contains(other) || other.contains(bare) || tokens.contains(other) {
                spelling.append(key)
                if spelling.count == 6 { break }
            }
        }
        var seen = Set<String>()
        return (nearest + spelling).filter { $0 != item.key && seen.insert($0).inserted }
    }

    /// Links `item` and saves the links. Throws when there's no key or the network is offline.
    func link(_ item: LearningItem, in context: ModelContext) async throws {
        guard !working.contains(item.key) else { return }
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        working.insert(item.key)
        defer { working.remove(item.key) }

        let network = WordNetwork.shared
        // My other added words get their vectors too (one call), so new words can link to them.
        let mine = ((try? context.fetch(FetchDescriptor<LearningItem>(predicate: #Predicate { $0.isUserAdded }))) ?? [])
            .filter { $0.key != item.key }
        try await storeVectors(for: [item] + mine.filter { $0.meaningVector == nil }.prefix(100), key: key)
        var nearest: [String] = []
        if let vector = item.meaningVector {
            if let vectors = NetworkVectors.shared {
                nearest = vectors.nearest(to: vector, limit: 16).map { network.keys[$0] }
            }
            // My own words closest in meaning.
            nearest += mine.compactMap { other in other.meaningVector.map { (other.key, NetworkVectors.cosine(vector, $0)) } }
                .sorted { $0.1 > $1.1 }
                .prefix(5)
                .map(\.0)
        }
        let candidates = Self.candidates(for: (item.key, item.dutch), nearest: nearest, others: network.keys + mine.map(\.key))
        guard !candidates.isEmpty else { return }

        struct Input: Encodable { let new: String; let meaning: String; let candidates: [String] }
        let user = String(decoding: try JSONEncoder().encode(
            Input(new: item.dutch, meaning: item.english, candidates: candidates)), as: UTF8.self)
        let answer: Answer = try await OpenAIClient.structured(
            system: Self.prompt, user: user, name: "links",
            schema: try JSONSerialization.data(withJSONObject: Self.schema(candidates)), key: key)

        var chosen = answer.links.filter { candidates.contains($0.to) && LinkKind(rawValue: $0.kind) != nil }
        if chosen.isEmpty, let first = candidates.first {
            chosen = [Choice(to: first, kind: LinkKind.close.rawValue, reason: "close in meaning")]
        }
        var linked = Set<String>()
        for choice in chosen.prefix(6) where linked.insert(choice.to).inserted {
            context.insert(NetworkLink(a: item.key, b: choice.to, kind: choice.kind, reason: String(choice.reason.prefix(80))))
        }
        try context.save()
    }

    /// Embeds the words that have no meaning vector yet and stores them on the cards.
    func storeVectors(for items: [LearningItem], key: String) async throws {
        let missing = items.filter { $0.meaningVector == nil && WordNetwork.shared.index[$0.key] == nil }
        guard !missing.isEmpty else { return }
        let vectors = try await OpenAIClient.embeddings(missing.map { "\($0.dutch) — \($0.english)" }, key: key)
        for (item, vector) in zip(missing, vectors) { item.meaningVector = vector }
    }

    /// A word's meaning vector: from the shipped core vectors, or my word's own (fetched once).
    func vector(for item: LearningItem) async -> [Float]? {
        if let node = WordNetwork.shared.index[item.key], let vectors = NetworkVectors.shared, node < vectors.count {
            return vectors.vector(at: node)
        }
        if item.meaningVector == nil, let key = KeychainStore.loadKey() {
            try? await storeVectors(for: [item], key: key)
        }
        return item.meaningVector
    }

    // MARK: Link it (N2)

    /// Words I know to tie `item` to, closest in meaning first (core words and my own).
    func suggestions(for item: LearningItem, known: [LearningItem], excluding: Set<String>) async -> [LearningItem] {
        let pool = known.filter { $0.key != item.key && !excluding.contains($0.key) }
        guard let source = await vector(for: item) else { return Array(pool.prefix(24)) }
        let vectors = NetworkVectors.shared
        let scored: [(LearningItem, Float)] = pool.compactMap { other in
            if let node = WordNetwork.shared.index[other.key], let vectors, node < vectors.count {
                return (other, NetworkVectors.cosine(source, vectors.vector(at: node)))
            }
            return other.meaningVector.map { (other, NetworkVectors.cosine(source, $0)) }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(24).map(\.0)
    }

    static let reasonPrompt = """
    A Dutch learner wants to tie a word they struggle with to a word they already know, so one     recalls the other. Write 3 different short reasons (4-12 English words each, Dutch words may     appear) for the given connection. Make them concrete and easy to picture, and use the learner's     own life where it fits (see "about me"). For "a moment of mine", imagine a moment from their life     in which both words naturally appear. Never just translate the words.
    """

    /// Three reasons to pick from for my own link (one call).
    func draftReasons(from item: LearningItem, to other: LearningItem, kind: LinkKind) async throws -> [String] {
        guard let key = KeychainStore.loadKey() else { throw OpenAIError.noKey }
        struct Input: Encodable {
            let hard: String; let hardMeaning: String; let known: String; let knownMeaning: String
            let connection: String; let aboutMe: String
        }
        struct Reasons: Codable { let reasons: [String] }
        let about = UserDefaults.standard.string(forKey: DrillSettings.aboutMeKey) ?? ""
        let user = String(decoding: try JSONEncoder().encode(Input(
            hard: item.dutch, hardMeaning: item.english, known: other.dutch, knownMeaning: other.english,
            connection: kind.label, aboutMe: about.isEmpty ? "lives in the Netherlands, Dutch partner, baby on the way" : about)),
            as: UTF8.self)
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["reasons"],
            "properties": ["reasons": ["type": "array", "items": ["type": "string"]]],
        ]
        let answer: Reasons = try await OpenAIClient.structured(
            system: Self.reasonPrompt, user: user, name: "reasons",
            schema: try JSONSerialization.data(withJSONObject: schema), key: key)
        return Array(answer.reasons.prefix(3))
    }

    /// Saves my own link; it starts growing.
    func saveOwn(from item: LearningItem, to other: LearningItem, kind: LinkKind, reason: String, in context: ModelContext) {
        context.insert(NetworkLink(a: item.key, b: other.key, kind: kind.rawValue, reason: String(reason.prefix(100)), mine: true))
        LinkStrength.startOwn(item.key, other.key, in: context)
        try? context.save()
    }
}
