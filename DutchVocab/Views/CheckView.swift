import SwiftData
import SwiftUI

/// S1: flashcards in frequency order to map what the learner already knows.
struct CheckView: View {
    static let batchSize = 10

    @Environment(\.modelContext) private var context
    @State private var batch: [LearningItem] = []
    @State private var loaded = false
    @State private var index = 0
    @State private var revealed = ProcessInfo.processInfo.arguments.contains("-revealed")
    @State private var showSentence = false
    @State private var tally = (known: 0, unsure: 0, unknown: 0)
    @State private var speaker = Speaker()
    @State private var lookup: SelectedWord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !loaded {
                        ProgressView()
                    } else if batch.isEmpty {
                        ContentUnavailableView(
                            "All checked",
                            systemImage: "checkmark.circle",
                            description: Text("You've been through every item in the starter list.")
                        )
                    } else if index < batch.count {
                        ProgressView(value: Double(index), total: Double(batch.count))
                            .tint(.accent)
                        flashcard(batch[index])
                        answerButtons(for: batch[index])
                    } else {
                        summary
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Check")
            .sheet(item: $lookup) { word in
                WordSheet(word: word)
                    .presentationDetents([.height(300)])
            }
            .toolbar {
                if loaded, index < batch.count {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(index + 1) of \(batch.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .task {
                if !loaded { loadBatch() }
            }
        }
    }

    private func flashcard(_ item: LearningItem) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Badge(text: item.kind.label)
                Badge(text: item.cefr)
            }

            Button {
                withAnimation(.snappy) { revealed.toggle() }
            } label: {
                VStack(spacing: 10) {
                    Text(item.dutch)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    if revealed {
                        Text(item.english)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.accentDeep)
                            .multilineTextAlignment(.center)
                    } else {
                        Text("Tap to see the meaning")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 150)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(revealed ? "Hides the meaning" : "Shows the meaning")

            if revealed, ExplainService.offers(item) {
                ExplainBox(item: item)
            }

            Button {
                speaker.speak(item.dutch)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play pronunciation")

            if showSentence, let example = item.examples.first {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        TappableSentence(sentence: example.dutch,
                                         highlight: ReviewView.targetRange(item.dutch, in: example.dutch),
                                         font: .body) { token, _ in
                            lookup = SelectedWord(token: token, gloss: nil, sentence: example.dutch)
                        }
                        Spacer(minLength: 0)
                        Button {
                            speaker.speak(example.dutch)
                        } label: {
                            Image(systemName: "speaker.wave.1.fill")
                                .frame(width: 36, height: 36)
                                .background(Color(.secondarySystemBackground), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Read the sentence aloud")
                    }
                    Text(example.english)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Tap a word to look it up.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if !item.examples.isEmpty {
                Button("Show in a sentence") {
                    withAnimation(.snappy) { showSentence = true }
                }
                .font(.subheadline.weight(.semibold))
                .tint(.accent)
                .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
    }

    private func answerButtons(for item: LearningItem) -> some View {
        HStack(spacing: 10) {
            answerButton("Don't know", prominent: false) { answer(.unknown, item) }
            answerButton("Not sure", prominent: false) { answer(.unsure, item) }
            answerButton("Know it", prominent: true) { answer(.known, item) }
        }
    }

    private func answerButton(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(prominent ? .white : .primary)
                .background(prominent ? Color.accent : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    if !prominent {
                        RoundedRectangle(cornerRadius: 14).stroke(Color(.separator))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Batch done")
                .font(.title2.bold())
            Text("Know it: **\(tally.known)** · Not sure: **\(tally.unsure)** · Don't know: **\(tally.unknown)**")
            Text("\"Not sure\" and \"Don't know\" items will go into your daily review.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                loadBatch()
            } label: {
                Text("Check another batch")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accent)
        }
        .card()
    }

    private func answer(_ answer: CheckAnswer, _ item: LearningItem) {
        item.applyCheck(answer)
        try? context.save()
        switch answer {
        case .known: tally.known += 1
        case .unsure: tally.unsure += 1
        case .unknown: tally.unknown += 1
        }
        revealed = false
        showSentence = false
        withAnimation(.snappy) { index += 1 }
    }

    private func loadBatch() {
        var descriptor = FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)])
        descriptor.fetchLimit = 2000
        let unseen = ((try? context.fetch(descriptor)) ?? []).filter { $0.status == .unseen }
        batch = Array(unseen.prefix(Self.batchSize))
        index = 0
        revealed = false
        showSentence = false
        tally = (0, 0, 0)
        loaded = true
    }
}
