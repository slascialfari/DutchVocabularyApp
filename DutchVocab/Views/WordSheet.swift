import SwiftData
import SwiftUI

/// A word the learner tapped in a story, lesson or Check sentence.
struct SelectedWord: Identifiable {
    let id = UUID()
    let token: String
    /// Known meaning (stories have a glossary). Nil: looked up with AI when the sheet opens.
    let gloss: StoryContent.Gloss?
    let sentence: String
}

/// Meaning of a tapped word, and how it relates to the learner's word list.
struct WordSheet: View {
    let word: SelectedWord

    @Environment(\.modelContext) private var context
    @Query private var items: [LearningItem]
    @State private var lookedUp: WordLookup.Result?
    @State private var lookupError: String?
    @State private var added = false
    @State private var speaker = Speaker()

    private var lemma: String? { word.gloss?.lemma ?? lookedUp?.lemma }
    private var english: String? { word.gloss?.english ?? lookedUp?.english }
    private var item: LearningItem? { LearningItem.match(lemma: lemma ?? StoryContent.normalise(word.token), in: items) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(StoryContent.normalise(word.token)).font(.title.bold())
                Spacer()
                Button {
                    speaker.speak(StoryContent.normalise(word.token))
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .frame(width: 44, height: 44)
                        .background(Color(.secondarySystemBackground), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play pronunciation")
            }
            if let lemma, let english {
                (Text(lemma).bold() + Text(" — \(english)").foregroundStyle(.secondary))
                    .font(.headline)
                statusAndAction
            } else if let lookupError {
                Text(lookupError).foregroundStyle(.secondary)
                // Still useful without a meaning: the word may already be in the list.
                if item != nil { statusAndAction }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking it up…").foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .task {
            guard word.gloss == nil, lookedUp == nil else { return }
            do {
                lookedUp = try await WordLookup.shared.lookup(token: word.token, sentence: word.sentence)
            } catch {
                lookupError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var statusAndAction: some View {
        if added {
            Label("Added to your lessons", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentDeep)
        } else if let item {
            switch item.status {
            case .known, .mastered:
                Text("You marked this as known.").font(.subheadline).foregroundStyle(.secondary)
                actionButton("Didn't know this one") { item.markNotKnown() }
            case .learning:
                Text("You're learning this one.").font(.subheadline).foregroundStyle(.secondary)
            case .unseen:
                Text("In your word list, not checked yet.").font(.subheadline).foregroundStyle(.secondary)
                actionButton("Add to my lessons") { item.markNotKnown() }
            }
        } else if let lemma, let english {
            Text("Not in your word list yet.").font(.subheadline).foregroundStyle(.secondary)
            actionButton("Add to my lessons") {
                let new = LearningItem(
                    key: lemma.lowercased(), dutch: lemma, english: english,
                    kind: lookedUp.flatMap { ItemKind(rawValue: $0.kind) } ?? Self.guessKind(lemma),
                    cefr: lookedUp?.cefr ?? "–", frequencyRank: FrequencyTable.shared.rank(lemma),
                    checkOrder: LearningItem.userAddedCheckOrder,
                    examples: word.sentence.isEmpty ? [] : [ExampleSentence(dutch: word.sentence, english: "")])
                new.isUserAdded = true
                new.theme = lookedUp?.theme ?? ""
                context.insert(new)
                new.markNotKnown()
                // N1a: link it into the network in the background (one AI call).
                Task { try? await NetworkLinker.shared.link(new, in: context) }
                // From a story the meaning came from its glossary: look up level, type and theme now.
                if lookedUp == nil {
                    let token = word.token, sentence = word.sentence
                    Task {
                        if let result = try? await WordLookup.shared.lookup(token: token, sentence: sentence) {
                            WordLookup.apply(result, to: new)
                            try? context.save()
                        }
                    }
                }
            }
        }
    }

    private static func guessKind(_ lemma: String) -> ItemKind {
        lemma.contains(" ") && !lemma.hasPrefix("de ") && !lemma.hasPrefix("het ") ? .expression : .word
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            try? context.save()
            added = true
        } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(.accent)
    }
}

/// A sentence whose words can be tapped. The highlighted range (the card's target) is marked.
struct TappableSentence: View {
    let sentence: String
    var highlight: Range<String.Index>?
    var font: Font = .title3
    let onTap: (_ token: String, _ isTarget: Bool) -> Void

    var body: some View {
        let tokens = sentence.split(separator: " ")
        FlowLayout(spacing: 5, lineSpacing: 6) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                let isTarget = highlight.map { $0.overlaps(token.startIndex..<token.endIndex) } ?? false
                let parts = StoryView.splitPunctuation(String(token))
                Button {
                    onTap(String(token), isTarget)
                } label: {
                    HStack(spacing: 0) {
                        Text(parts.lead)
                        Text(parts.word)
                            .fontWeight(isTarget ? .semibold : nil)
                            .foregroundStyle(isTarget ? Color.accentDeep : Color.primary)
                            .padding(.horizontal, isTarget ? 3 : 0)
                            .background(isTarget ? Color.accentTint : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        Text(parts.trail)
                    }
                    .font(font)
                    .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint("Tap a word to see its meaning")
    }
}
