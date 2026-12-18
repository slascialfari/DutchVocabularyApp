import SwiftData
import SwiftUI

/// S2: daily recognition reviews of items marked "Not sure" / "Don't know", in short lessons.
struct ReviewView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(LessonSettings.storageKey) private var lessonSize = LessonSettings.defaultSize
    @State private var tally = (knew: 0, almost: 0, missed: 0)
    @State private var queue: [LearningItem] = []
    @State private var requeued: Set<String> = []
    @State private var loaded = false
    @State private var index = 0
    @State private var revealed = false
    @State private var isExtra = false
    @State private var speaker = Speaker()
    private let sentences = SentenceService.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !loaded {
                        ProgressView()
                    } else if queue.isEmpty {
                        nothingPlanned
                    } else if index < queue.count {
                        ProgressView(value: Double(index), total: Double(queue.count))
                            .tint(.accent)
                        if !revealed, queue[index].nextExample == nil, sentences.isGenerating {
                            writingCard
                        } else {
                            reviewCard(queue[index])
                        }
                        if revealed {
                            answers(for: queue[index])
                        } else {
                            Button {
                                withAnimation(.snappy) { revealed = true }
                            } label: {
                                Text("Show meaning")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .foregroundStyle(Color(.systemBackground))
                                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .disabled(queue[index].nextExample == nil && sentences.isGenerating)
                        }
                    } else {
                        summary
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(isExtra ? "Extra lesson" : "Lesson")
            .toolbar {
                if loaded, index < queue.count {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(index + 1) of \(queue.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear {
                // Reload when returning to the tab after a finished or empty session.
                if !loaded || index >= queue.count { loadQueue() }
            }
        }
    }

    private var writingCard: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Writing a fresh sentence…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
    }

    private func reviewCard(_ item: LearningItem) -> some View {
        let example = item.reviewSentence
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("WHAT DOES THIS MEAN?")
                    .font(.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    speaker.speak(example?.dutch ?? item.dutch)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .frame(width: 44, height: 44)
                        .background(Color(.secondarySystemBackground), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play sentence")
            }

            if let example {
                let highlighted = Self.highlight(example.target, in: example.dutch)
                    ?? Self.highlight(item.dutch, in: example.dutch)
                if highlighted == nil {
                    Badge(text: item.dutch)
                }
                Text(highlighted ?? AttributedString(example.dutch))
                    .font(.title2.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(item.dutch).font(.largeTitle.bold())
            }

            if revealed {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    (Text(item.dutch).bold() + Text(" — \(item.english)").foregroundStyle(.secondary))
                        .font(.headline)
                    if let example {
                        Text(example.english)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .padding(22)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
    }

    private func answers(for item: LearningItem) -> some View {
        VStack(spacing: 8) {
            Text("Did you know it?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(ReviewAnswer.allCases, id: \.self) { answer in
                    Button {
                        record(answer, item)
                    } label: {
                        VStack(spacing: 2) {
                            Text(answer.title).font(.subheadline.weight(.semibold))
                            Text(item.previewLabel(for: answer)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lesson done").font(.title2.bold())
            HStack(spacing: 24) {
                resultStat(tally.knew, "Knew it")
                resultStat(tally.almost, "Almost")
                resultStat(tally.missed, "Missed")
            }
            let plan = LessonPlanner.today(in: context)
            let lessonsLeft = plan.lessons(size: lessonSize).count
            if lessonsLeft > 0 {
                Text("\(lessonsLeft) more \(lessonsLeft == 1 ? "lesson" : "lessons") planned for today.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                primaryButton("Next lesson") { loadQueue() }
            } else {
                doneText(plan)
            }
        }
        .card()
    }

    /// Shown when today's plan has no lesson left.
    private var nothingPlanned: some View {
        let plan = LessonPlanner.today(in: context)
        return VStack(alignment: .leading, spacing: 12) {
            Text("All done for today").font(.title2.bold())
            doneText(plan)
        }
        .card()
    }

    @ViewBuilder
    private func doneText(_ plan: DailyPlan) -> some View {
        if !plan.extraNew.isEmpty {
            Text("\(plan.extraNew.count) new words are waiting beyond today's limit of \(LessonSettings.newPerDay). They'll come in over the next days, or you can start them now.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            primaryButton("Extra lesson") { loadQueue(extra: true) }
        } else {
            Text("Today's plan is finished. Cards come back when they're due, or mark new words in Check.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(.accent)
    }

    private func resultStat(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.title.bold())
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func record(_ answer: ReviewAnswer, _ item: LearningItem) {
        item.applyReview(answer)
        try? context.save()
        switch answer {
        case .yes: tally.knew += 1
        case .almost: tally.almost += 1
        case .no: tally.missed += 1
        }
        // A missed item comes back a few cards later in this lesson, while it's still fresh,
        // with a new sentence (written now in the background) so the word is tested, not the sentence.
        if answer == .no, !requeued.contains(item.key) {
            requeued.insert(item.key)
            queue.insert(item, at: min(index + 1 + LessonSettings.requeueGap, queue.count))
            Task { await sentences.prepare([item], context: context) }
        }
        revealed = false
        withAnimation(.snappy) { index += 1 }
    }

    /// Starts the next lesson from today's plan (or an extra lesson of waiting new cards).
    private func loadQueue(extra: Bool = false) {
        let plan = LessonPlanner.today(in: context)
        let lessons = extra ? DailyPlan.split(plan.extraNew, size: lessonSize) : plan.lessons(size: lessonSize)
        queue = lessons.first ?? []
        isExtra = extra && !queue.isEmpty
        // This lesson first, then the next one, so "Next lesson" never waits for sentences.
        let toPrepare = lessons.prefix(2).flatMap { $0 }
        Task { await sentences.prepare(toPrepare, context: context) }
        requeued = []
        index = 0
        revealed = false
        tally = (0, 0, 0)
        loaded = true
    }

    /// Highlights the item inside the sentence, ignoring case, accents and a leading article.
    /// Returns nil when the item doesn't appear literally (e.g. an inflected form).
    static func highlight(_ item: String, in sentence: String) -> AttributedString? {
        var target = item
        for article in ["de ", "het ", "een "] where target.lowercased().hasPrefix(article) {
            target = String(target.dropFirst(article.count))
        }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        // Find a whole-word match ("zin" in "geen zin", not in "zingen").
        var searchStart = sentence.startIndex
        var found: Range<String.Index>?
        while let r = sentence.range(of: target, options: options, range: searchStart..<sentence.endIndex) {
            let beforeOK = r.lowerBound == sentence.startIndex || !sentence[sentence.index(before: r.lowerBound)].isLetter
            let afterOK = r.upperBound == sentence.endIndex || !sentence[r.upperBound].isLetter
            if beforeOK && afterOK { found = r; break }
            searchStart = r.upperBound
        }
        guard let range = found else { return nil }
        var result = AttributedString(sentence)
        if let lower = AttributedString.Index(range.lowerBound, within: result),
           let upper = AttributedString.Index(range.upperBound, within: result) {
            result[lower..<upper].foregroundColor = .accentDeep
            result[lower..<upper].backgroundColor = .accentTint
            result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
        }
        return result
    }
}
