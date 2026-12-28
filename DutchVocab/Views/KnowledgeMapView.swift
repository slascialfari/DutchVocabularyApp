import SwiftData
import SwiftUI

/// M1: the Progress tab. Every card is one dot, coloured by how well it's known,
/// grouped into regions by the chosen lens. Switching lens animates the dots to their new places.
struct KnowledgeMapView: View {
    @Query(sort: \LearningItem.checkOrder) private var items: [LearningItem]
    @State private var lens: MapLens = {
        #if DEBUG
        // Simulator only: `-mapLens type` opens the map on another lens.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-mapLens"), i + 1 < args.count, let lens = MapLens(rawValue: args[i + 1]) {
            return lens
        }
        #endif
        return .level
    }()
    @State private var width: CGFloat = 0
    @State private var fromLayout: MapLayout?
    @State private var progress: Double = 1
    @State private var selected: MapRegion?
    @State private var onlyMine = ProcessInfo.processInfo.arguments.contains("-onlyMine")
    /// Simulator only: `-network` opens the Network view.
    @State private var mode: ProgressMode = ProcessInfo.processInfo.arguments.contains("-network") ? .network : .map

    @Environment(\.colorScheme) private var scheme

    enum ProgressMode: String, CaseIterable {
        case map = "Map", network = "Network"
    }

    /// The cards shown: all, or only the ones I added.
    private var shown: [LearningItem] { onlyMine ? items.filter(\.isUserAdded) : items }

    var body: some View {
        let regions = KnowledgeMap.regions(shown, lens: lens)
        let layout = MapLayout(regions: regions, width: width)
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $mode) {
                    ForEach(ProgressMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                if mode == .network {
                    NetworkView(items: items)
                } else {
                    map(regions: regions, layout: layout)
                }
            }
            .background(mode == .network ? NetworkCanvas.space : Color(.systemGroupedBackground))
            .environment(\.colorScheme, mode == .network ? .dark : scheme)
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(mode == .network ? NetworkCanvas.space : Color(.systemGroupedBackground), for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbarColorScheme(mode == .network ? .dark : nil, for: .navigationBar)
        }
    }

    private func map(regions: [MapRegion], layout: MapLayout) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    overview
                    Picker("Group by", selection: $lens) {
                        ForEach(MapLens.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Color.clear
                        .frame(height: 0)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }

                    if width > 0 {
                        DotField(from: fromLayout ?? layout, to: layout, progress: progress)
                            .frame(height: max(fromLayout?.height ?? 0, layout.height))
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { point in
                                if let id = layout.region(at: point) {
                                    selected = regions.first { $0.id == id }
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(regions.map { "\($0.title): \(Int(($0.greenShare * 100).rounded())) percent known" }
                                .joined(separator: ". "))
                    }
                    Text("Tap a region to see its words.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .onChange(of: onlyMine) { _, _ in fromLayout = nil }
            .onChange(of: lens) { old, _ in
                // Start from where the dots are now, then glide to the new regions.
                fromLayout = MapLayout(regions: KnowledgeMap.regions(shown, lens: old), width: width)
                progress = 0
                Task { @MainActor in
                    withAnimation(.easeInOut(duration: 1.0)) { progress = 1 }
                }
            }
            #if DEBUG
            .task {
                // Simulator only: `-openRegion` shows the first region's sheet.
                if ProcessInfo.processInfo.arguments.contains("-openRegion") {
                    try? await Task.sleep(for: .seconds(1))
                    selected = KnowledgeMap.regions(items, lens: lens).first
                }
            }
            #endif
            .sheet(item: $selected) { region in
                RegionSheet(region: region, items: shown)
                    .presentationDetents([.medium, .large])
            }
    }

    /// Totals and the colour legend.
    private var overview: some View {
        let states = shown.map { $0.mapState() }
        let green = states.filter(\.isGreen).count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(green)").font(.largeTitle.bold())
                Text("of \(shown.count) \(onlyMine ? "added words" : "cards") known")
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                ForEach(MapState.allCases, id: \.self) { state in
                    LegendRow(state: state, count: states.filter { $0 == state }.count)
                }
            }
            let mine = items.filter(\.isUserAdded).count
            if mine > 0 {
                Divider()
                Toggle(isOn: $onlyMine) {
                    HStack(spacing: 8) {
                        Circle().strokeBorder(Color.primary, lineWidth: 1.5).frame(width: 12, height: 12)
                        Text("Only words I added (\(mine))").font(.subheadline)
                    }
                }
                .tint(.accent)
            }
        }
        .card()
    }
}

