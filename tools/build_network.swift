// Builds DutchVocab/Resources/network.json: links between the core cards and a fixed 3D layout.
//
// The word network (N0) ships with the app, so every card has its neighbours and a place
// from day one; the learner's progress only decides how bright each word and link is.
//
// Steps (each cached in data/seed/network/, so a rerun only pays for what's missing):
//   1. Embeddings of "item — meaning" (OpenAI text-embedding-3-small, 512 dims).
//   2. Labels per card (v2): word type, feeling (positive / neutral / negative), the scale an
//      adjective sits on and its end of it (hoog: height, high end), meaning group.
//   3. Candidates per card: 16 nearest in meaning, up to 8 by spelling (compounds, separable
//      verbs, the word inside an expression), and the 6 nearest describing words, verbs and expressions.
//   4. The model builds each card's word field from its candidates: Describe with it (similar or
//      opposite), Actions with it, Phrases with it, each with a short reason. Words on the same
//      scale are linked to each other too.
//   5. A force layout in 3D (deterministic), scaled to a unit sphere.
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

func candidates(_ items: [Item], _ emb: [String: [Float]], meaning: Int = 16, spelling: Int = 8) -> [[Int]] {
    let n = items.count
    var vecs = items.map { item -> [Float] in
        let v = emb[item.key]!
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return v.map { $0 / norm }
    }
    var result = [[Int]](repeating: [], count: n)
    // Meaning: the nearest by cosine.
    vecs.withUnsafeMutableBufferPointer { vb in
        for i in 0..<n {
            var best: [(Float, Int)] = []
            let a = vb[i]
            for j in 0..<n where j != i {
                let b = vb[j]
                var s: Float = 0
                for k in 0..<a.count { s += a[k] * b[k] }
                if best.count < meaning { best.append((s, j)); best.sort { $0.0 > $1.0 } }
                else if s > best[meaning - 1].0 { best[meaning - 1] = (s, j); best.sort { $0.0 > $1.0 } }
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
        for (_, j) in found.sorted(by: { $0.0 > $1.0 }).prefix(spelling) where !result[i].contains(j) { result[i].append(j) }
    }
    return result
}

// MARK: - 0. Field words

/// Basic words outside the 600 core words that word fields need (kort next to lang, hoog, warm,
/// de fiets), picked by the model from the frequency list just past the core. Shipped as unseen cards.
struct FieldWord: Codable { let dutch: String, english: String, cefr: String, partners: [String] }

let fieldWordPrompt = """
A Dutch learner (English speaker, about A2) has a word list. Below are word forms from a frequency \
list that are NOT in it. Pick the forms that are the dictionary form of a basic A1-A2 word a learner \
needs, and that fit next to list words: an opposite or scale partner of a list adjective (kort for \
lang, laag for hoog, koud for warm), a common adjective for describing people or things, a common \
everyday verb, or a common everyday noun (de fiets, de jas).
Skip inflected forms (gingen, mooie, huizen), names, abbreviations, numbers, function words, words \
mainly used in news or politics, and anything already in the list in another form.
For each pick: dutch = the dictionary form exactly as in the input when it already is one, nouns \
with de or het; english = 1-4 words; cefr = A1 or A2; partners = 1-3 list words it goes with.
"""

let fieldWordSchema: [String: Any] = [
    "type": "object", "additionalProperties": false, "required": ["items"],
    "properties": ["items": [
        "type": "array",
        "items": [
            "type": "object", "additionalProperties": false, "required": ["form", "dutch", "english", "cefr", "partners"],
            "properties": [
                "form": ["type": "string"], "dutch": ["type": "string"], "english": ["type": "string"],
                "cefr": ["type": "string", "enum": ["A1", "A2"]],
                "partners": ["type": "array", "items": ["type": "string"]],
            ],
        ],
    ]],
]

func fieldWords(core: [Item], key: String, limit: Int = 400) async throws -> [(form: String, rank: Int, word: FieldWord)] {
    let forms = try String(contentsOfFile: "DutchVocab/Resources/wordfreq_nl.txt", encoding: .utf8)
        .split(separator: "\n").map(String.init)
    let coreBare = Set(core.map { bare($0.dutch) })
    let rank = Dictionary(forms.enumerated().map { ($1, $0 + 1) }, uniquingKeysWith: { a, _ in a })
    let pool = forms.prefix(4000).filter { f in
        f.count >= 3 && f.allSatisfy(\.isLetter) && !coreBare.contains(f)
    }
    var cache = readCache("fieldwords.json", as: [String: FieldWord].self) ?? [:]
    let asked = Set(readCache("fieldwords_asked.json", as: [String].self) ?? [])
    let todo = pool.indices.filter { !asked.contains(pool[$0]) }
    let singles = core.filter { !$0.dutch.contains(" ") || $0.dutch.hasPrefix("de ") || $0.dutch.hasPrefix("het ") }
    let header = "List words: " + singles.map(\.dutch).joined(separator: ", ") + "\nForms:\n"
    var newlyAsked = asked
    try await batched("fieldwords", todo, size: 250, system: fieldWordPrompt, schema: fieldWordSchema, key: key, cache: &cache,
                      user: { batch in header + batch.map { pool[$0] }.joined(separator: "\n") },
                      rows: { content in
                          struct Row: Decodable { let form: String, dutch: String, english: String, cefr: String, partners: [String] }
                          struct Out: Decodable { let items: [Row] }
                          return try JSONDecoder().decode(Out.self, from: Data(content.utf8)).items.map {
                              ($0.form, FieldWord(dutch: $0.dutch, english: $0.english, cefr: $0.cefr, partners: $0.partners))
                          }
                      })
    for i in todo { newlyAsked.insert(pool[i]) }
    try writeCache("fieldwords_asked.json", Array(newlyAsked))
    // One card per dictionary form, not already a core card, most frequent first. Every adjective
    // and verb is kept (the fields need them); nouns fill the rest of the limit.
    let coreKeys = Set(core.map(\.key))
    var seen = Set<String>()
    let all = cache.compactMap { form, word -> (form: String, rank: Int, word: FieldWord)? in
        guard let r = rank[form] else { return nil }
        return (form, r, word)
    }
    .sorted { $0.rank < $1.rank }
    .filter { w in
        let k = w.word.dutch.lowercased()
        return !coreKeys.contains(k) && !coreBare.contains(bare(w.word.dutch)) && seen.insert(k).inserted
    }
    func isNoun(_ w: FieldWord) -> Bool { w.dutch.hasPrefix("de ") || w.dutch.hasPrefix("het ") }
    let others = all.filter { !isNoun($0.word) }
    let nouns = all.filter { isNoun($0.word) }.prefix(max(0, limit - others.count))
    return (others + nouns).sorted { $0.rank < $1.rank }
}

// MARK: - 2. Labels

struct Label: Codable { let key: String, type: String, polarity: Int, scale: String, pole: Int, theme: String }

/// Scales adjectives (and some adverbs) sit on; the "more" end is pole 1.
let scales = [
    "size", "height", "length", "width", "weight", "age", "newness", "temperature", "speed",
    "distance", "duration", "earliness", "amount", "frequency", "brightness", "loudness",
    "hardness", "difficulty", "price", "quality", "taste", "looks", "mood", "health",
    "cleanliness", "wetness", "fullness", "strength", "busyness", "safety", "kindness",
    "cleverness", "importance", "closeness",
]

func themes() throws -> [String] {
    let source = try String(contentsOfFile: "DutchVocab/Models/Themes.swift", encoding: .utf8)
    let body = source[source.range(of: "static let all = [")!.upperBound...]
    let list = body[..<body.range(of: "]")!.lowerBound]
    return list.split(separator: "\"").enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
}

let labelPrompt = """
Label Dutch words and expressions for a learner's word network. For each input item give:
type: adjective, adverb, verb, noun, pronoun, preposition, conjunction, number, interjection, \
expression or other. A separable verb is a verb; a multi-word phrase is an expression.
polarity: the feeling it carries for a speaker: 1 positive (mooi, blij, gezellig, bedankt), \
-1 negative (lelijk, ziek, ruzie, helaas), 0 neutral. Most words are neutral (de tafel, lopen, morgen).
scale: only for an adjective or adverb that sits on a scale with an opposite (groot / klein: size; \
hoog / laag: height; vroeg / laat: earliness), one of the given scales; otherwise "".
pole: on that scale, 1 for the "more" end (groot, hoog, warm, snel, duur, mooi), -1 for the \
"less" end (klein, laag, koud, langzaam, goedkoop, lelijk), 0 in between (middelgroot, lauw) or no scale.
theme: the meaning group it belongs to most naturally, from the given list.
key: copy the input key exactly.
"""

func labelSchema(_ themes: [String]) -> [String: Any] { [
    "type": "object", "additionalProperties": false, "required": ["items"],
    "properties": ["items": [
        "type": "array",
        "items": [
            "type": "object", "additionalProperties": false,
            "required": ["key", "type", "polarity", "scale", "pole", "theme"],
            "properties": [
                "key": ["type": "string"],
                "type": ["type": "string", "enum": ["adjective", "adverb", "verb", "noun", "pronoun", "preposition",
                                                     "conjunction", "number", "interjection", "expression", "other"]],
                "polarity": ["type": "integer", "enum": [-1, 0, 1]],
                "scale": ["type": "string", "enum": [""] + scales],
                "pole": ["type": "integer", "enum": [-1, 0, 1]],
                "theme": ["type": "string", "enum": themes],
            ],
        ],
    ]],
] }

/// Runs one structured call per batch, eight at a time, caching each answer under its keys.
func batched<Row: Codable>(_ name: String, _ todo: [Int], size: Int, system: String, schema: [String: Any],
                           key: String, cache: inout [String: Row],
                           user: @escaping ([Int]) -> String, rows: @escaping (String) throws -> [(String, Row)]) async throws {
    let batches = stride(from: 0, to: todo.count, by: size).map { Array(todo[$0..<min($0 + size, todo.count)]) }
    print("\(name): \(todo.count) cards in \(batches.count) calls")
    var done = 0, next = 0
    var local = cache
    try await withThrowingTaskGroup(of: [(String, Row)].self) { group in
        func launch() {
            guard next < batches.count else { return }
            let text = user(batches[next]); next += 1
            group.addTask {
                let json = try await post("chat/completions", [
                    "model": "gpt-5.5", "reasoning_effort": "low",
                    "messages": [["role": "system", "content": system], ["role": "user", "content": text]],
                    "response_format": ["type": "json_schema", "json_schema": ["name": name, "strict": true, "schema": schema]],
                ], key: key)
                let content = ((json["choices"] as! [[String: Any]])[0]["message"] as! [String: Any])["content"] as! String
                return try rows(content)
            }
        }
        for _ in 0..<8 { launch() }
        while let result = try await group.next() {
            for (k, v) in result { local[k] = v }
            done += 1
            try writeCache("\(name).json", local)
            if done % 10 == 0 || done == batches.count { print("\(name): call \(done) of \(batches.count)") }
            launch()
        }
    }
    cache = local
}

func labels(_ items: [Item], key: String) async throws -> [String: Label] {
    var cache = readCache("labels.json", as: [String: Label].self) ?? [:]
    let todo = items.indices.filter { cache[items[$0].key] == nil }
    let themeList = try themes()
    let header = "Scales: " + scales.joined(separator: ", ") + "\nThemes: " + themeList.joined(separator: " | ") + "\n"
    try await batched("labels", todo, size: 40, system: labelPrompt, schema: labelSchema(themeList), key: key, cache: &cache,
                      user: { batch in
                          header + batch.map { i in
                              String(decoding: try! JSONSerialization.data(withJSONObject: [
                                  "key": items[i].key, "item": items[i].dutch, "meaning": items[i].english, "kind": items[i].kind]),
                                  as: UTF8.self)
                          }.joined(separator: "\n")
                      },
                      rows: { content in
                          struct Out: Decodable { let items: [Label] }
                          return try JSONDecoder().decode(Out.self, from: Data(content.utf8)).items.map { ($0.key, $0) }
                      })
    return cache
}

// MARK: - 3. Candidates by type

/// The nearest words in meaning of one type each: describing words (adjectives, adverbs),
/// verbs and expressions, so every card has something to choose from in each group.
func typedCandidates(_ items: [Item], _ emb: [String: [Float]], _ labels: [String: Label], per: Int = 6) -> [[Int]] {
    let vecs = items.map { item -> [Float] in
        let v = emb[item.key]!
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return v.map { $0 / norm }
    }
    func group(_ i: Int) -> Int? {
        switch labels[items[i].key]?.type {
        case "adjective", "adverb": 0
        case "verb": 1
        case "expression": 2
        default: nil
        }
    }
    let groups = items.indices.map(group)
    var result = [[Int]](repeating: [], count: items.count)
    for i in items.indices {
        var best: [[(Float, Int)]] = [[], [], []]
        let a = vecs[i]
        for j in items.indices where j != i {
            guard let g = groups[j] else { continue }
            var s: Float = 0
            let b = vecs[j]
            for k in 0..<a.count { s += a[k] * b[k] }
            if best[g].count < per { best[g].append((s, j)); best[g].sort { $0.0 > $1.0 } }
            else if s > best[g][per - 1].0 { best[g][per - 1] = (s, j); best[g].sort { $0.0 > $1.0 } }
        }
        result[i] = best.flatMap { $0.map(\.1) }
    }
    return result
}

// MARK: - 4. Word fields chosen by the model

struct Pick: Codable { let to: String, kind: String, reason: String }
struct Field: Codable { let key: String, describe: [Pick], actions: [Pick], phrases: [Pick] }

let fieldPrompt = """
You build word fields for a Dutch learner (English speaker, about A2, lives in the Netherlands), \
so that each item shows what they can use with it. For each input item choose, from ITS \
candidates and the shared describing words and verbs, the ones that truly belong in each group \
(an empty group is fine; at most 5 each):
describe: words that do the same describing job or describe it. For an adjective or adverb: \
others about the same quality or on the same scale, including its opposite (hoog: laag, lang, \
groot, klein). For a noun: adjectives that commonly describe it (het huis: groot, oud, mooi). For a \
verb: words saying how it is done (lopen: snel, langzaam). For an expression: expressions or words \
that mean nearly the same or the opposite. kind: similar or opposite. Never intensifiers or \
function words (niet, erg, heel, echt, bijna, even, wel) unless they truly mean the same.
actions: verbs or verb expressions used in the same everyday situations (hoog: klimmen, vallen; \
de fiets: fietsen, op slot zetten). kind: action.
phrases: expressions, compounds, separable verbs or fixed combinations that contain the item or \
that it is said in (lang: lang geleden, al lang, hoe lang). kind: phrase.
Prefer the links a learner would actually use; skip weak or generic ones.
reason: at most 8 English words, may quote a short Dutch phrase.
Copy keys exactly: the item's key, and each candidate's key in "to".
"""

let fieldSchema: [String: Any] = {
    func picks(_ kinds: [String]) -> [String: Any] { [
        "type": "array", "items": [
            "type": "object", "additionalProperties": false, "required": ["to", "kind", "reason"],
            "properties": ["to": ["type": "string"], "kind": ["type": "string", "enum": kinds], "reason": ["type": "string"]],
        ],
    ] }
    return [
        "type": "object", "additionalProperties": false, "required": ["items"],
        "properties": ["items": [
            "type": "array",
            "items": [
                "type": "object", "additionalProperties": false, "required": ["key", "describe", "actions", "phrases"],
                "properties": [
                    "key": ["type": "string"],
                    "describe": picks(["similar", "opposite"]),
                    "actions": picks(["action"]),
                    "phrases": picks(["phrase"]),
                ],
            ],
        ]],
    ]
}()

/// Single describing words and verbs, offered to every item (a noun's adjectives are rarely
/// close to it in meaning, so they wouldn't be among its own candidates).
func sharedLists(_ items: [Item], _ labels: [String: Label]) -> (describing: [String], verbs: [String]) {
    let singles = items.filter { !$0.key.contains(" ") }
    return (singles.filter { ["adjective", "adverb"].contains(labels[$0.key]?.type ?? "") }.map(\.key),
            singles.filter { labels[$0.key]?.type == "verb" }.map(\.key))
}

func fields(_ items: [Item], _ cands: [[Int]], shared: (describing: [String], verbs: [String]), key: String,
            only: [Int]? = nil, cacheName: String = "fields") async throws -> [String: Field] {
    var cache = readCache("\(cacheName).json", as: [String: Field].self) ?? [:]
    let todo = (only ?? Array(items.indices)).filter { cache[items[$0].key] == nil }
    let header = "Describing words any item may use: " + shared.describing.joined(separator: ", ")
        + "\nVerbs any item may use: " + shared.verbs.joined(separator: ", ") + "\nItems:\n"
    try await batched(cacheName, todo, size: 12, system: fieldPrompt, schema: fieldSchema, key: key, cache: &cache,
                      user: { batch in
                          header + batch.map { i -> String in
                              let c = cands[i].map { ["key": items[$0].key, "meaning": items[$0].english] }
                              let row: [String: Any] = ["key": items[i].key, "meaning": items[i].english, "candidates": c]
                              return String(decoding: try! JSONSerialization.data(withJSONObject: row), as: UTF8.self)
                          }.joined(separator: "\n")
                      },
                      rows: { content in
                          struct Out: Decodable { let items: [Field] }
                          return try JSONDecoder().decode(Out.self, from: Data(content.utf8)).items.map { ($0.key, $0) }
                      })
    return cache
}

// MARK: - 5. Layout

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
        let core = try loadItems()
        print("cards: \(core.count)")
        let key = try apiKey()
        let extra = try await fieldWords(core: core, key: key)
        print("field words: \(extra.count)")
        let items = core + extra.map { Item(key: $0.word.dutch.lowercased(), dutch: $0.word.dutch, english: $0.word.english, kind: "word") }
        let emb = try await embeddings(items, key: key)
        let labelled = try await labels(items, key: key)
        let shared = sharedLists(items, labelled)
        let near = candidates(items, emb)
        let typed = typedCandidates(items, emb, labelled)
        let cands = items.indices.map { i in
            var seen = Set<Int>()
            return (near[i] + typed[i]).filter { seen.insert($0).inserted }
        }
        let sharedKeys = Set(shared.describing + shared.verbs)

        // SAMPLE="lang,het huis": build only those word fields, print them and stop (a quality check).
        if let sample = ProcessInfo.processInfo.environment["SAMPLE"] {
            let keys = Set(sample.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            let picked = items.indices.filter { keys.contains(items[$0].key) }
            try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent("sample.json"))
            let fieldsOut = try await fields(items, cands, shared: shared, key: key, only: picked, cacheName: "sample")
            for i in picked {
                let k = items[i].key, l = labelled[k]
                print("\n== \(k)  [\(l?.type ?? "?"), feeling \(l?.polarity ?? 0), scale \(l?.scale ?? "") \(l?.pole ?? 0), \(l?.theme ?? "")]")
                if let f = fieldsOut[k] {
                    print("  describe:", f.describe.map { "\($0.to) (\($0.kind))" }.joined(separator: ", "))
                    print("  actions: ", f.actions.map(\.to).joined(separator: ", "))
                    print("  phrases: ", f.phrases.map(\.to).joined(separator: ", "))
                }
            }
            print("\nfield words:", extra.prefix(60).map { $0.word.dutch }.joined(separator: ", "))
            print("shared: \(shared.describing.count) describing, \(shared.verbs.count) verbs; on a scale: \(labelled.values.filter { !$0.scale.isEmpty }.count)")
            return
        }
        let chosen = try await fields(items, cands, shared: shared, key: key)

        let index = Dictionary(items.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        var pairs = Set<String>(), degree = [Int](repeating: 0, count: items.count)
        var incoming = [Int](repeating: 0, count: items.count)
        var links: [[String]] = [], edges: [(Int, Int)] = []
        // A card's own field always fits (up to 15 picks); other cards may add at most 12 links to it,
        // so a popular word (groot, hoog) keeps its own field instead of filling up with nouns.
        let maxDegree = 24, maxIncoming = 12
        func add(_ i: Int, _ j: Int, _ kind: String, _ reason: String, own: Bool = false) {
            let id = i < j ? "\(i)|\(j)" : "\(j)|\(i)"
            guard i != j, !pairs.contains(id) else { return }
            if !own { guard degree[i] < maxDegree, degree[j] < maxDegree else { return } }
            pairs.insert(id); degree[i] += 1; degree[j] += 1
            links.append([items[i].key, items[j].key, kind, String(reason.prefix(80))]); edges.append((i, j))
        }
        var dropped = 0
        struct Proposal { let i: Int; let j: Int; let kind: String; let reason: String; let position: Int }
        var proposals: [Proposal] = []
        var proposed = Set<String>()
        for (i, item) in items.enumerated() {
            let allowed = Set(cands[i].map { items[$0].key }).union(sharedKeys)
            guard let field = chosen[item.key] else { continue }
            for list in [field.describe, field.actions, field.phrases] {
                for (p, pick) in list.prefix(5).enumerated() {
                    guard allowed.contains(pick.to), let j = index[pick.to], j != i else { dropped += 1; continue }
                    proposals.append(Proposal(i: i, j: j, kind: pick.kind, reason: pick.reason, position: p))
                    proposed.insert("\(i)>\(j)")
                }
            }
        }
        // The pair's type from both sides: a verb makes it an action; otherwise any side's action or
        // phrase wins over describe; opposite only between describing words.
        var kindsFor: [String: Set<String>] = [:]
        for pr in proposals { kindsFor[pr.i < pr.j ? "\(pr.i)|\(pr.j)" : "\(pr.j)|\(pr.i)", default: []].insert(pr.kind) }
        func type(_ i: Int) -> String { labelled[items[i].key]?.type ?? "other" }
        func pairKind(_ i: Int, _ j: Int) -> String {
            let ks = kindsFor[i < j ? "\(i)|\(j)" : "\(j)|\(i)"] ?? []
            if type(i) == "verb" || type(j) == "verb" || ks.contains("action") { return "action" }
            if ks.contains("phrase") { return "phrase" }
            let describing: Set<String> = ["adjective", "adverb", "expression"]
            if ks.contains("opposite"), describing.contains(type(i)), describing.contains(type(j)) { return "opposite" }
            return "similar"
        }
        // 1. Links both cards chose. 2. Every card's own picks, best first, round by round.
        for pr in proposals where proposed.contains("\(pr.j)>\(pr.i)") { add(pr.i, pr.j, pairKind(pr.i, pr.j), pr.reason, own: true) }
        // Within a round, the words met most often in Dutch go first, so het huis and de fiets
        // get their describing words before rarer cards fill up groot or veilig.
        let freqForms = try String(contentsOfFile: "DutchVocab/Resources/wordfreq_nl.txt", encoding: .utf8)
            .split(whereSeparator: \.isNewline).map { String($0.split(separator: " ").first ?? "") }
        let freq = Dictionary(freqForms.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let common = items.map { item -> Int in
            var w = item.key
            for a in ["de ", "het "] where w.hasPrefix(a) { w.removeFirst(a.count) }
            return w.contains(" ") ? Int.max : (freq[w] ?? Int.max - 1)
        }
        let rounds = Dictionary(grouping: proposals, by: \.position).sorted { $0.key < $1.key }.map(\.value)
        for round in rounds {
        for pr in round.sorted(by: { common[$0.i] < common[$1.i] }) {
            let id = pr.i < pr.j ? "\(pr.i)|\(pr.j)" : "\(pr.j)|\(pr.i)"
            guard !pairs.contains(id), incoming[pr.j] < maxIncoming || proposed.contains("\(pr.j)>\(pr.i)") else { continue }
            add(pr.i, pr.j, pairKind(pr.i, pr.j), pr.reason, own: true)
            if pairs.contains(id) { incoming[pr.j] += 1 }
        }
        }
        // Words on the same scale know each other: each to its two nearest in meaning on that scale.
        let unit = items.map { item -> [Float] in
            let v = emb[item.key]!
            let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
            return v.map { $0 / norm }
        }
        var onScale: [String: [Int]] = [:]
        for (i, item) in items.enumerated() {
            if let l = labelled[item.key], !l.scale.isEmpty, l.type == "adjective" || l.type == "adverb" { onScale[l.scale, default: []].append(i) }
        }
        var scaleLinks = 0
        for (scale, members) in onScale where members.count > 1 {
            for i in members {
                let nearest = members.filter { $0 != i }.sorted { a, b in
                    zip(unit[i], unit[a]).reduce(0) { $0 + $1.0 * $1.1 } > zip(unit[i], unit[b]).reduce(0) { $0 + $1.0 * $1.1 }
                }
                for j in nearest.prefix(2) {
                    let pi = labelled[items[i].key]!.pole, pj = labelled[items[j].key]!.pole
                    let before = links.count
                    if pi * pj < 0 {
                        add(i, j, "opposite", "opposite ends of \(scale)")
                    } else {
                        add(i, j, "similar", "both about \(scale)")
                    }
                    scaleLinks += links.count - before
                }
            }
        }
        // Every card gets at least one link: its nearest neighbour in meaning.
        for i in items.indices where degree[i] == 0 { if let j = near[i].first { add(i, j, "similar", "close in meaning") } }
        print("links: \(links.count) (\(scaleLinks) from scales; dropped \(dropped) not among candidates)")

        let pos = layout(n: items.count, edges: edges)
        let r3 = { (x: Double) in (x * 1000).rounded() / 1000 }
        let out: [String: Any] = [
            "version": 2,
            // key, x, y, z, type, polarity, scale, pole, theme
            "nodes": items.enumerated().map { i, item -> [Any] in
                let l = labelled[item.key]
                return [item.key, r3(pos[i].x), r3(pos[i].y), r3(pos[i].z),
                        l?.type ?? "other", l?.polarity ?? 0, l?.scale ?? "", l?.pole ?? 0, l?.theme ?? ""]
            },
            "links": links,
        ]
        let data = try JSONSerialization.data(withJSONObject: out)
        try data.write(to: URL(fileURLWithPath: "DutchVocab/Resources/network.json"))
        print("wrote DutchVocab/Resources/network.json (\(data.count / 1024) KB)")

        // The field words as cards for the app: imported once as unseen words.
        let fieldOut = extra.map { ["dutch": $0.word.dutch, "english": $0.word.english, "cefr": $0.word.cefr, "rank": $0.rank] as [String: Any] }
        let fieldData = try JSONSerialization.data(withJSONObject: ["version": 1, "words": fieldOut], options: [.prettyPrinted, .sortedKeys])
        try fieldData.write(to: URL(fileURLWithPath: "DutchVocab/Resources/field_words.json"))
        print("wrote DutchVocab/Resources/field_words.json (\(extra.count) words)")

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
