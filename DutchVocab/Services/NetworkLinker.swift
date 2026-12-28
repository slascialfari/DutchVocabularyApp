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
                        "kind": ["type": "string", "enum": LinkKind.allCases.map(\.rawValue)],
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
        var nearest: [String] = []
        if let vectors = NetworkVectors.shared {
            let vector = try await OpenAIClient.embedding("\(item.dutch) — \(item.english)", key: key)
            nearest = vectors.nearest(to: vector, limit: 16).map { network.keys[$0] }
        }
        let mine = ((try? context.fetch(FetchDescriptor<LearningItem>(predicate: #Predicate { $0.isUserAdded }))) ?? [])
            .map(\.key)
        let candidates = Self.candidates(for: (item.key, item.dutch), nearest: nearest, others: network.keys + mine)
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
}
