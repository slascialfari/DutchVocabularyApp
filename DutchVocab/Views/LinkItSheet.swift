import SwiftData
import SwiftUI

/// N2: tie a word to one I know, with my own reason. Three taps, no typing: pick a known word
/// (closest in meaning first), pick what connects them, pick one of three reasons the AI drafts.
struct LinkItSheet: View {
    let item: LearningItem
    /// Words it's already linked to (not suggested again).
    let linked: Set<String>
    /// Words one or two links away in the network, nearest first: suggested before the rest.
    var nearby: [String] = []
    let onSaved: (String) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LearningItem]
    @State private var suggestions: [LearningItem]?
    @State private var shown = 8
    @State private var partner: LearningItem?
    @State private var kind: LinkKind?
    @State private var reasons: [String]?
    @State private var drafting = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    (Text("Tie ") + Text(item.dutch).bold() + Text(" (\(item.english)) to a word I know."))
                        .font(.headline)
                    if let partner {
                        chosen(partner)
                        if let kind {
                            chosenKind(kind)
                            reasonStep(partner, kind)
                        } else {
                            kindStep
                        }
                    } else {
                        partnerStep
                    }
                }
                .padding(20)
            }
            .background(NetworkCanvas.space)
            .navigationTitle("Link it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(NetworkCanvas.space, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .environment(\.colorScheme, .dark)
        .task {
            // Not the tiny everyday words ("het", "de", "ik"): they connect to everything.
            let known = items.filter { $0.mapState().isGreen && $0.frequencyRank > 60 && WordNetwork.bare($0.dutch).count > 2 }
            let byKey = Dictionary(known.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let close = nearby.filter { !linked.contains($0) && $0 != item.key }.compactMap { byKey[$0] }
            let similar = await NetworkLinker.shared.suggestions(for: item, known: known, excluding: linked)
            var seen = Set<String>()
            suggestions = (close + similar).filter { seen.insert($0.key).inserted }
            #if DEBUG
            // Simulator only: `-linkItDemo` taps through: first word, same scene, first reason.
            if ProcessInfo.processInfo.arguments.contains("-linkItDemo"), let first = suggestions?.first {
                try? await Task.sleep(for: .seconds(1.5))
                pickPartner(first)
                try? await Task.sleep(for: .seconds(1.5))
                pickKind(.scene)
                while reasons == nil, !failed { try? await Task.sleep(for: .milliseconds(300)) }
                try? await Task.sleep(for: .seconds(2.5))
                if let reason = reasons?.first { save(reason) }
            }
            #endif
        }
    }

    // MARK: Steps

    private var partnerStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(1, "Which word does it remind me of?")
            if let suggestions {
                if suggestions.isEmpty {
                    Text("No known words yet. Mark some words ✓ first.").foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    ForEach(suggestions.prefix(shown)) { other in
                        Button { pickPartner(other) } label: {
                            HStack(spacing: 10) {
                                Circle().fill(other.mapState().color).frame(width: 9, height: 9)
                                Text(other.dutch).font(.body.weight(.medium))
                                Text(other.english).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 33)
                    }
                    if suggestions.count > shown {
                        Button("Show more") { withAnimation { shown += 8 } }
                            .font(.subheadline.weight(.medium))
                            .padding(12)
                    }
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finding words close to it…").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(2, "What connects them?")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach([LinkKind.moment, .scene, .together, .family, .close, .opposite], id: \.self) { kind in
                    Button { pickKind(kind) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: Self.symbol(kind)).font(.title3)
                            Text(kind.label.prefix(1).uppercased() + kind.label.dropFirst()).font(.subheadline.weight(.semibold))
                            Text(Self.example(kind)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func reasonStep(_ partner: LearningItem, _ kind: LinkKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            step(3, "Which reason clicks for me?")
            if let reasons {
                ForEach(reasons, id: \.self) { reason in
                    Button { save(reason) } label: {
                        Text(reason)
                            .font(.body)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    draft(partner, kind)
                } label: {
                    Label("Three other reasons", systemImage: "arrow.clockwise").font(.subheadline.weight(.medium))
                }
                .padding(.top, 4)
            } else if failed {
                Text("Couldn't write reasons right now.").foregroundStyle(.secondary)
                Button("Try again") { draft(partner, kind) }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Writing three reasons…").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func chosen(_ partner: LearningItem) -> some View {
        Button {
            withAnimation(.snappy) { self.partner = nil; kind = nil; reasons = nil }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "link")
                Text(item.dutch).bold() + Text("  ↔  ") + Text(partner.dutch).bold()
                Spacer()
                Text("Change").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func chosenKind(_ kind: LinkKind) -> some View {
        Button {
            withAnimation(.snappy) { self.kind = nil; reasons = nil }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol(kind))
                Text(kind.label)
                Spacer()
                Text("Change").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func step(_ n: Int, _ title: String) -> some View {
        Text("\(n). \(title)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }

    // MARK: Actions

    private func pickPartner(_ other: LearningItem) {
        withAnimation(.snappy) { partner = other }
    }

    private func pickKind(_ kind: LinkKind) {
        guard let partner else { return }
        withAnimation(.snappy) { self.kind = kind }
        draft(partner, kind)
    }

    private func draft(_ partner: LearningItem, _ kind: LinkKind) {
        reasons = nil
        failed = false
        Task {
            do {
                let drafted = try await NetworkLinker.shared.draftReasons(from: item, to: partner, kind: kind)
                withAnimation(.snappy) { reasons = drafted }
            } catch {
                failed = true
            }
        }
    }

    private func save(_ reason: String) {
        guard let partner, let kind else { return }
        NetworkLinker.shared.saveOwn(from: item, to: partner, kind: kind, reason: reason, in: context)
        onSaved(partner.key)
        dismiss()
    }

    private static func symbol(_ kind: LinkKind) -> String {
        switch kind {
        case .moment: "person.crop.circle.badge.clock"
        case .scene: "theatermasks"
        case .together: "text.bubble"
        case .family: "tree"
        case .close: "equal.circle"
        case .opposite: "arrow.left.arrow.right"
        }
    }

    private static func example(_ kind: LinkKind) -> String {
        switch kind {
        case .moment: "Something from my own life"
        case .scene: "Same place or situation"
        case .together: "Said together in a phrase"
        case .family: "Same root or word family"
        case .close: "Means almost the same"
        case .opposite: "The opposite or a contrast"
        }
    }
}
