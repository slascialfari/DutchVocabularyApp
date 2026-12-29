import SwiftData
import SwiftUI

/// "Explain this" under a card's translation. Opens on tap: the first time it asks the AI,
/// later it shows the explanation stored on the card straight away.
struct ExplainBox: View {
    let item: LearningItem
    /// The network card's Explain tab: dark colours, and a stored explanation shows without a tap.
    var inNetwork = false

    @Environment(\.modelContext) private var context
    @State private var error: String?
    @State private var open = false
    private let service = ExplainService.shared

    var body: some View {
        Group {
            if open, let explanation = item.explanation {
                VStack(alignment: .leading, spacing: 8) {
                    if !explanation.literal.isEmpty { row("Literally", explanation.literal) }
                    row("Why", explanation.why)
                    if !explanation.contrast.isEmpty { row("Don't mix up", explanation.contrast) }
                    row("Remember", explanation.hook)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(inNetwork ? Color(.tertiarySystemFill) : Color.accentTint.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 14))
            } else if open, service.loading.contains(item.key) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Explaining…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        Task { await load() }
                    } label: {
                        // A ready explanation opens instantly; otherwise it's fetched first.
                        Label("Explain this", systemImage: "lightbulb")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.accent)
                    .disabled(item.explanation == nil && KeychainStore.loadKey() == nil)
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { if inNetwork, item.explanation != nil { open = true } }
        #if DEBUG
        .task {
            // `-autoExplain`: tap "Explain this" automatically (Simulator screenshots).
            if ProcessInfo.processInfo.arguments.contains("-autoExplain") { await load() }
        }
        #endif
    }

    private func row(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(inNetwork ? Color.orange : Color.accentDeep)
            Text(LocalizedStringKey(text))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        withAnimation(.snappy) { open = true }
        guard item.explanation == nil else { return }
        error = nil
        do {
            try await service.explain(item)
            try? context.save()
        } catch {
            self.error = error.localizedDescription
            open = false
        }
    }
}
