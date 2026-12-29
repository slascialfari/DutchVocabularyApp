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

/// Meaning of a tapped word, and how it relates to the learner's word list:
/// its general meanings, what it means in this sentence, and the expression it is part of.
struct WordSheet: View {
    let word: SelectedWord

    @Environment(\.modelContext) private var context
    @Query private var items: [LearningItem]
    @State private var lookedUp: WordLookup.Result?
    @State private var lookupError: String?
    @State private var added = false
    @State private var addedExpression = false
    @State private var speaker = Speaker()

    private var lemma: String? { lookedUp?.lemma ?? word.gloss?.lemma }
    /// Meaning in this sentence (the story glossary has it at once).
    private var english: String? { lookedUp?.english ?? word.gloss?.english }
    private var inSentence: Bool { !word.sentence.isEmpty }
    private var item: LearningItem? { LearningItem.match(lemma: lemma ?? StoryContent.normalise(word.token), in: items) }
    private var expression: String? { lookedUp?.shownExpression }
    private var expressionItem: LearningItem? { expression.flatMap { LearningItem.match(lemma: $0, in: items) } }

    var body: some View {
        ScrollView {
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
                    meanings(lemma: lemma, english: english)
                    if inSentence, expression != nil { expressionBox }
                    statusAndAction
                    if expression != nil { expressionAction }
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
            }
            .padding(24)
        }
        .task {
            // Stories have the meaning here from their glossary; the lookup adds the general
            // meanings and the expression.
            guard lookedUp == nil else { return }
            do {
                lookedUp = try await WordLookup.shared.lookup(token: word.token, sentence: word.sentence)
            } catch {
                if word.gloss == nil { lookupError = error.localizedDescription }
            }
        }
    }

    /// "de zin = sense · sentence · desire".
    private func meanings(lemma: String, english: String) -> some View {
        let general = lookedUp?.meanings.filter { !$0.isEmpty } ?? []
        return VStack(alignment: .leading, spacing: 4) {
            if !general.isEmpty {
                (Text(lemma).bold() + Text(" = ").foregroundStyle(.secondary)
                    + Text(general.joined(separator: " · ")).foregroundStyle(.secondary))
                    .font(.headline)
            } else if !inSentence || lookedUp != nil {
                (Text(lemma).bold() + Text(" = \(english)").foregroundStyle(.secondary)).font(.headline)
            } else {
                Text(lemma).font(.headline.bold())
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Looking up its other meanings…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The expression the word is part of in this sentence, and what it means.
    @ViewBuilder
    private var expressionBox: some View {
        if let expression, let lookedUp {
            VStack(alignment: .leading, spacing: 6) {
                Text("IN THIS SENTENCE")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentDeep)
                (Text(expression).bold() + Text(" = \(lookedUp.expressionEnglish)"))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentTint, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder
    private var expressionAction: some View {
        if let expression, let lookedUp {
            if addedExpression {
                Label("“\(expression)” added to your lessons", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentDeep)
            } else if let expressionItem {
                switch expressionItem.status {
                case .known, .mastered:
                    Text("You marked “\(expression)” as known.").font(.subheadline).foregroundStyle(.secondary)
                case .learning:
                    Text("You're learning “\(expression)”.").font(.subheadline).foregroundStyle(.secondary)
                case .unseen:
                    expressionButton("Add “\(expression)” to my lessons") { expressionItem.markNotKnown() }
                }
            } else {
                expressionButton("Add “\(expression)” to my lessons") {
                    let new = LearningItem(
                        key: expression.lowercased(), dutch: expression, english: lookedUp.expressionEnglish,
                        kind: .expression, cefr: "–", frequencyRank: FrequencyTable.shared.rank(expression),
                        checkOrder: LearningItem.userAddedCheckOrder,
                        examples: [ExampleSentence(dutch: word.sentence, english: "")])
                    new.isUserAdded = true
                    context.insert(new)
                    new.markNotKnown()
                    Task {
                        try? await NetworkLinker.shared.link(new, in: context)
                        // Level and theme of the expression itself.
                        if let result = try? await WordLookup.shared.lookup(token: expression, sentence: "") {
                            new.cefr = result.cefr
                            new.theme = result.theme
                            try? context.save()
                        }
                    }
                }
            }
        }
    }

    private func expressionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            try? context.save()
            addedExpression = true
        } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .tint(.accent)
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
                actionButton(addTitle) { item.markNotKnown() }
            }
        } else if let lemma, let english {
            Text("Not in your word list yet.").font(.subheadline).foregroundStyle(.secondary)
            actionButton(addTitle) {
                let new = LearningItem(
                    key: lemma.lowercased(), dutch: lemma, english: wordGloss ?? english,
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

    /// The meanings the sheet shows, as the gloss of a word I add ("hole, gap").
    private var wordGloss: String? {
        let general = lookedUp?.meanings.filter { !$0.isEmpty } ?? []
        return general.isEmpty ? nil : general.prefix(3).joined(separator: ", ")
    }

    /// Names the word when an expression is offered too, so the two buttons can't be confused.
    private var addTitle: String {
        guard expression != nil, let lemma else { return "Add to my lessons" }
        return "Add “\(lemma)” to my lessons"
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
