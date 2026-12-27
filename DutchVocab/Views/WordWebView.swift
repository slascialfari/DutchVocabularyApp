import SwiftData
import SwiftUI

/// A word in the middle with its web around it, joined by lines (family, phrases, situations,
/// words the learner already knows). One node can be hidden as "?" for the web exercise.
struct WordWebView: View {
    let center: String
    let nodes: [WebNode]
    /// The node shown as "?" (by Dutch text), or nil.
    var hidden: String? = nil
    /// Colour for the hidden node once answered (green right, red wrong); nil while open.
    var hiddenResult: Bool? = nil

    private static let green = MapState.solid.color

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let points = Self.positions(count: nodes.count, in: size)
            ZStack {
                Canvas { context, _ in
                    for point in points {
                        var path = Path()
                        path.move(to: mid)
                        path.addLine(to: point)
                        context.stroke(path, with: .color(Self.green.opacity(0.45)), lineWidth: 2)
                    }
                }
                ForEach(Array(nodes.enumerated()), id: \.offset) { index, node in
                    nodeView(node)
                        .position(points[index])
                }
                Text(center)
                    .font(.headline.weight(.bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: size.width * 0.42)
                    .background(Self.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Self.green, lineWidth: 2))
                    .position(mid)
            }
        }
        .frame(height: 270)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private func nodeView(_ node: WebNode) -> some View {
        let isHidden = Drill.norm(node.dutch) == Drill.norm(hidden ?? "\u{0}")
        let border: Color = isHidden
            ? (hiddenResult.map { $0 ? Self.green : MapState.notKnown.color } ?? .accent)
            : (node.link == "known" ? Self.green : Color(.separator))
        VStack(spacing: 1) {
            if isHidden && hiddenResult == nil {
                Text("?").font(.title3.bold()).foregroundStyle(Color.accent)
            } else {
                Text(node.dutch)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Text(node.english)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: 108)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(border, style: StrokeStyle(lineWidth: isHidden ? 2 : 1, dash: isHidden && hiddenResult == nil ? [5, 3] : [])))
    }

    /// Nodes in a row above and a row below the middle word (never beside it, where the
    /// middle word is wide), the outer ones a little nearer the middle like an arc.
    static func positions(count: Int, in size: CGSize) -> [CGPoint] {
        guard count > 0 else { return [] }
        let top = (count + 1) / 2
        let rows = [top, count - top]
        var points: [CGPoint] = []
        for (row, n) in rows.enumerated() where n > 0 {
            for i in 0..<n {
                let x: CGFloat = size.width * (CGFloat(i) + 0.5) / CGFloat(n)
                let edge: Bool = n > 1 && (i == 0 || i == n - 1)
                let offset: CGFloat = edge ? 0.2 : 0.09
                let y: CGFloat = row == 0 ? size.height * offset : size.height * (1 - offset)
                points.append(CGPoint(x: x, y: y))
            }
        }
        return points
    }

    private var accessibilityText: String {
        let words = nodes.map { node in
            Drill.norm(node.dutch) == Drill.norm(hidden ?? "\u{0}") && hiddenResult == nil
                ? "a missing word" : "\(node.dutch), \(node.english)"
        }
        return "Word web around \(center): " + words.joined(separator: "; ")
    }
}

/// "Word web" under a card's translation: opens on tap; drawn by the AI the first time.
struct WebBox: View {
    let item: LearningItem

    @Environment(\.modelContext) private var context
    @State private var open = false
    @State private var error: String?
    private let service = DrillService.shared

    var body: some View {
        Group {
            if open, let nodes = item.wordWeb {
                WordWebView(center: item.dutch, nodes: nodes)
                    .padding(.vertical, 4)
            } else if open, service.loading.contains(item.key) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Drawing the web…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        Task { await load() }
                    } label: {
                        Label("Word web", systemImage: "point.3.connected.trianglepath.dotted")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.accent)
                    .disabled(item.wordWeb == nil && KeychainStore.loadKey() == nil)
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        #if DEBUG
        .task {
            // `-autoWeb`: tap "Word web" automatically (Simulator screenshots).
            if ProcessInfo.processInfo.arguments.contains("-autoWeb") { await load() }
        }
        #endif
    }

    private func load() async {
        withAnimation(.snappy) { open = true }
        guard item.wordWeb == nil else { return }
        error = nil
        do {
            try await service.web(for: item, context: context)
        } catch {
            self.error = error.localizedDescription
            open = false
        }
    }
}
