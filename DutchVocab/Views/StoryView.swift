import SwiftData
import SwiftUI

/// One story: tap any word for its meaning; flag known words you didn't actually know.
struct StoryView: View {
    let story: Story

    @Environment(\.modelContext) private var context
    @State private var selected: SelectedWord?
    @State private var answers: [Int: Int] = [:]
    @State private var speaker = Speaker()

    var body: some View {
        if let content = story.content {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(content)
                    ForEach(Array(content.lines.enumerated()), id: \.offset) { _, line in
                        lineView(line, content: content)
                    }
                    if !content.questions.isEmpty {
                        Divider().padding(.vertical, 4)
                        questions(content)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemBackground))
            .navigationTitle(story.format.label)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selected) { word in
                WordSheet(word: word)
                    .presentationDetents([.height(300)])
            }
            .onAppear {
                if !story.isRead {
                    story.isRead = true
                    try? context.save()
                }
            }
        } else {
            ContentUnavailableView("Story unavailable", systemImage: "exclamationmark.triangle")
        }
    }

    private func header(_ content: StoryContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(content.title).font(.largeTitle.bold())
            Text(content.titleEnglish).foregroundStyle(.secondary)
            HStack {
                Badge(text: story.setting.label)
                Spacer()
                Button {
                    speaker.speak(content.lines.map(\.text).joined(separator: " "))
                } label: {
                    Label("Read aloud", systemImage: "speaker.wave.2.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(.accent)
            }
            Text("Tap any word to see its meaning. Highlighted words are ones you're learning.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func lineView(_ line: StoryContent.Line, content: StoryContent) -> some View {
        let targets = Set(content.targetsUsed.map { $0.lowercased() })
        return VStack(alignment: .leading, spacing: 4) {
            if !line.speaker.isEmpty {
                Text(line.speaker)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.accentDeep)
            }
            FlowLayout(spacing: 5, lineSpacing: 6) {
                ForEach(Array(line.text.split(separator: " ").enumerated()), id: \.offset) { _, token in
                    let gloss = content.gloss(for: String(token))
                    let isTarget = gloss.map { targets.contains($0.lemma.lowercased()) } ?? false
                    Button {
                        selected = SelectedWord(token: String(token), gloss: gloss, sentence: line.text)
                    } label: {
                        let parts = Self.splitPunctuation(String(token))
                        HStack(spacing: 0) {
                            Text(parts.lead)
                            Text(parts.word)
                                .fontWeight(isTarget ? .semibold : .regular)
                                .foregroundStyle(isTarget ? Color.accentDeep : Color.primary)
                                .padding(.horizontal, isTarget ? 3 : 0)
                                .background(isTarget ? Color.accentTint : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                            Text(parts.trail)
                        }
                        .font(.title3)
                        .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Splits "“Over?" into ("“", "Over", "?") so only the word gets highlighted.
    static func splitPunctuation(_ token: String) -> (lead: String, word: String, trail: String) {
        let chars = Array(token)
        var start = 0, end = chars.count
        while start < end, !chars[start].isLetter, !chars[start].isNumber { start += 1 }
        while end > start, !chars[end - 1].isLetter, !chars[end - 1].isNumber { end -= 1 }
        return (String(chars[..<start]), String(chars[start..<end]), String(chars[end...]))
    }

    private func questions(_ content: StoryContent) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Did you get it?").font(.title3.bold())
            ForEach(Array(content.questions.enumerated()), id: \.offset) { qIndex, question in
                VStack(alignment: .leading, spacing: 8) {
                    Text(question.question).font(.headline)
                    ForEach(Array(question.options.enumerated()), id: \.offset) { oIndex, option in
                        let chosen = answers[qIndex]
                        let isCorrect = oIndex == question.answerIndex
                        Button {
                            if chosen == nil { answers[qIndex] = oIndex }
                        } label: {
                            HStack {
                                Text(option).multilineTextAlignment(.leading)
                                Spacer()
                                if chosen != nil, isCorrect {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accent)
                                        .accessibilityLabel("Correct answer")
                                } else if chosen == oIndex {
                                    Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                                        .accessibilityLabel("Your answer, incorrect")
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct SelectedWord: Identifiable {
    let id = UUID()
    let token: String
    let gloss: StoryContent.Gloss?
    let sentence: String
}

/// Meaning of a tapped word, and how it relates to the learner's word list.
private struct WordSheet: View {
    let word: SelectedWord

    @Environment(\.modelContext) private var context
    @Query private var items: [LearningItem]
    @State private var added = false
    @State private var speaker = Speaker()

    private var lemma: String { word.gloss?.lemma ?? StoryContent.normalise(word.token) }
    private var item: LearningItem? { LearningItem.match(lemma: lemma, in: items) }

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
            if let gloss = word.gloss {
                (Text(gloss.lemma).bold() + Text(" — \(gloss.english)").foregroundStyle(.secondary))
                    .font(.headline)
            } else {
                Text("No meaning available for this word.").foregroundStyle(.secondary)
            }
            statusAndAction
            Spacer(minLength: 0)
        }
        .padding(24)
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
                Text("You're learning this word.").font(.subheadline).foregroundStyle(.secondary)
            case .unseen:
                Text("In your word list, not checked yet.").font(.subheadline).foregroundStyle(.secondary)
                actionButton("Add to my lessons") { item.markNotKnown() }
            }
        } else if let gloss = word.gloss {
            Text("Not in your word list yet.").font(.subheadline).foregroundStyle(.secondary)
            actionButton("Add to my lessons") {
                let new = LearningItem(
                    key: gloss.lemma.lowercased(), dutch: gloss.lemma, english: gloss.english,
                    kind: gloss.lemma.contains(" ") && !gloss.lemma.hasPrefix("de ") && !gloss.lemma.hasPrefix("het ") ? .expression : .word,
                    cefr: "–", frequencyRank: 99_999, checkOrder: 999_999,
                    examples: [ExampleSentence(dutch: word.sentence, english: "")])
                context.insert(new)
                new.markNotKnown()
            }
        }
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
