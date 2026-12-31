import SwiftUI

/// The network card's Field tab (N10): the word's contexts as chips, and for the chosen one the
/// words to describe with it, its phrases and its actions. A word in my network shows how well I
/// know it and opens it; one that isn't is faint and adds it. Built once, kept on the card.
struct WordFieldBox: View {
    let item: LearningItem
    /// Words of my network near this one, for the AI to reuse.
    let mine: [String]
    /// A field word in my network: its node and how well I know it.
    let resolve: (String) -> (node: Int, state: MapState)?
    let open: (Int) -> Void
    let add: (String) -> Void

    @State private var context = 0
    @State private var error: String?
    private let service = WordFieldService.shared

    var body: some View {
        Group {
            if let field = item.wordField {
                if field.contexts.isEmpty {
                    Text("No word field for this one.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    content(field)
                }
            } else if let error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Building its word field…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .task(id: item.key) { await load() }
    }

    private func content(_ field: WordField) -> some View {
        let shown = field.contexts[min(context, field.contexts.count - 1)]
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if field.contexts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(field.contexts.enumerated()), id: \.offset) { i, c in
                                Button {
                                    withAnimation(.snappy) { context = i }
                                } label: {
                                    Text(c.name)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .foregroundStyle(i == context ? Color.black : .primary)
                                        .background(i == context ? Color.white : Color(.tertiarySystemFill), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(i == context ? .isSelected : [])
                            }
                        }
                    }
                } else {
                    Text(shown.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(WordField.groups, id: \.self) { group in
                    let entries = shown.entries(group)
                    if !entries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Circle().fill(group.color).frame(width: 7, height: 7)
                                Text(group.label).font(.caption.weight(.semibold))
                            }
                            FlowLayout(spacing: 6, lineSpacing: 6) {
                                ForEach(entries, id: \.self) { entry in chip(entry, group: group) }
                            }
                        }
                    }
                }
                Text("Faint words aren't in my list yet: tap one to add it.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func chip(_ entry: WordField.Entry, group: LinkGroup) -> some View {
        let found = resolve(entry.dutch)
        return Button {
            if let found { open(found.node) } else { add(entry.dutch) }
        } label: {
            HStack(spacing: 5) {
                if let found {
                    KnowledgeDot(state: found.state, size: 7)
                } else {
                    Image(systemName: "plus").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                Text(entry.dutch).font(.subheadline.weight(.medium))
                Text(entry.english).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(found == nil ? Color.clear : group.color.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(group.color.opacity(found == nil ? 0.35 : 0), lineWidth: 1))
            .opacity(found == nil ? 0.7 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.dutch), \(entry.english)\(found == nil ? ", not in my list, adds it" : "")")
    }

    private func load() async {
        guard item.wordField == nil else { return }
        error = nil
        do {
            try await service.build(item, mine: mine)
        } catch {
            self.error = KeychainStore.loadKey() == nil
                ? "Add your OpenAI key in Settings to build word fields."
                : "Couldn't build the word field right now."
        }
    }
}