private struct LegendRow: View {
    let state: MapState
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(state.color).frame(width: 10, height: 10)
            Text(state.label).font(.subheadline)
            Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Layout

/// Where every dot and region label goes, for one lens and screen width.
struct MapLayout {
    static let dot: CGFloat = 5
    static let pitch: CGFloat = 7
    static let headerHeight: CGFloat = 42
    static let regionGap: CGFloat = 22

    struct Label {
        let id: String
        let title: String
        let detail: String
        let origin: CGPoint
    }

    private(set) var positions: [String: CGPoint] = [:]
    /// Keys in reading order (top-left first), for the staggered animation.
    private(set) var order: [String] = []
    private(set) var states: [String: MapState] = [:]
    private(set) var mine: Set<String> = []
    private(set) var labels: [Label] = []
    private(set) var frames: [(id: String, rect: CGRect)] = []
    private(set) var height: CGFloat = 0

    init(regions: [MapRegion], width: CGFloat) {
        guard width > 0 else { return }
        let columns = max(1, Int((width + (Self.pitch - Self.dot)) / Self.pitch))
        var y: CGFloat = 0
        for region in regions {
            let known = region.dots.filter { $0.state.isGreen }.count
            labels.append(Label(
                id: region.id,
                title: region.title,
                detail: "\(known) of \(region.dots.count) known · \(Int((region.greenShare * 100).rounded()))%",
                origin: CGPoint(x: 0, y: y)))
            let top = y
            y += Self.headerHeight
            for (i, dot) in region.dots.enumerated() {
                let col = i % columns, row = i / columns
                positions[dot.key] = CGPoint(x: CGFloat(col) * Self.pitch + Self.dot / 2,
                                             y: y + CGFloat(row) * Self.pitch + Self.dot / 2)
                states[dot.key] = dot.state
                if dot.mine { mine.insert(dot.key) }
                order.append(dot.key)
            }
            let rows = (region.dots.count + columns - 1) / columns
            y += CGFloat(rows) * Self.pitch
            frames.append((region.id, CGRect(x: 0, y: top, width: width, height: y - top)))
            y += Self.regionGap
        }
        height = max(0, y - Self.regionGap)
    }

    func region(at point: CGPoint) -> String? {
        frames.first { $0.rect.insetBy(dx: 0, dy: -Self.regionGap / 2).contains(point) }?.id
    }
}

// MARK: - Drawing

/// All dots in one Canvas (thousands of separate views would be slow). Animating `progress`
/// moves each dot from its old place to its new one, slightly staggered so they flow.
private struct DotField: View, Animatable {
    let from: MapLayout
    let to: MapLayout
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let total = Double(max(to.positions.count, 1))
            var paths: [MapState: Path] = [:]
            var rings = Path()
            var index = 0.0
            for key in to.order {
                guard let end = to.positions[key] else { continue }
                let start = from.positions[key] ?? end
                let delay = 0.3 * index / total
                let t = Self.ease(min(1, max(0, (progress - delay) / 0.7)))
                let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
                let state = to.states[key] ?? .unseen
                let r = MapLayout.dot / 2
                paths[state, default: Path()].addEllipse(in: CGRect(x: point.x - r, y: point.y - r,
                                                                    width: MapLayout.dot, height: MapLayout.dot))
                if to.mine.contains(key) {
                    let ring: CGFloat = 3.05
                    rings.addEllipse(in: CGRect(x: point.x - ring, y: point.y - ring, width: ring * 2, height: ring * 2))
                }
                index += 1
            }
            for (state, path) in paths {
                context.fill(path, with: .color(state.color))
            }
            // Words I added: a thin ring around the dot.
            context.stroke(rings, with: .color(.primary), lineWidth: 0.9)

            // Labels: the old ones fade out, the new ones fade in.
            if progress < 1 {
                drawLabels(from.labels, in: &context, opacity: max(0, 1 - progress * 2))
            }
            drawLabels(to.labels, in: &context, opacity: progress < 1 ? max(0, progress * 2 - 1) : 1)
        }
    }

    private func drawLabels(_ labels: [MapLayout.Label], in context: inout GraphicsContext, opacity: Double) {
        guard opacity > 0 else { return }
        context.opacity = opacity
        for label in labels {
            context.draw(Text(label.title).font(.subheadline.weight(.semibold)),
                         at: label.origin, anchor: .topLeading)
            context.draw(Text(label.detail).font(.caption).foregroundStyle(.secondary),
                         at: CGPoint(x: label.origin.x, y: label.origin.y + 19), anchor: .topLeading)
        }
        context.opacity = 1
    }

    private static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}

