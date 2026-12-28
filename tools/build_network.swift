// Builds DutchVocab/Resources/network.json: links between the core cards and a fixed 3D layout.
//
// The word network (N0) ships with the app, so every card has its neighbours and a place
// from day one; the learner's progress only decides how bright each word and link is.
//
// Steps (each cached in data/seed/network/, so a rerun only pays for what's missing):
//   1. Embeddings of "item — meaning" (OpenAI text-embedding-3-small, 512 dims).
//   2. Candidates per card: 12 nearest in meaning + up to 5 by spelling (compounds,
//      separable verbs, the word inside an expression).
//   3. The model picks 3–6 links per card from its candidates, with a kind and a short reason.
//   4. A force layout in 3D (deterministic), scaled to a unit sphere.
//
// The API key is read from the macOS Keychain (service "openai-api-key"), never printed.
// Run from the repo root:
//   mkdir -p build && swiftc -O -parse-as-library tools/build_network.swift -o build/build_network && build/build_network

import Foundation

// MARK: - Cards (same keys as SeedImporter)

struct SeedFile: Decodable { let items: [Card] }
struct Card: Decodable {
    let lemma: String, english: String, kind: String, rank: Int
    let expressions: [Expr]
}
struct Expr: Decodable { let dutch: String, english: String, kind: String }
struct Item { let key: String, dutch: String, english: String, kind: String }

func loadItems() throws -> [Item] {
    let file = try JSONDecoder().decode(SeedFile.self, from: Data(contentsOf: URL(fileURLWithPath: "DutchVocab/Resources/seed.json")))
    var seen = Set<String>(), items: [Item] = []
    func add(_ i: Item) { if !i.key.isEmpty, seen.insert(i.key).inserted { items.append(i) } }
    for c in file.items.sorted(by: { $0.rank < $1.rank }) {
        add(Item(key: c.lemma.lowercased(), dutch: c.lemma, english: c.english, kind: c.kind))
        for e in c.expressions.prefix(9) { add(Item(key: e.dutch.lowercased(), dutch: e.dutch, english: e.english, kind: e.kind)) }
    }
    return items
}

// MARK: - OpenAI

func apiKey() throws -> String {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["find-generic-password", "-s", "openai-api-key", "-w"]
    p.standardOutput = out
    try p.run(); p.waitUntilExit()
    let key = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { throw NSError(domain: "key", code: 1, userInfo: [NSLocalizedDescriptionKey: "No key in Keychain"]) }
    return key
}

func post(_ path: String, _ body: [String: Any], key: String) async throws -> [String: Any] {
    var req = URLRequest(url: URL(string: "https://api.openai.com/v1/\(path)")!)
    req.httpMethod = "POST"; req.timeoutInterval = 300
    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    var wait: UInt64 = 4
    for attempt in 1...4 {
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 { return try JSONSerialization.jsonObject(with: data) as! [String: Any] }
        if attempt < 4, code == 429 || code >= 500 { try await Task.sleep(nanoseconds: wait * 1_000_000_000); wait *= 2; continue }
        throw NSError(domain: "http", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code): \(String(decoding: data.prefix(300), as: UTF8.self))"])
    }
    throw NSError(domain: "http", code: 0)
}

