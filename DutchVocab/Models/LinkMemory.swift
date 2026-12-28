import Foundation
import SwiftData

/// N1: a link's own memory. A link gets stronger when both its words are recalled on the same day
/// (they fire together), weaker when one of them is missed, and fades when its date passes, the
/// way a card does. Links without a record yet just follow their two words.
@Model
final class LinkMemory {
    /// `LinkStrength.key(a, b)`: the two word keys, sorted.
    @Attribute(.unique) var key: String
    var intervalDays: Double
    var dueDate: Date
    var reinforcements: Int = 0
    var lastChangedAt: Date = Date.now

    init(key: String, intervalDays: Double, dueDate: Date) {
        self.key = key
        self.intervalDays = intervalDays
        self.dueDate = dueDate
    }
}

enum LinkStrength {
    /// A link reaches solid at this gap, like a mastered card.
    static let solidDays = 21.0
    /// My own links start here: growing, due again in a few days.
    static let ownStartDays = 3.0

    static func key(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }

    /// The state a link's memory gives it on its own.
    static func memoryState(interval: Double, due: Date, now: Date = .now, calendar: Calendar = .current) -> LinkState {
        if due < calendar.startOfDay(for: now) { return .fading }
        if interval >= solidDays { return .solid }
        if interval >= 1 { return .growing }
        return .new
    }

    /// What a link shows: its words' state, held back by its memory (a link can't be stronger than
    /// its weaker word, nor than its own memory).
    static func state(words: LinkState, memory: (interval: Double, due: Date)?, now: Date = .now) -> LinkState {
        guard words != .unseen, let memory else { return words }
        return max(words, memoryState(interval: memory.interval, due: memory.due, now: now))
    }

    /// Next gap after the two words fired together (positive) or one of them was missed.
    static func nextInterval(after positive: Bool, current: Double) -> Double {
        positive ? (current < 1 ? 3 : (current * 2.5).rounded()) : max(1, (current / 2).rounded())
    }

    /// A card was answered in a lesson. Got it / Kinda: every link to a word also recalled today
    /// gets stronger (once a day). No: the links of this word that have a memory get weaker.
    @MainActor
    static func record(_ answer: ReviewAnswer, for item: LearningItem, in context: ModelContext, now: Date = .now,
                       calendar: Calendar = .current) {
        var neighbours = Set<String>()
        let network = WordNetwork.shared
        if let node = network.index[item.key] {
            for l in network.linksOf[node] { neighbours.insert(network.keys[network.links[l].other(node)]) }
        }
        let key = item.key
        let own = (try? context.fetch(FetchDescriptor<NetworkLink>(predicate: #Predicate { $0.a == key || $0.b == key }))) ?? []
        for link in own { neighbours.insert(link.a == key ? link.b : link.a) }
        guard !neighbours.isEmpty else { return }

        let keys = Array(neighbours)
        let others = (try? context.fetch(FetchDescriptor<LearningItem>(predicate: #Predicate { keys.contains($0.key) }))) ?? []
        let memoryKeys = keys.map { Self.key(key, $0) }
        var memories = Dictionary(((try? context.fetch(FetchDescriptor<LinkMemory>(
            predicate: #Predicate { memoryKeys.contains($0.key) }))) ?? []).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let today = calendar.startOfDay(for: now)

        for other in others {
            let k = Self.key(key, other.key)
            if answer == .no {
                guard let memory = memories[k] else { continue }
                memory.intervalDays = nextInterval(after: false, current: memory.intervalDays)
                memory.dueDate = calendar.date(byAdding: .day, value: 1, to: today) ?? now
                memory.lastChangedAt = now
            } else {
                // Fired together: the other word was recalled today too (not missed).
                guard let last = other.lastReviewedAt, last >= today, other.intervalDays >= 1 else { continue }
                let memory = memories[k] ?? {
                    let m = LinkMemory(key: k, intervalDays: 0, dueDate: now)
                    context.insert(m)
                    memories[k] = m
                    return m
                }()
                guard memory.reinforcements == 0 || memory.lastChangedAt < today else { continue }
                memory.intervalDays = nextInterval(after: true, current: memory.intervalDays)
                memory.dueDate = calendar.date(byAdding: .day, value: Int(memory.intervalDays), to: today) ?? now
                memory.reinforcements += 1
                memory.lastChangedAt = now
            }
        }
        try? context.save()
    }

    /// A link I made myself starts growing.
    @MainActor
    static func startOwn(_ a: String, _ b: String, in context: ModelContext, now: Date = .now) {
        let k = key(a, b)
        let existing = try? context.fetch(FetchDescriptor<LinkMemory>(predicate: #Predicate { $0.key == k })).first
        let memory = existing ?? { let m = LinkMemory(key: k, intervalDays: 0, dueDate: now); context.insert(m); return m }()
        memory.intervalDays = max(memory.intervalDays, ownStartDays)
        memory.dueDate = Calendar.current.date(byAdding: .day, value: Int(ownStartDays), to: now) ?? now
        memory.lastChangedAt = now
    }
}
