import SwiftData
import SwiftUI

/// "Explain this" under a card's translation. Opens on tap: the first time it asks the AI,
/// later it shows the explanation stored on the card straight away. Under it I can ask follow-up
/// questions; only the explanation is stored, the chat lasts while the card is open.
struct ExplainBox: View {
    let item: LearningItem
    /// The network card's Explain tab: dark colours, and a stored explanation shows without a tap.
    var inNetwork = false

    @Environment(\.modelContext) private var context
    @State private var error: String?
    @State private var open = false
    @State private var chat: [ExplainService.ChatTurn] = []
    @State private var question = ""
    @State private var asking: String?
    @State private var chatError: String?
    @FocusState private var questionFocused: Bool
    private let service = ExplainService.shared

    var body: some View {
        Group {
            if open, let explanation = item.explanation {
                VStack(alignment: .leading, spacing: 8) {
                    if !explanation.literal.isEmpty { row("Literally", explanation.literal) }
                    row("Why", explanation.why)
                    if !explanation.contrast.isEmpty { row("Don't mix up", explanation.contrast) }
                    row("Remember", explanation.hook)
                    chatSection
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
                            .frame(maxWidth: .infinity, minHeight: 44)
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
            // `-explainAsk TEXT`: then ask that question.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-explainAsk"), i + 1 < args.count {
                while item.explanation == nil { try? await Task.sleep(for: .milliseconds(300)) }
                question = args[i + 1]
                ask()
            }
        }
        #endif
    }

    /// Follow-up questions about the explanation, and the field to ask one.
    private var chatSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 2)
            ForEach(chat, id: \.self) { turn in
                Text(turn.question)
                    .font(.subheadline)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(bubble, in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(LocalizedStringKey(turn.answer))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let asking {
                Text(asking)
                    .font(.subheadline)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(bubble, in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let chatError {
                Text(chatError).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(chat.isEmpty ? "Ask something about it…" : "Ask a follow-up…", text: $question, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(1...4)
                    .focused($questionFocused)
                    .submitLabel(.send)
                    .onSubmit(ask)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(inNetwork ? Color(.quaternarySystemFill) : Color(.systemBackground),
                                in: RoundedRectangle(cornerRadius: 12))
                Button(action: ask) {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(canAsk ? (inNetwork ? Color.orange : Color.accent) : Color.secondary)
                .disabled(!canAsk)
                .accessibilityLabel("Ask")
            }
        }
    }

    private var bubble: Color { inNetwork ? Color.orange.opacity(0.25) : Color.accent.opacity(0.12) }

    private var canAsk: Bool {
        asking == nil && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asking == nil, !text.isEmpty else { return }
        question = ""
        chatError = nil
        withAnimation(.snappy) { asking = text }
        let history = chat
        Task {
            do {
                let answer = try await service.ask(text, about: item, history: history)
                withAnimation(.snappy) {
                    chat.append(.init(question: text, answer: answer))
                    asking = nil
                }
            } catch {
                withAnimation(.snappy) { asking = nil }
                question = text
                chatError = KeychainStore.loadKey() == nil
                    ? "Add your OpenAI key in Settings to ask questions."
                    : "Couldn't answer right now. Try again in a moment."
            }
        }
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