let cacheDir = URL(fileURLWithPath: "data/seed/network", isDirectory: true)
func readCache<T: Decodable>(_ name: String, as: T.Type) -> T? {
    (try? Data(contentsOf: cacheDir.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
}
func writeCache<T: Encodable>(_ name: String, _ value: T) throws {
    try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: cacheDir.appendingPathComponent(name))
}

// MARK: - 1. Embeddings

func embeddings(_ items: [Item], key: String) async throws -> [String: [Float]] {
    var cache = readCache("embeddings.json", as: [String: [Float]].self) ?? [:]
    let missing = items.filter { cache[$0.key] == nil }
    for start in stride(from: 0, to: missing.count, by: 400) {
        let batch = Array(missing[start..<min(start + 400, missing.count)])
        let json = try await post("embeddings", [
            "model": "text-embedding-3-small", "dimensions": 512,
            "input": batch.map { "\($0.dutch) — \($0.english)" },
        ], key: key)
        let data = json["data"] as! [[String: Any]]
        for row in data {
            let i = row["index"] as! Int
            cache[batch[i].key] = (row["embedding"] as! [Double]).map(Float.init)
        }
        try writeCache("embeddings.json", cache)
        print("embeddings: \(min(start + 400, missing.count)) of \(missing.count) new")
    }
    return cache
}

// MARK: - 2. Candidates

func bare(_ s: String) -> String {
    var t = s.lowercased()
    for a in ["de ", "het ", "een "] where t.hasPrefix(a) { t.removeFirst(a.count) }
    return String(t.filter { $0.isLetter || $0 == " " })
}

func candidates(_ items: [Item], _ emb: [String: [Float]]) -> [[Int]] {
    let n = items.count
    var vecs = items.map { item -> [Float] in
        let v = emb[item.key]!
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return v.map { $0 / norm }
    }
    var result = [[Int]](repeating: [], count: n)
    // Meaning: 12 nearest by cosine.
    vecs.withUnsafeMutableBufferPointer { vb in
        for i in 0..<n {
            var best: [(Float, Int)] = []
            let a = vb[i]
            for j in 0..<n where j != i {
                let b = vb[j]
                var s: Float = 0
                for k in 0..<a.count { s += a[k] * b[k] }
                if best.count < 12 { best.append((s, j)); best.sort { $0.0 > $1.0 } }
                else if s > best[11].0 { best[11] = (s, j); best.sort { $0.0 > $1.0 } }
            }
            result[i] = best.map(\.1)
        }
    }
    // Spelling: one card's word inside another (water → waterkraan, spreken → afspreken,
    // dokter → naar de dokter gaan), longest match first.
    let bares = items.map { bare($0.dutch) }
    for i in 0..<n {
        var found: [(Int, Int)] = []
        let a = bares[i]
        let tokensA = Set(a.split(separator: " ").map(String.init))
        for j in 0..<n where j != i {
            let b = bares[j]
            if b.count >= 4, !b.contains(" ") {
                if a.contains(" ") {
                    if tokensA.contains(b) { found.append((b.count, j)) }
                } else if a.count >= b.count + 3, a.contains(b) {
                    found.append((b.count, j))
                }
            }
            if a.count >= 4, !a.contains(" "), b.contains(" "),
               Set(b.split(separator: " ").map(String.init)).contains(a) {
                found.append((a.count - 1, j))
            }
        }
        for (_, j) in found.sorted(by: { $0.0 > $1.0 }).prefix(5) where !result[i].contains(j) { result[i].append(j) }
    }
    return result
}

// MARK: - 3. Links chosen by the model

struct Chosen: Codable { let to: String, kind: String, reason: String }

let linkPrompt = """
You build a memory network of Dutch words and expressions for one learner: English speaker, \
about A2, lives in the Netherlands with a Dutch partner, a baby on the way.
For each input item, choose the 3 to 6 candidates that a learner's brain would most naturally \
connect to it, so that recalling one helps to recall the other. Kinds:
- family: same root, a compound or derived form, or the word inside an expression (water + kraan);
- together: used together in a common phrase or collocation (een glas water);
- scene: met in the same everyday situation (de wieg, de luier);
- close: close in meaning, a near-synonym (ziek, misselijk);
- opposite: an antonym or natural contrast (nat, droog).
Prefer concrete, memorable links that help recall. Skip weak or generic ones; never link to a \
very common function word just because it appears.
reason: at most 8 words of English, may quote a short Dutch phrase.
Only choose from the item's candidates, and copy their key exactly. key: copy the input key exactly.
"""

let linkSchema: [String: Any] = [
    "type": "object", "additionalProperties": false, "required": ["items"],
    "properties": ["items": [
        "type": "array",
        "items": [
            "type": "object", "additionalProperties": false, "required": ["key", "links"],
            "properties": [
                "key": ["type": "string"],
                "links": ["type": "array", "items": [
                    "type": "object", "additionalProperties": false, "required": ["to", "kind", "reason"],
                    "properties": [
                        "to": ["type": "string"],
                        "kind": ["type": "string", "enum": ["family", "together", "scene", "close", "opposite"]],
                        "reason": ["type": "string"],
                    ],
                ]],
            ],
        ],
    ]],
]

func chooseLinks(_ items: [Item], _ cands: [[Int]], key: String) async throws -> [String: [Chosen]] {
    var cache = readCache("links.json", as: [String: [Chosen]].self) ?? [:]
    let todo = items.indices.filter { cache[items[$0].key] == nil }
    let batches = stride(from: 0, to: todo.count, by: 20).map { Array(todo[$0..<min($0 + 20, todo.count)]) }
    print("links: \(todo.count) cards to link in \(batches.count) calls")
    func user(_ batch: [Int]) -> String {
        batch.map { i -> String in
            let c = cands[i].map { ["key": items[$0].key, "item": items[$0].dutch, "meaning": items[$0].english] }
            let row: [String: Any] = ["key": items[i].key, "item": items[i].dutch, "meaning": items[i].english, "candidates": c]
            return String(decoding: try! JSONSerialization.data(withJSONObject: row), as: UTF8.self)
        }.joined(separator: "\n")
    }
    var done = 0, next = 0
    try await withThrowingTaskGroup(of: [String: [Chosen]].self) { group in
        func launch() {
            guard next < batches.count else { return }
            let batch = batches[next]; next += 1
            let text = user(batch)
            group.addTask {
                let json = try await post("chat/completions", [
                    "model": "gpt-5.5", "reasoning_effort": "low",
                    "messages": [["role": "system", "content": linkPrompt], ["role": "user", "content": text]],
                    "response_format": ["type": "json_schema", "json_schema": ["name": "links", "strict": true, "schema": linkSchema]],
                ], key: key)
                let content = ((json["choices"] as! [[String: Any]])[0]["message"] as! [String: Any])["content"] as! String
                struct Out: Decodable { struct Row: Decodable { let key: String; let links: [Chosen] }; let items: [Row] }
                let out = try JSONDecoder().decode(Out.self, from: Data(content.utf8))
                return Dictionary(out.items.map { ($0.key, $0.links) }, uniquingKeysWith: { a, _ in a })
            }
        }
        for _ in 0..<8 { launch() }
        while let result = try await group.next() {
            for (k, v) in result { cache[k] = v }
            done += 1
            try writeCache("links.json", cache)
            print("links: call \(done) of \(batches.count)")
            launch()
        }
    }
    return cache
}

// MARK: - 4. Layout

struct RNG { var s: UInt64; mutating func next() -> Double { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53) } }