extension MapState {
    var color: Color {
        switch self {
        case .solid: Color(red: 0x15 / 255, green: 0x80 / 255, blue: 0x3D / 255)
        case .known: Color(red: 0x22 / 255, green: 0xC5 / 255, blue: 0x5E / 255)
        case .likely: Color(red: 0x9B / 255, green: 0xE8 / 255, blue: 0xB4 / 255)
        case .fading: Color(red: 0xEA / 255, green: 0xB3 / 255, blue: 0x08 / 255)
        case .notKnown: Color(red: 0xDC / 255, green: 0x26 / 255, blue: 0x26 / 255)
        case .unseen: Color(.systemGray4)
        }
    }
}

// MARK: - Region detail

private struct RegionSheet: View {
    let region: MapRegion
    let items: [LearningItem]

    @Environment(\.modelContext) private var context
    /// The answer given to each card in this sheet, and its schedule before that answer
    /// (so tapping another button replaces the answer instead of adding a second one).
    @State private var given: [String: QuickAnswer] = [:]
    @State private var before: [String: ScheduleSnapshot] = [:]

    var body: some View {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        // Live state, so a card you rate here moves to its new group straight away.
        let live: [(key: String, state: MapState)] = region.dots.map { dot in
            (dot.key, byKey[dot.key]?.mapState() ?? dot.state)
        }
        let greenShare = live.isEmpty ? 0 : Double(live.filter { $0.state.isGreen }.count) / Double(live.count)
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(Int((greenShare * 100).rounded()))% known · \(region.dots.count) cards")
                            .font(.headline)
                        FlowLayout(spacing: 12, lineSpacing: 6) {
                            ForEach(MapState.allCases, id: \.self) { state in
                                let n = live.filter { $0.state == state }.count
                                if n > 0 { LegendRow(state: state, count: n) }
                            }
                        }
                    }
                } footer: {
                    Text("Rate unseen cards straight from the list: ✕ don't know · ? not sure · ✓ know it. Tap another button to change your answer.")
                }
                // What needs attention first (not seen, not known, fading…), solid words last.
                ForEach(MapState.allCases.reversed(), id: \.self) { state in
                    let keys = live.filter { $0.state == state }.map(\.key)
                    if !keys.isEmpty {
                        Section(state.label) {
                            ForEach(keys, id: \.self) { key in
                                if let item = byKey[key] { row(item, quick: state == .unseen || given[key] != nil) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(region.title)
            .navigationBarTitleDisplayMode(.inline)
            #if DEBUG
            .task {
                // -quickRateDemo: tag this group's first three unseen cards (✓, ✕, ?) to check they move groups.
                guard ProcessInfo.processInfo.arguments.contains("-quickRateDemo") else { return }
                try? await Task.sleep(for: .seconds(1.5))
                let keys = Set(region.dots.filter { $0.state == .unseen }.prefix(3).map(\.key))
                let picked = items.filter { keys.contains($0.key) }
                for (item, answer) in zip(picked, [QuickAnswer.yes, .no, .unsure]) { rate(item, answer) }
            }
            #endif
        }
    }

    private func row(_ item: LearningItem, quick: Bool) -> some View {
        HStack(spacing: 12) {
            Circle().fill(item.mapState().color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.dutch).font(.body.weight(.medium))
                Text(item.english).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            // Quick rating is only for cards never seen before; the rest are tested in lessons.
            if quick {
            HStack(spacing: 6) {
                ForEach(QuickAnswer.allCases, id: \.self) { answer in
                    let picked = given[item.key] == answer
                    Button {
                        rate(item, answer)
                    } label: {
                        Image(systemName: answer.symbol)
                            .font(.subheadline.weight(.bold))
                            .frame(width: 40, height: 40)
                            .foregroundStyle(picked ? Color(.systemBackground) : Self.tint(answer))
                            .background(picked ? Self.tint(answer) : Color(.secondarySystemBackground), in: Circle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(answer.label): \(item.dutch)")
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            }
        }
        .padding(.vertical, 2)
    }

    private func rate(_ item: LearningItem, _ answer: QuickAnswer) {
        guard given[item.key] != answer else { return }
        if let snapshot = before[item.key] {
            snapshot.restore(to: item)            // changing the answer: undo the first one
        } else {
            before[item.key] = ScheduleSnapshot(item)
        }
        withAnimation {
            item.applyQuick(answer)
            given[item.key] = answer
        }
        try? context.save()
    }

    private static func tint(_ answer: QuickAnswer) -> Color {
        switch answer {
        case .no: MapState.notKnown.color
        case .unsure: MapState.fading.color
        case .yes: MapState.known.color
        }
    }
}
