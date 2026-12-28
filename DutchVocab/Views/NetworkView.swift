import SwiftData
import SwiftUI

/// N3: the Progress tab's Network view. Every word I've seen sits in a 3D web, coloured like the map;
/// links take the strength of their weaker word. Grey words next to mine (the frontier) wait to be lit.
/// Tapping a word focuses it: its links and the paths to it from words I know stay sharp, the rest
/// of the network moves away and blurs.
struct NetworkView: View {
    let items: [LearningItem]
    /// Open focused on this word (from a lesson card).
    var startKey: String? = nil

    @Environment(\.modelContext) private var context
    @State private var showAll = ProcessInfo.processInfo.arguments.contains("-networkAll")
    @State private var selected: Int?
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var pulse: (node: Int, id: Int)?
    @State private var showLinks = false
    @State private var given: [String: QuickAnswer] = [:]
    @State private var before: [String: ScheduleSnapshot] = [:]

    private let network = WordNetwork.shared

    var body: some View {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let states = network.keys.map { byKey[$0]?.mapState() ?? .unseen }
        let visible = network.visible(states: states, all: showAll)
        let scene = NetworkScene(
            network: network, states: states, visible: visible,
            labels: network.keys.map { byKey[$0]?.dutch ?? $0 })
        let focus = selected.map { network.focus(on: $0, states: states) }

        VStack(spacing: 0) {
            header(states: states, visible: visible, focused: selected != nil)
            ZStack(alignment: .bottom) {
                NetworkCanvas(scene: scene, focus: focus, pulse: pulse) { node in
                    searching = false
                    withAnimation(.snappy) { selected = node }
                }

                if let node = selected, let item = byKey[network.keys[node]], let focus {
                    card(node: node, item: item, focus: focus, scene: scene, byKey: byKey)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if query.isEmpty {
                    legend
                }

                if !query.isEmpty {
                    results(scene: scene, byKey: byKey)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .background(NetworkCanvas.space)
        .environment(\.colorScheme, .dark)
        .task {
            if let startKey, let node = network.index[startKey] {
                try? await Task.sleep(for: .seconds(0.35))
                select(node)
            }
            #if DEBUG
            // Simulator only: `-networkSelect KEY` focuses that word; `-networkRateDemo` then rates it ✓;
            // `-networkSearch TEXT` types a search.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-networkSearch"), i + 1 < args.count { query = args[i + 1] }
            if let i = args.firstIndex(of: "-networkSelect"), i + 1 < args.count, let node = network.index[args[i + 1]] {
                try? await Task.sleep(for: .seconds(0.6))
                select(node)
                if args.contains("-networkRateDemo"), let item = byKey[network.keys[node]] {
                    try? await Task.sleep(for: .seconds(1.6))
                    rate(item, node: node, .yes)
                }
            }
            #endif
        }
    }

    // MARK: Header, search and legend

    private func header(states: [MapState], visible: [Bool], focused: Bool) -> some View {
        let seen = states.filter { $0 != .unseen }.count
        let solid = network.links.filter { LinkState(states[$0.a], states[$0.b]) == .solid }.count
        return VStack(alignment: .leading, spacing: 10) {
            if !focused {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(seen)").font(.title3.bold())
                Text("words").foregroundStyle(.secondary)
                Text("\(solid)").font(.title3.bold()).padding(.leading, 8)
                Text("solid links").foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation { showAll.toggle() }
                } label: {
                    Label(showAll ? "All grey" : "Grey nearby", systemImage: showAll ? "circle.grid.3x3.fill" : "circle.grid.3x3")
                        .lineLimit(1)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows every grey word, or only the ones next to mine")
            }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find a word", text: $query)
                    .focused($searching)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func results(scene: NetworkScene, byKey: [String: LearningItem]) -> some View {
        let glosses = network.keys.map { byKey[$0]?.english ?? "" }
        let found = network.search(query, labels: scene.labels, glosses: glosses)
        return VStack(alignment: .leading, spacing: 0) {
            if found.isEmpty {
                Text("No word in the network matches “\(query)”.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(14)
            }
            ForEach(found, id: \.self) { node in
                Button {
                    query = ""
                    searching = false
                    select(node)
                } label: {
                    HStack(spacing: 10) {
                        Circle().fill(NetworkDrawing.color(scene.states[node])).frame(width: 9, height: 9)
                        Text(scene.labels[node]).font(.body.weight(.medium))
                        Text(glosses[node]).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if node != found.last { Divider().padding(.leading, 33) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 12, lineSpacing: 6) {
                ForEach(LinkState.allCases, id: \.self) { state in
                    HStack(spacing: 6) {
                        LinkSwatch(state: state)
                        Text(state.label).font(.caption2)
                    }
                }
            }
            Text("Drag to turn · pinch to zoom · tap a word to focus it")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(10)
        .allowsHitTesting(false)
    }

    // MARK: Word card

    private func card(node: Int, item: LearningItem, focus: WordNetwork.Focus, scene: NetworkScene,
                      byKey: [String: LearningItem]) -> some View {
        let state = scene.states[node]
        let neighbours = network.linksOf[node]
            .map { network.links[$0] }
            .sorted { scene.states[$0.other(node)] < scene.states[$1.other(node)] }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.dutch).font(.title2.bold())
                    Text(item.english).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(NetworkDrawing.color(state)).frame(width: 9, height: 9)
                        Text(state.label).font(.caption.weight(.medium))
                        Text("· \(item.cefr)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    withAnimation(.snappy) { selected = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            if state == .unseen || given[item.key] != nil {
                quickRate(item, node: node)
            }

            if !focus.paths.isEmpty {
                paths(focus.paths, scene: scene)
            }
            if !neighbours.isEmpty {
                Button {
                    withAnimation(.snappy) { showLinks.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text("Linked to \(neighbours.count) words").font(.caption.weight(.semibold))
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(showLinks ? 180 : 0))
                        Spacer()
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if showLinks {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !neighbours.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(neighbours, id: \.self) { link in
                                let other = link.other(node)
                                Button { select(other) } label: {
                                    linkRow(link, other: other, scene: scene, item: byKey[network.keys[other]])
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 220)
            .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(10)
    }

    /// The routes to this word from words I know: one line each, every word tappable.
    private func paths(_ paths: [[Int]], scene: NetworkScene) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("From words I know").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, -2)
            ForEach(paths.prefix(2), id: \.self) { path in
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(path.enumerated()), id: \.offset) { i, node in
                        if i > 0 {
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        }
                        Button { select(node) } label: {
                            HStack(spacing: 5) {
                                Circle().fill(NetworkDrawing.color(scene.states[node])).frame(width: 7, height: 7)
                                Text(scene.labels[node]).font(.subheadline.weight(i == path.count - 1 ? .bold : .regular))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                }
            }
        }
    }

    private func linkRow(_ link: WordNetwork.Link, other: Int, scene: NetworkScene, item: LearningItem?) -> some View {
        HStack(spacing: 10) {
            LinkSwatch(state: LinkState(scene.states[link.a], scene.states[link.b]))
            Circle().fill(NetworkDrawing.color(scene.states[other])).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item?.dutch ?? network.keys[other]).font(.subheadline.weight(.medium))
                    Text(link.kind.label).font(.caption2).foregroundStyle(.secondary)
                }
                Text(link.reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func quickRate(_ item: LearningItem, node: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(QuickAnswer.allCases, id: \.self) { answer in
                let picked = given[item.key] == answer
                Button {
                    rate(item, node: node, answer)
                } label: {
                    Label(answer.label, systemImage: answer.symbol)
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(picked ? Color.black : Self.tint(answer))
                        .background(picked ? Self.tint(answer) : Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(answer.label): \(item.dutch)")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }

    // MARK: Actions

    private func select(_ node: Int) {
        withAnimation(.snappy) { selected = node }
    }

    private func rate(_ item: LearningItem, node: Int, _ answer: QuickAnswer) {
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
        pulse = (node, (pulse?.id ?? 0) + 1)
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

/// The network opened from a lesson card, focused on that card's word.
struct NetworkSheet: View {
    let key: String

    @Query private var items: [LearningItem]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            NetworkView(items: items, startKey: key)
                .navigationTitle("Network")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(NetworkCanvas.space, for: .navigationBar)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// Opens the network on a word.
struct NetworkRequest: Identifiable {
    let key: String
    var id: String { key }
}

/// What to draw this moment: the network plus each word's state and label.
struct NetworkScene {
    let network: WordNetwork
    let states: [MapState]
    let visible: [Bool]
    let labels: [String]
}

// MARK: - Camera

/// Everything the camera animates, as one value SwiftUI can interpolate.
struct CameraState: VectorArithmetic {
    var yaw = 0.6
    var pitch = -0.25
    var zoom = 1.0
    /// 0…1: raises the centre while a card covers the bottom of the screen.
    var lift = 0.0
    /// 0…1: how far the focus has pulled its words in and pushed the rest away.
    var focus = 0.0
    /// 0…1: crossfade from the previous focus's words to the new one's.
    var swap = 1.0
    /// 0…1: the ring spreading from a word I just rated.
    var glow = 1.0
    /// The point the camera turns around: the focused word, or the middle of the network.
    var px = 0.0, py = 0.0, pz = 0.0

    private var values: [Double] { [yaw, pitch, zoom, lift, focus, swap, glow, px, py, pz] }

    private init(_ v: [Double]) {
        (yaw, pitch, zoom, lift, focus) = (v[0], v[1], v[2], v[3], v[4])
        (swap, glow, px, py, pz) = (v[5], v[6], v[7], v[8], v[9])
    }

    init() {}

    static var zero: CameraState { CameraState(Array(repeating: 0, count: 10)) }

    static func + (a: CameraState, b: CameraState) -> CameraState {
        CameraState(zip(a.values, b.values).map { $0 + $1 })
    }

    static func - (a: CameraState, b: CameraState) -> CameraState {
        CameraState(zip(a.values, b.values).map { $0 - $1 })
    }

    mutating func scale(by rhs: Double) { self = CameraState(values.map { $0 * rhs }) }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// A perspective camera looking at the pivot from +z.
struct Camera {
    let state: CameraState
    let size: CGSize
    static let distance = 3.4

    struct Projected {
        let point: CGPoint
        /// Closer to the viewer is larger; ~1 at the pivot's plane.
        let scale: CGFloat
        /// Rotated z: positive towards the viewer.
        let z: Double
        var inFront: Bool { Camera.distance - z > 0.05 }
    }

    /// `p` is relative to the pivot.
    func project(_ p: SIMD3<Double>) -> Projected {
        let cy = cos(state.yaw), sy = sin(state.yaw), cp = cos(state.pitch), sp = sin(state.pitch)
        let x1 = p.x * cy + p.z * sy
        let z1 = -p.x * sy + p.z * cy
        let y2 = p.y * cp - z1 * sp
        let z2 = p.y * sp + z1 * cp
        let f = Self.distance / max(0.2, Self.distance - z2)
        let s = min(size.width, size.height) * 0.40 * state.zoom
        let centreY = size.height * (0.44 - 0.12 * state.lift)
        return Projected(point: CGPoint(x: size.width / 2 + x1 * s * f, y: centreY - y2 * s * f), scale: f, z: z2)
    }
}

// MARK: - 3D canvas

/// Draws the network and handles turning, zooming, tapping, and moving into and out of focus.
struct NetworkCanvas: View {
    static let space = Color(red: 0.05, green: 0.07, blue: 0.11)

    let scene: NetworkScene
    let focus: WordNetwork.Focus?
    let pulse: (node: Int, id: Int)?
    let onSelect: (Int?) -> Void

    @State private var cam = CameraState()
    @State private var shown: WordNetwork.Focus?
    @State private var previous: WordNetwork.Focus?
    /// Where each focus word sits, relative to the focused word (laid out when focusing).
    @State private var shownLayout: [Int: SIMD3<Double>] = [:]
    @State private var previousLayout: [Int: SIMD3<Double>] = [:]
    @State private var dragStart: (yaw: Double, pitch: Double)?
    @State private var zoomStart: Double?

    var body: some View {
        GeometryReader { geo in
            NetworkDrawing(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                           previousLayout: previousLayout, pulseNode: pulse?.node, cam: cam)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let start = dragStart ?? (cam.yaw, cam.pitch)
                            dragStart = start
                            cam.yaw = start.yaw + value.translation.width * 0.008
                            cam.pitch = min(1.45, max(-1.45, start.pitch + value.translation.height * 0.008))
                        }
                        .onEnded { _ in dragStart = nil }
                        .simultaneously(with: MagnifyGesture()
                            .onChanged { value in
                                let start = zoomStart ?? cam.zoom
                                zoomStart = start
                                cam.zoom = min(12, max(0.5, start * value.magnification))
                            }
                            .onEnded { _ in zoomStart = nil })
                )
                .onTapGesture(coordinateSpace: .local) { point in
                    onSelect(nearest(to: point, size: geo.size))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
        }
        .onChange(of: focus) { old, new in move(from: old, to: new) }
        .onChange(of: pulse?.id) { _, _ in
            cam.glow = 0
            withAnimation(.easeOut(duration: 1.4)) { cam.glow = 1 }
        }
    }

    private var accessibilityText: String {
        if let shown {
            return "Focused on \(scene.labels[shown.node]), with \(shown.members.count - 1) linked words"
        }
        return "Word network, \(scene.visible.filter { $0 }.count) words"
    }

    /// Glide to the new focus: its word becomes the pivot, its words gather, the rest spreads out and blurs.
    private func move(from old: WordNetwork.Focus?, to new: WordNetwork.Focus?) {
        guard let new else {
            withAnimation(.easeInOut(duration: 0.6)) {
                cam.focus = 0
                cam.lift = 0
                cam.zoom = 1
                (cam.px, cam.py, cam.pz) = (0, 0, 0)
            } completion: {
                if focus == nil { shown = nil; previous = nil; shownLayout = [:]; previousLayout = [:] }
            }
            return
        }
        previous = old == nil ? nil : shown
        previousLayout = old == nil ? [:] : shownLayout
        shown = new
        shownLayout = constellation(for: new)
        cam.swap = old == nil ? 1 : 0
        let p = scene.network.positions[new.node]
        Task { @MainActor in
            withAnimation(.easeInOut(duration: 0.75)) {
                cam.focus = 1
                cam.swap = 1
                cam.lift = 1
                cam.zoom = old == nil ? 1 : cam.zoom
                (cam.px, cam.py, cam.pz) = (Double(p.x), Double(p.y), Double(p.z))
            } completion: {
                if shown == new { previous = nil; previousLayout = [:] }
            }
        }
    }

    /// Lays the focus out facing me: the word in the middle, its links on a ring (in roughly the
    /// directions they had), and each path running outward from the linked word it goes through.
    private func constellation(for focus: WordNetwork.Focus) -> [Int: SIMD3<Double>] {
        let cy = cos(cam.yaw), sy = sin(cam.yaw), cp = cos(cam.pitch), sp = sin(cam.pitch)
        /// Camera-plane coordinates → world direction (the inverse of the camera's turn).
        func world(_ x: Double, _ y: Double) -> SIMD3<Double> {
            let wy = y * cp
            let z1 = -y * sp
            return SIMD3(x * cy - z1 * sy, wy, x * sy + z1 * cy)
        }
        func screenAngle(_ i: Int) -> Double {
            let d = scene.network.positions[i] - scene.network.positions[focus.node]
            let x = Double(d.x), y = Double(d.y), z = Double(d.z)
            let x1 = x * cy + z * sy, z1 = -x * sy + z * cy
            return atan2(y * cp - z1 * sp, x1)
        }
        var layout: [Int: SIMD3<Double>] = [focus.node: .zero]
        let ring = focus.hops.filter { $0.value == 1 }.map(\.key).sorted { screenAngle($0) < screenAngle($1) }
        var angleOf: [Int: Double] = [:]
        let start = ring.first.map(screenAngle) ?? 0
        for (k, node) in ring.enumerated() {
            let angle = start + 2 * .pi * Double(k) / Double(max(ring.count, 1))
            let radius = k % 2 == 0 ? 0.5 : 0.64          // staggered, so neighbouring labels don't collide
            angleOf[node] = angle
            layout[node] = world(cos(angle) * radius, sin(angle) * radius)
        }
        // Further words on a path: outward from the linked word they lead through.
        var used: [Int: Int] = [:]
        for (node, hop) in focus.hops.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) where hop >= 2 {
            guard let through = focus.via[node], let base = angleOf[through] else { continue }
            let n = used[through * 16 + hop, default: 0]
            used[through * 16 + hop] = n + 1
            let angle = base + Double(n) * 0.28 * (n % 2 == 0 ? 1 : -1)
            let radius = 0.64 + 0.3 * Double(hop - 1)
            layout[node] = world(cos(angle) * radius, sin(angle) * radius)
        }
        return layout
    }

    /// The word under a tap: focused words win over the blurred ones behind them.
    private func nearest(to point: CGPoint, size: CGSize) -> Int? {
        let geometry = NetworkDrawing.Geometry(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                                               previousLayout: previousLayout, cam: cam, size: size)
        var best: (node: Int, d: CGFloat, member: Bool)?
        for i in scene.network.keys.indices where geometry.isVisible(i) {
            let p = geometry.projected[i]
            guard p.inFront else { continue }
            let member = geometry.weight[i] > 0.5
            let d = hypot(p.point.x - point.x, p.point.y - point.y)
            guard d < (member ? 30 : 20) else { continue }
            if let b = best {
                if b.member && !member { continue }
                if member == b.member && d >= b.d { continue }
            }
            best = (i, d, member)
        }
        return best?.node
    }
}

/// The drawing itself, animatable so focusing and turning glide.
struct NetworkDrawing: View, Animatable {
    let scene: NetworkScene
    let shown: WordNetwork.Focus?
    let previous: WordNetwork.Focus?
    let shownLayout: [Int: SIMD3<Double>]
    let previousLayout: [Int: SIMD3<Double>]
    let pulseNode: Int?
    var cam: CameraState

    nonisolated var animatableData: CameraState {
        get { cam }
        set { cam = newValue }
    }

    static let grey = Color(white: 0.42)
    static func color(_ state: MapState) -> Color { state == .unseen ? grey : state.color }

    /// Where every word is drawn this frame, and how much it belongs to the focus (0 = background).
    struct Geometry {
        let projected: [Camera.Projected]
        let weight: [Double]
        let scene: NetworkScene

        init(scene: NetworkScene, shown: WordNetwork.Focus?, previous: WordNetwork.Focus?,
             shownLayout: [Int: SIMD3<Double>], previousLayout: [Int: SIMD3<Double>], cam: CameraState, size: CGSize) {
            self.scene = scene
            let camera = Camera(state: cam, size: size)
            let pivot = SIMD3(cam.px, cam.py, cam.pz)
            func world(_ p: SIMD3<Float>) -> SIMD3<Double> { SIMD3(Double(p.x), Double(p.y), Double(p.z)) }
            let positions = scene.network.positions
            let newCentre = shown.map { world(positions[$0.node]) }
            let oldCentre = previous.map { world(positions[$0.node]) }
            var projected: [Camera.Projected] = []
            var weight: [Double] = []
            projected.reserveCapacity(positions.count)
            weight.reserveCapacity(positions.count)
            for (i, position) in positions.enumerated() {
                let d = world(position) - pivot
                guard cam.focus > 0 else {
                    projected.append(camera.project(d))
                    weight.append(0)
                    continue
                }
                // Each word heads for a blend of: its place in the new focus, in the old one, or
                // (outside both) its own direction pushed out by a fixed gap.
                var target = SIMD3<Double>.zero
                var w = 0.0
                if let newCentre, let o = shownLayout[i] {
                    target += (newCentre + o - pivot) * cam.swap
                    w += cam.swap
                }
                if let oldCentre, let o = previousLayout[i] {
                    target += (oldCentre + o - pivot) * (1 - cam.swap)
                    w += 1 - cam.swap
                }
                w = min(1, w)
                if w < 1 {
                    let r = (d * d).sum().squareRoot()
                    let spread = r > 1e-6 ? d * ((r + 1.0) / r) : d
                    target += spread * (1 - w)
                }
                projected.append(camera.project(d + (target - d) * cam.focus))
                weight.append(w * cam.focus)
            }
            self.projected = projected
            self.weight = weight
        }

        func isVisible(_ i: Int) -> Bool { scene.visible[i] || weight[i] > 0.02 }
    }

    var body: some View {
        Canvas { context, size in
            let network = scene.network
            let g = Geometry(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                             previousLayout: previousLayout, cam: cam, size: size)
            let p = g.projected
            let zoomSize = CGFloat(min(2.2, max(0.8, cam.zoom.squareRoot())))

            // Background: everything outside the focus, batched by depth and state, blurred as focus grows.
            var links: [Int: [LinkState: Path]] = [:]
            var dots: [Int: [MapState: Path]] = [:]
            var focusLinks: [LinkState: Path] = [:]
            var pathLinks = Path()
            let pathSet = shown?.pathLinks ?? []
            for (index, link) in network.links.enumerated() where g.isVisible(link.a) && g.isVisible(link.b) {
                let a = p[link.a], b = p[link.b]
                guard a.inFront, b.inFront else { continue }
                let state = LinkState(scene.states[link.a], scene.states[link.b])
                if g.weight[link.a] > 0.5, g.weight[link.b] > 0.5 {
                    if pathSet.contains(index) { pathLinks.addLines([a.point, b.point]) }
                    focusLinks[state, default: Path()].addLines([a.point, b.point])
                } else {
                    links[Self.bucket((a.z + b.z) / 2), default: [:]][state, default: Path()].addLines([a.point, b.point])
                }
            }
            var members: [Int] = []
            for i in network.keys.indices where g.isVisible(i) && p[i].inFront {
                if g.weight[i] > 0.5 { members.append(i); continue }
                let base: CGFloat = scene.states[i] == .unseen ? 1.6 : 2.9
                let r = base * p[i].scale * zoomSize
                dots[Self.bucket(p[i].z), default: [:]][scene.states[i], default: Path()]
                    .addEllipse(in: CGRect(x: p[i].point.x - r, y: p[i].point.y - r, width: r * 2, height: r * 2))
            }

            let blur = 3.5 * cam.focus
            let backOpacity = 1 - 0.68 * cam.focus
            context.drawLayer { layer in
                if blur > 0.2 { layer.addFilter(.blur(radius: blur)) }
                layer.opacity = backOpacity
                for bucket in 0..<3 {
                    let fade = [0.35, 0.65, 1.0][bucket]
                    for (state, path) in links[bucket] ?? [:] {
                        Self.stroke(path, state: state, in: &layer, opacity: fade, focus: false)
                    }
                    for (state, path) in dots[bucket] ?? [:] {
                        layer.fill(path, with: .color(Self.color(state).opacity(fade)))
                    }
                }
            }

            // The focus: its links, the paths from known words glowing, then its words on top.
            for (state, path) in focusLinks {
                Self.stroke(path, state: state, in: &context, opacity: 1, focus: true)
            }
            context.stroke(pathLinks, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            context.stroke(pathLinks, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            for i in members.sorted(by: { p[$0].z < p[$1].z }) {
                let selected = i == shown?.node
                let r = (selected ? 7 : (scene.states[i] == .unseen ? 3.6 : 4.8)) * p[i].scale * zoomSize * 0.8
                let rect = CGRect(x: p[i].point.x - r, y: p[i].point.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Self.color(scene.states[i])))
                if selected {
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                }
            }

            // Lighting up: a ring spreads from a word I just rated.
            if let node = pulseNode, cam.glow < 1 {
                let r = (8 + 40 * cam.glow) * p[node].scale
                context.stroke(Path(ellipseIn: CGRect(x: p[node].point.x - r, y: p[node].point.y - r, width: r * 2, height: r * 2)),
                               with: .color(Self.color(scene.states[node]).opacity(1 - cam.glow)), lineWidth: 3)
            }

            drawLabels(members: members, geometry: g, in: &context)
        }
    }

    /// The focus's words (the selection first), or with no focus the closest words I know;
    /// a label that would overlap one already drawn is skipped.
    private func drawLabels(members: [Int], geometry g: Geometry, in context: inout GraphicsContext) {
        let p = g.projected
        let focused = shown != nil && cam.focus > 0.3
        let candidates: [Int] = if focused {
            members.sorted { a, b in
                a == shown?.node || (b != shown?.node && p[a].z > p[b].z)
            }
        } else {
            scene.network.keys.indices
                .filter { g.isVisible($0) && scene.states[$0] != .unseen && p[$0].inFront }
                .sorted { p[$0].z > p[$1].z }
                .prefix(30)
                .map { $0 }
        }
        let limit = focused ? 22 : 8
        var taken: [CGRect] = []
        for node in candidates where taken.count < limit {
            let isSelected = node == shown?.node && focused
            let text = Text(scene.labels[node])
                .font(isSelected ? .subheadline.weight(.bold) : .caption2.weight(.medium))
                .foregroundStyle(scene.states[node] == .unseen ? Color(white: 0.7) : .white)
            let resolved = context.resolve(text)
            let size = resolved.measure(in: CGSize(width: 200, height: 40))
            let gap = (isSelected ? 12 : 7) * p[node].scale
            // Above the dot, or below it when that spot is taken (focus words only).
            let spots: [(CGPoint, UnitPoint)] = [
                (CGPoint(x: p[node].point.x, y: p[node].point.y - gap), .bottom),
                (CGPoint(x: p[node].point.x, y: p[node].point.y + gap), .top),
            ]
            for (k, (anchor, unit)) in spots.enumerated() where k == 0 || focused {
                let top = unit == .bottom ? anchor.y - size.height : anchor.y
                let rect = CGRect(x: anchor.x - size.width / 2, y: top, width: size.width, height: size.height)
                    .insetBy(dx: -3, dy: -1)
                guard isSelected || !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(NetworkCanvas.space.opacity(0.7)))
                context.draw(resolved, at: anchor, anchor: unit)
                break
            }
        }
    }

    private static func stroke(_ path: Path, state: LinkState, in context: inout GraphicsContext, opacity: Double, focus: Bool) {
        let boost: CGFloat = focus ? 1.8 : 1
        let style: StrokeStyle = switch state {
        case .solid: StrokeStyle(lineWidth: 1.1 * boost)
        case .growing: StrokeStyle(lineWidth: 0.7 * boost)
        case .fading: StrokeStyle(lineWidth: 0.7 * boost, dash: [4, 3])
        case .new: StrokeStyle(lineWidth: 0.6 * boost, dash: [2, 3])
        case .unseen: StrokeStyle(lineWidth: 0.4 * boost)
        }
        let base = focus ? 0.8 : (state == .unseen ? 0.22 : (state == .solid ? 0.55 : 0.35))
        context.stroke(path, with: .color(LinkSwatch.color(state).opacity(min(1, base * opacity))), style: style)
    }

    private static func bucket(_ z: Double) -> Int { z < -0.3 ? 0 : (z < 0.3 ? 1 : 2) }
}

/// A short line in a link state's style, for legends and link rows.
struct LinkSwatch: View {
    let state: LinkState

    static func color(_ state: LinkState) -> Color {
        switch state {
        case .solid: MapState.known.color
        case .growing: MapState.likely.color
        case .fading: MapState.fading.color
        case .new: MapState.notKnown.color
        case .unseen: Color(white: 0.5)
        }
    }

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            let dash: [CGFloat] = switch state {
            case .fading: [4, 3]
            case .new: [2, 3]
            default: []
            }
            let width: CGFloat = state == .solid ? 2.5 : (state == .unseen ? 1 : 1.8)
            context.stroke(path, with: .color(Self.color(state)), style: StrokeStyle(lineWidth: width, dash: dash))
        }
        .frame(width: 18, height: 6)
        .accessibilityHidden(true)
    }
}