func layout(n: Int, edges: [(Int, Int)]) -> [SIMD3<Double>] {
    var rng = RNG(s: 42)
    var p = (0..<n).map { _ in SIMD3(rng.next() - 0.5, rng.next() - 0.5, rng.next() - 0.5) * 10 }
    let k = 0.55, iterations = 600
    var temp = 1.5
    for _ in 0..<iterations {
        var d = [SIMD3<Double>](repeating: .zero, count: n)
        p.withUnsafeBufferPointer { pb in
            d.withUnsafeMutableBufferPointer { db in
                for i in 0..<n {
                    let a = pb[i]
                    for j in (i + 1)..<n {
                        let v = a - pb[j]
                        let dist2 = max((v * v).sum(), 0.0001)
                        let f = v * (k * k / dist2)
                        db[i] += f; db[j] -= f
                    }
                }
            }
        }
        for (a, b) in edges {
            let v = p[a] - p[b]
            let dist = max(sqrt((v * v).sum()), 0.0001)
            let f = v * (dist / k)
            d[a] -= f; d[b] += f
        }
        for i in 0..<n {
            d[i] -= p[i] * 0.02  // gentle pull to the centre keeps loose words near the rest
            let len = sqrt((d[i] * d[i]).sum())
            if len > 0 { p[i] += d[i] / len * min(len, temp) }
        }
        temp = max(0.02, temp * 0.993)
    }
    let centre = p.reduce(SIMD3<Double>.zero, +) / Double(n)
    p = p.map { $0 - centre }
    let radii = p.map { sqrt(($0 * $0).sum()) }.sorted()
    let scale = radii[Int(Double(n) * 0.95)]
    return p.map { $0 / scale }
}

