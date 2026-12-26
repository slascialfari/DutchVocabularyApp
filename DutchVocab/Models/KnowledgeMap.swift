import Foundation

/// How well a card is known right now, as one colour on the progress map (M1).
/// Ordered from best to worst, which is also the order of dots inside a group.
enum MapState: Int, CaseIterable, Comparable {
    /// Mastered: a gap of 60+ days, still inside it.
    case solid
    /// Known and confirmed by a spot check, inside its gap.
    case known
    /// Probably known, not proven yet: marked known in Check but never tested,
    /// or a learning card inside its gap after Kinda / Got it.
    case likely
    /// Was known or practised, but past its due date and not re-tested.
    case fading
    /// Learning: never practised yet, or answered No last time.
    case notKnown
    /// Not checked or practised yet.
    case unseen

    static func < (a: MapState, b: MapState) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .solid: "Solid"
        case .known: "Known"
        case .likely: "Not proven yet"
        case .fading: "Fading"
        case .notKnown: "Not known"
        case .unseen: "Not seen"
        }
    }

    /// Counts towards "known" in summaries.
    var isGreen: Bool { self == .solid || self == .known || self == .likely }
}

extension LearningItem {
    func mapState(now: Date = .now, calendar: Calendar = .current) -> MapState {
        let startOfToday = calendar.startOfDay(for: now)
        let overdue = (dueDate.map { $0 < startOfToday }) ?? false
        switch status {
        case .unseen:
            return .unseen
        case .learning:
            // Never practised, or the last answer was No (gap reset to 0).
            if !hasBeenReviewed || intervalDays < 1 { return .notKnown }
            return overdue ? .fading : .likely
        case .known:
            if overdue { return .fading }
            return firstReviewedAt == nil ? .likely : .known
        case .mastered:
            return overdue ? .fading : .solid
        }
    }
}

/// A way of grouping the dots into regions.
enum MapLens: String, CaseIterable, Identifiable {
    case level, type, frequency

    var id: String { rawValue }

    var title: String {
        switch self {
        case .level: "Level"
        case .type: "Type"
        case .frequency: "Frequency"
        }
    }

    /// Region for an item: a sort position and a label.
    func region(for item: LearningItem) -> (order: Int, title: String) {
        switch self {
        case .level:
            switch item.cefr {
            case "A1": return (0, "A1 · Beginner")
            case "A2": return (1, "A2 · Elementary")
            case "B1": return (2, "B1 · Intermediate")
            case "B2", "C1", "C2": return (3, "B2+ · Upper intermediate")
            default: return (4, "Level not known yet")
            }
        case .type:
            switch item.kind {
            case .word: return (0, "Words")
            case .expression: return (1, "Expressions")
            case .separableVerb: return (2, "Separable verbs")
            case .particle: return (3, "Particles")
            }
        case .frequency:
            switch item.frequencyRank {
            case ..<101: return (0, "Top 100 · in almost every sentence")
            case ..<501: return (1, "100–500 · everyday basics")
            case ..<1_501: return (2, "500–1,500 · common")
            case ..<5_001: return (3, "1,500–5,000 · everyday topics")
            case ..<20_001: return (4, "5,000–20,000 · less common")
            default: return (5, "20,000+ · rare")
            }
        }
    }
}

/// One region of the map: its cards ordered best-known first, so each region reads
/// like a bar of what's done and what's missing.
struct MapRegion: Identifiable, Equatable {
    struct Dot: Equatable {
        let key: String
        let state: MapState
        /// Added by the learner (drawn with a ring).
        var mine: Bool = false
    }

    let id: String
    let title: String
    let dots: [Dot]

    func count(_ state: MapState) -> Int { dots.filter { $0.state == state }.count }
    var greenShare: Double { dots.isEmpty ? 0 : Double(dots.filter { $0.state.isGreen }.count) / Double(dots.count) }
}

enum KnowledgeMap {
    static func regions(_ items: [LearningItem], lens: MapLens, now: Date = .now, calendar: Calendar = .current) -> [MapRegion] {
        let grouped = Dictionary(grouping: items) { lens.region(for: $0).order }
        return grouped.keys.sorted().compactMap { order in
            guard let members = grouped[order], let first = members.first else { return nil }
            let dots = members
                .map { (item: $0, state: $0.mapState(now: now, calendar: calendar)) }
                .sorted { ($0.state, $0.item.checkOrder) < ($1.state, $1.item.checkOrder) }
                .map { MapRegion.Dot(key: $0.item.key, state: $0.state, mine: $0.item.isUserAdded) }
            return MapRegion(id: "\(lens.rawValue)-\(order)", title: lens.region(for: first).title, dots: dots)
        }
    }
}

extension LearningItem {
    /// What a lesson card is testing, in the map's colours (shown as a chip on the card).
    func lessonTag(now: Date = .now, calendar: Calendar = .current) -> (state: MapState, text: String) {
        let state = mapState(now: now, calendar: calendar)
        if isSpotCheck {
            switch state {
            case .solid: return (state, "Spot check · solid")
            case .known: return (state, "Spot check · known")
            case .fading: return (state, "Spot check · fading")
            default: return (.likely, "Spot check · not proven yet")
            }
        }
        if !hasBeenReviewed { return (.notKnown, "New word") }
        if intervalDays < 1 { return (.notKnown, "Missed last time") }
        if state == .fading { return (.fading, "Fading") }
        return (.likely, "Learning")
    }
}
