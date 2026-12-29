import SwiftData
import SwiftUI

/// One story: tap any word for its meaning; flag known words you didn't actually know.
struct StoryView: View {
    let story: Story

    @Environment(\.modelContext) private var context
    @State private var selected: SelectedWord?
    @State private var answers: [Int: Int] = [:]
    @State private var speaker = Speaker()
    @Query private var items: [LearningItem]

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
                    .presentationDetents([.medium, .large])
            }
            .onAppear {
                #if DEBUG
                // `-storyTap WORD`: tap the first use of that word (Simulator screenshots).
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-storyTap"), i + 1 < args.count, selected == nil,
                   let line = content.lines.first(where: { $0.text.split(separator: " ")
                       .contains { StoryContent.normalise(String($0)) == args[i + 1] } }) {
                    selected = SelectedWord(token: args[i + 1], gloss: content.gloss(for: args[i + 1]), sentence: line.text)
                }
                #endif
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
                if let level = story.level { Badge(text: level.rawValue) }
                if let share = content.familiarShare(StoryService.familiarKeys(items)) {
                    Text("\(Int((share * 100).rounded()))% familiar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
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