// MARK: - Main

@main
struct BuildNetwork {
    static func main() async throws {
        let items = try loadItems()
        print("cards: \(items.count)")
        let key = try apiKey()
        let emb = try await embeddings(items, key: key)
        let cands = candidates(items, emb)
        let chosen = try await chooseLinks(items, cands, key: key)

        let index = Dictionary(items.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        var pairs = Set<String>(), degree = [Int](repeating: 0, count: items.count)
        var links: [[String]] = [], edges: [(Int, Int)] = []
        func add(_ i: Int, _ j: Int, _ kind: String, _ reason: String) {
            let id = i < j ? "\(i)|\(j)" : "\(j)|\(i)"
            guard i != j, degree[i] < 10, degree[j] < 10, pairs.insert(id).inserted else { return }
            degree[i] += 1; degree[j] += 1
            links.append([items[i].key, items[j].key, kind, String(reason.prefix(80))]); edges.append((i, j))
        }
        var dropped = 0
        for (i, item) in items.enumerated() {
            let allowed = Set(cands[i].map { items[$0].key })
            for c in (chosen[item.key] ?? []).prefix(6) {
                guard allowed.contains(c.to), let j = index[c.to] else { dropped += 1; continue }
                add(i, j, c.kind, c.reason)
            }
        }
        // Every card gets at least one link: its nearest neighbour in meaning.
        for i in items.indices where degree[i] == 0 { if let j = cands[i].first { add(i, j, "close", "close in meaning") } }
        print("links: \(links.count) (dropped \(dropped) not among candidates)")

        let pos = layout(n: items.count, edges: edges)
        let r3 = { (x: Double) in (x * 1000).rounded() / 1000 }
        let out: [String: Any] = [
            "version": 1,
            "nodes": items.enumerated().map { [$1.key, r3(pos[$0].x), r3(pos[$0].y), r3(pos[$0].z)] as [Any] },
            "links": links,
        ]
        let data = try JSONSerialization.data(withJSONObject: out)
        try data.write(to: URL(fileURLWithPath: "DutchVocab/Resources/network.json"))
        print("wrote DutchVocab/Resources/network.json (\(data.count / 1024) KB)")

        // Meaning vectors of the same words in the same order, so the app can find a new word's
        // nearest core words with one embedding call. "NV1", count, dims (UInt32), scale (Float32), Int8s.
        let dims = 512
        let vectors = items.map { item -> [Float] in
            let v = emb[item.key] ?? [Float](repeating: 0, count: dims)
            let norm = max(1e-9, sqrt(v.reduce(0) { $0 + $1 * $1 }))
            return v.map { $0 / norm }
        }
        let maxAbs = vectors.flatMap { $0 }.map(abs).max() ?? 1
        let scale = Float(127) / maxAbs
        var bin = Data("NV1".utf8)
        withUnsafeBytes(of: UInt32(items.count).littleEndian) { bin.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(dims).littleEndian) { bin.append(contentsOf: $0) }
        withUnsafeBytes(of: scale.bitPattern.littleEndian) { bin.append(contentsOf: $0) }
        for v in vectors { bin.append(contentsOf: v.map { UInt8(bitPattern: Int8(max(-127, min(127, ($0 * scale).rounded())))) }) }
        try bin.write(to: URL(fileURLWithPath: "DutchVocab/Resources/network_vectors.bin"))
        print("wrote DutchVocab/Resources/network_vectors.bin (\(bin.count / 1024) KB)")
    }
}
