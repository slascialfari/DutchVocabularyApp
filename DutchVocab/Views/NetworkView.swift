import SwiftData
import SwiftUI

/// N3: the Progress tab's Network view. Every word I've seen sits in a 3D web, coloured like the map;
/// links take the strength of their weaker word. Grey words next to mine (the frontier) wait to be lit:
/// tap one, rate it, and it lights up.
struct NetworkView: View {
    let items: [LearningItem]

    @Environment(\.modelContext) private var context
    @State private var showAll = ProcessInfo.processInfo.arguments.contains("-networkAll")
    @State private var selected: Int?
    /// Bumped to turn the network so the selected word faces me.
    @State private var focus = 0
    @State private var pulse: (node: Int, id: Int)?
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

        VStack(spacing: 0) {
            header(states: states, visible: visible)
            ZStack(alignment: .bottom) {
                NetworkCanvas(scene: scene, selected: selected, focus: focus, pulse: pulse) { node in
                    withAnimation(.snappy) { selected = node }
                }

                if let node = selected, let item = byKey[network.keys[node]] {
                    card(node: node, item: item, scene: scene, byKey: byKey)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    legend
                }
            }
        }
        .background(NetworkCanvas.space)
        .environment(\.colorScheme, .dark)
        #if DEBUG
        .task {
            // Simulator only: `-networkSelect KEY` opens that word's card; `-networkRateDemo` then rates it ✓.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-networkSelect"), i + 1 < args.count, let node = network.index[args[i + 1]] {
                try? await Task.sleep(for: .seconds(0.6))
                select(node)
                if args.contains("-networkRateDemo"), let item = byKey[network.keys[node]] {
                    try? await Task.sleep(for: .seconds(1.6))
                    rate(item, node: node, .yes)
                }
            }
        }
        #endif
    }

    // MARK: Header and legend

    private func header(states: [MapState], visible: [Bool]) -> some View {
        let seen = states.filter { $0 != .unseen }.count
        let waiting = zip(states, visible).filter { $0.0 == .unseen && $0.1 }.count
        let solid = network.links.filter { LinkState(states[$0.a], states[$0.b]) == .solid }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(seen)").font(.title2.bold())
                Text("words").foregroundStyle(.secondary)
                Text("\(solid)").font(.title2.bold()).padding(.leading, 10)
                Text("solid links").foregroundStyle(.secondary)
            }
            Toggle(isOn: $showAll.animation()) {
                Text(showAll ? "All grey words" : "Grey words next to mine (\(waiting))").font(.subheadline)
            }
            .tint(.accent)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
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
            Text("Drag to turn · pinch to zoom · tap a word")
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

    private func card(node: Int, item: LearningItem, scene: NetworkScene, byKey: [String: LearningItem]) -> some View {
        let state = scene.states[node]
        let neighbours = network.linksOf[node]
            .map { network.links[$0] }
            .sorted { scene.states[$0.other(node)] < scene.states[$1.other(node)] }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.dutch).font(.title2.bold())
                    Text(item.english).foregroundStyle(.secondary).lineLimit(2)
                    HStack(spacing: 6) {
                        Circle().fill(state.color).frame(width: 9, height: 9)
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

            if !neighbours.isEmpty {
                Text("Linked to").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(neighbours, id: \.self) { link in
                            let other = link.other(node)
                            Button { select(other) } label: {
                                linkRow(link, other: other, scene: scene, item: byKey[network.keys[other]])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 150)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(10)
    }

    private func linkRow(_ link: WordNetwork.Link, other: Int, scene: NetworkScene, item: LearningItem?) -> some View {
        HStack(spacing: 10) {
            LinkSwatch(state: LinkState(scene.states[link.a], scene.states[link.b]))
            Circle().fill(scene.states[other].color).frame(width: 9, height: 9)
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
        .padding(.vertical, 7)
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
                        .frame(maxWidth: .infinity, minHeight: 44)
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
        focus += 1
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

/// What to draw this moment: the network plus each word's state and label.
struct NetworkScene {
    let network: WordNetwork
    let states: [MapState]
    let visible: [Bool]
    let labels: [String]
}

// MARK: - 3D canvas

/// Draws the network with a simple perspective camera. Drag turns it, pinch zooms, tap picks the nearest word.
struct NetworkCanvas: View {
    static let space = Color(red: 0.05, green: 0.07, blue: 0.11)

    let scene: NetworkScene
    let selected: Int?
    let focus: Int
    let pulse: (node: Int, id: Int)?
    let onSelect: (Int?) -> Void

    @State private var yaw: Double = 0.6
    @State private var pitch: Double = -0.25
    @State private var zoom: Double = 1
    @State private var dragStart: (yaw: Double, pitch: Double)?
    @State private var zoomStart: Double?
    @State private var glow: Double = 1
    /// 0…1: raises the network's centre while a card covers the bottom half.
    @State private var lift: Double = 0

    var body: some View {
        GeometryReader { geo in
            NetworkDrawing(scene: scene, selected: selected, pulseNode: pulse?.node,
                           yaw: yaw, pitch: pitch, zoom: zoom, glow: glow, lift: lift)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let start = dragStart ?? (yaw, pitch)
                            dragStart = start
                            yaw = start.yaw + value.translation.width * 0.008
                            pitch = min(1.45, max(-1.45, start.pitch + value.translation.height * 0.008))
                        }
                        .onEnded { _ in dragStart = nil }
                        .simultaneously(with: MagnifyGesture()
                            .onChanged { value in
                                let start = zoomStart ?? zoom
                                zoomStart = start
                                zoom = min(4, max(0.6, start * value.magnification))
                            }
                            .onEnded { _ in zoomStart = nil })
                )
                .onTapGesture(coordinateSpace: .local) { point in
                    let camera = Camera(yaw: yaw, pitch: pitch, zoom: zoom, size: geo.size, lift: lift)
                    onSelect(nearest(to: point, camera: camera))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Word network, \(scene.visible.filter { $0 }.count) words")
        }
        .onChange(of: focus) { _, _ in turnToSelected() }
        .onChange(of: selected == nil) { _, closed in
            withAnimation(.snappy) { lift = closed ? 0 : 1 }
        }
        .onChange(of: pulse?.id) { _, _ in
            glow = 0
            withAnimation(.easeOut(duration: 1.4)) { glow = 1 }
        }
    }

    private func nearest(to point: CGPoint, camera: Camera) -> Int? {
        var best: (node: Int, d: CGFloat)?
        for i in scene.network.keys.indices where scene.visible[i] {
            let p = camera.project(scene.network.positions[i])
            guard p.depth > 0.05 else { continue }
            let d = hypot(p.point.x - point.x, p.point.y - point.y)
            if d < 26, d < (best?.d ?? .infinity) { best = (i, d) }
        }
        return best?.node
    }

    /// Turn so the selected word sits in front, in the middle.
    private func turnToSelected() {
        guard let node = selected else { return }
        let p = scene.network.positions[node]
        let x = Double(p.x), y = Double(p.y), z = Double(p.z)
        var targetYaw = atan2(-x, z)
        let front = (x * x + z * z).squareRoot()
        let targetPitch = min(1.45, max(-1.45, atan2(y, front)))
        // Take the short way round.
        while targetYaw - yaw > .pi { targetYaw -= 2 * .pi }
        while targetYaw - yaw < -.pi { targetYaw += 2 * .pi }
        withAnimation(.easeInOut(duration: 0.8)) {
            yaw = targetYaw
            pitch = targetPitch
            zoom = max(zoom, 1.3)
        }
    }
}

/// A perspective camera looking at the origin from +z.
struct Camera {
    let yaw: Double
    let pitch: Double
    let zoom: Double
    let size: CGSize
    var lift: Double = 0
    static let distance = 3.4

    struct Projected {
        let point: CGPoint
        /// Closer to the viewer is larger; ~1 at the centre plane.
        let scale: CGFloat
        /// Rotated z: +1 near the front of the network, -1 at the back.
        let z: Double
        var depth: Double { Camera.distance - z }
    }

    func project(_ p: SIMD3<Float>) -> Projected {
        let x = Double(p.x), y = Double(p.y), z = Double(p.z)
        let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        let x1 = x * cy + z * sy
        let z1 = -x * sy + z * cy
        let y2 = y * cp - z1 * sp
        let z2 = y * sp + z1 * cp
        let f = Self.distance / max(0.2, Self.distance - z2)
        let s = min(size.width, size.height) * 0.40 * zoom
        return Projected(point: CGPoint(x: size.width / 2 + x1 * s * f, y: size.height * (0.44 - 0.2 * lift) - y2 * s * f),
                         scale: f, z: z2)
    }
}

/// The drawing itself, animatable so turning to a word glides.
private struct NetworkDrawing: View, Animatable {
    let scene: NetworkScene
    let selected: Int?
    let pulseNode: Int?
    var yaw: Double
    var pitch: Double
    var zoom: Double
    var glow: Double
    var lift: Double

    nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, AnimatablePair<Double, Double>>> {
        get { AnimatablePair(AnimatablePair(yaw, pitch), AnimatablePair(zoom, AnimatablePair(glow, lift))) }
        set {
            yaw = newValue.first.first
            pitch = newValue.first.second
            zoom = newValue.second.first
            glow = newValue.second.second.first
            lift = newValue.second.second.second
        }
    }

    private static let grey = Color(white: 0.42)

    var body: some View {
        Canvas { context, size in
            let camera = Camera(yaw: yaw, pitch: pitch, zoom: zoom, size: size, lift: lift)
            let network = scene.network
            let projected = network.positions.map(camera.project)
            let focusSet: Set<Int> = selected.map { node in
                Set(network.linksOf[node].map { network.links[$0].other(node) } + [node])
            } ?? []
            let dim = selected != nil

            // Links, batched by state and depth (back to front), so thousands draw as a handful of paths.
            var paths: [Int: [LinkState: Path]] = [:]
            var focusPaths: [LinkState: Path] = [:]
            for link in network.links where scene.visible[link.a] && scene.visible[link.b] {
                let a = projected[link.a], b = projected[link.b]
                let state = LinkState(scene.states[link.a], scene.states[link.b])
                if let node = selected, link.a == node || link.b == node {
                    focusPaths[state, default: Path()].addLines([a.point, b.point])
                    continue
                }
                let bucket = Self.bucket((a.z + b.z) / 2)
                paths[bucket, default: [:]][state, default: Path()].addLines([a.point, b.point])
            }

            // Words, in three depth buckets: enough sense of depth without sorting every frame.
            var dots: [Int: [MapState: Path]] = [:]
            for i in network.keys.indices where scene.visible[i] {
                let p = projected[i]
                guard p.depth > 0.05 else { continue }
                let base: CGFloat = scene.states[i] == .unseen ? 1.6 : 2.9
                let r = base * p.scale * CGFloat(min(1.6, max(0.8, zoom.squareRoot())))
                dots[Self.bucket(p.z), default: [:]][scene.states[i], default: Path()]
                    .addEllipse(in: CGRect(x: p.point.x - r, y: p.point.y - r, width: r * 2, height: r * 2))
            }

            for bucket in 0..<3 {
                let depthFade = [0.35, 0.65, 1.0][bucket]
                let fade = dim ? depthFade * 0.35 : depthFade
                for (state, path) in paths[bucket] ?? [:] {
                    stroke(path, state: state, in: &context, opacity: fade, focus: false)
                }
                for (state, path) in dots[bucket] ?? [:] {
                    context.fill(path, with: .color(Self.color(state).opacity(dim ? fade + 0.15 : fade)))
                }
            }

            // The selected word, its links and neighbours on top.
            for (state, path) in focusPaths {
                stroke(path, state: state, in: &context, opacity: 1, focus: true)
            }
            for node in focusSet where scene.visible[node] {
                let p = projected[node]
                let r = (node == selected ? 6.5 : 4) * p.scale
                let rect = CGRect(x: p.point.x - r, y: p.point.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Self.color(scene.states[node])))
                if node == selected {
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                }
            }

            // Lighting up: a ring spreads from a word I just rated.
            if let node = pulseNode, glow < 1 {
                let p = projected[node]
                let r = (8 + 40 * glow) * p.scale
                context.stroke(Path(ellipseIn: CGRect(x: p.point.x - r, y: p.point.y - r, width: r * 2, height: r * 2)),
                               with: .color(Self.color(scene.states[node]).opacity(1 - glow)), lineWidth: 3)
            }

            // Labels: the selection and its neighbours, or else the closest words I know.
            let labelled: [Int] = if selected != nil {
                Array(focusSet)
            } else {
                network.keys.indices
                    .filter { scene.visible[$0] && scene.states[$0] != .unseen && projected[$0].depth > 0.05 }
                    .sorted { projected[$0].z > projected[$1].z }
                    .prefix(30)
                    .map { $0 }
            }
            // The selection first, then the nearest words; skip any label that would overlap one already drawn.
            var taken: [CGRect] = []
            let order = labelled.sorted { a, b in
                a == selected || (b != selected && projected[a].z > projected[b].z)
            }
            for node in order where scene.visible[node] && taken.count < (selected == nil ? 8 : 14) {
                let p = projected[node]
                let isSelected = node == selected
                let text = Text(scene.labels[node])
                    .font(isSelected ? .subheadline.weight(.bold) : .caption2.weight(.medium))
                    .foregroundStyle(scene.states[node] == .unseen ? Color(white: 0.65) : .white)
                let resolved = context.resolve(text)
                let size = resolved.measure(in: CGSize(width: 200, height: 40))
                let anchor = CGPoint(x: p.point.x, y: p.point.y - (isSelected ? 12 : 7) * p.scale)
                let rect = CGRect(x: anchor.x - size.width / 2, y: anchor.y - size.height, width: size.width, height: size.height)
                    .insetBy(dx: -3, dy: -1)
                guard isSelected || !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                let back = Path(roundedRect: rect, cornerRadius: 4)
                context.fill(back, with: .color(NetworkCanvas.space.opacity(0.7)))
                context.draw(resolved, at: anchor, anchor: .bottom)
            }
        }
    }

    private func stroke(_ path: Path, state: LinkState, in context: inout GraphicsContext, opacity: Double, focus: Bool) {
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

    private static func color(_ state: MapState) -> Color { state == .unseen ? grey : state.color }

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
