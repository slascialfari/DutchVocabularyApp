import SwiftData
import SwiftUI

/// S2: daily recognition reviews of items marked "Not sure" / "Don't know", in short lessons.
struct ReviewView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(LessonSettings.storageKey) private var lessonSize = LessonSettings.defaultSize
    @State private var tally = (knew: 0, almost: 0, missed: 0)
    @State private var queue: [LearningItem] = []
    @State private var spot = (confirmed: 0, shaky: 0)
    @State private var requeued: Set<String> = []
    /// Answers given in this lesson, newest last, so "Back" can undo them one by one.
    @State private var history: [Answered] = []
    @State private var loaded = false
    @State private var index = 0
    @State private var revealed = ProcessInfo.processInfo.arguments.contains("-revealed")
    @State private var isExtra = false
    @State private var speaker = Speaker()
    @State private var lookup: SelectedWord?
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
                if loaded, !history.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: undo) {
                            Label("Back", systemImage: "arrow.uturn.backward")
                        }
                        .accessibilityLabel("Back")
                        .accessibilityHint("Undo your last answer")
                    }
                }
                if loaded, index < queue.count {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(index + 1) of \(queue.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(item: $lookup) { word in
                WordSheet(word: word)
                    .presentationDetents([.height(300)])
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
            let tag = item.lessonTag()
            HStack(spacing: 6) {
                Circle().fill(tag.state.color).frame(width: 10, height: 10)
                Text(tag.text).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tag.state.color.opacity(0.15), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Testing: \(tag.text)")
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
                let range = Self.targetRange(example.target, in: example.dutch)
                    ?? Self.targetRange(item.dutch, in: example.dutch)
                if range == nil {
                    Badge(text: item.dutch)
                }
                // Tap any other word to look it up; tapping the card's own word shows the meaning.
                TappableSentence(sentence: example.dutch, highlight: range, font: .title2.weight(.medium)) { token, isTarget in
                    if isTarget && !revealed {
                        withAnimation(.snappy) { revealed = true }
                    } else {
                        lookup = SelectedWord(token: token, gloss: nil, sentence: example.dutch)
                    }
                }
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
                    if ExplainService.offers(item) {
                        ExplainBox(item: item).padding(.top, 6)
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
                resultStat(tally.knew, "Got it")
                resultStat(tally.almost, "Kinda")
                resultStat(tally.missed, "Missed")
            }
            if let text = spotSummary {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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

    /// "Spot checks: 2 confirmed. 1 known word was shakier than you thought; it's back in your reviews."
    private var spotSummary: String? {
        let total = spot.confirmed + spot.shaky
        guard total > 0 else { return nil }
        var text = "Spot checks: \(spot.confirmed) of \(total) confirmed."
        if spot.shaky > 0 {
            text += spot.shaky == 1
                ? " 1 known word was shakier than you thought; it's back in your reviews."
                : " \(spot.shaky) known words were shakier than you thought; they're back in your reviews."
        }
        return text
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

    /// One answer in this lesson and what it changed.
    private struct Answered {
        let item: LearningItem
        let answer: ReviewAnswer
        let before: ScheduleSnapshot
        let wasSpotCheck: Bool
        let index: Int
        /// Where a "No" put the card back in the queue, if it did.
        let requeuedAt: Int?
    }

    private func record(_ answer: ReviewAnswer, _ item: LearningItem) {
        let before = ScheduleSnapshot(item)
        let wasSpotCheck = item.isSpotCheck
        var requeuedAt: Int?
        if item.isSpotCheck {
            if answer == .yes { spot.confirmed += 1 } else { spot.shaky += 1 }
        }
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
            let at = min(index + 1 + LessonSettings.requeueGap, queue.count)
            queue.insert(item, at: at)
            requeuedAt = at
            Task { await sentences.prepare([item], context: context) }
        }
        history.append(Answered(item: item, answer: answer, before: before, wasSpotCheck: wasSpotCheck,
                                index: index, requeuedAt: requeuedAt))
        revealed = false
        withAnimation(.snappy) { index += 1 }
    }

    /// Undoes the last answer: the card's schedule and sentence go back to how they were,
    /// the tallies are corrected, and the card is shown again with its meaning.
    private func undo() {
        guard let last = history.popLast() else { return }
        last.before.restore(to: last.item)
        try? context.save()
        switch last.answer {
        case .yes: tally.knew -= 1
        case .almost: tally.almost -= 1
        case .no: tally.missed -= 1
        }
        if last.wasSpotCheck {
            if last.answer == .yes { spot.confirmed -= 1 } else { spot.shaky -= 1 }
        }
        if let at = last.requeuedAt, at < queue.count, queue[at].key == last.item.key {
            queue.remove(at: at)
            requeued.remove(last.item.key)
        }
        withAnimation(.snappy) {
            index = last.index
            revealed = true
        }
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
        history = []
        index = 0
        revealed = false
        tally = (0, 0, 0)
        spot = (0, 0)
        loaded = true
        #if DEBUG
        // Simulator only: `-reviewStart N` opens the lesson at card N; `-autoAnswer` answers the
        // whole lesson (first spot check "Kinda", everything else "Got it") to show the summary.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-reviewStart"), i + 1 < args.count, let n = Int(args[i + 1]) {
            index = min(n, queue.count)
        }
        // `-revealed`: show the meaning straight away.
        if args.contains("-revealed") { revealed = true }
        // `-answerFirst yes|almost|no`: answer the current card (to show "Back"); `-thenBack` undoes it.
        if let i = args.firstIndex(of: "-answerFirst"), i + 1 < args.count,
           let answer = ReviewAnswer.allCases.first(where: { "\($0)" == args[i + 1] }), index < queue.count {
            record(answer, queue[index])
            if args.contains("-thenBack") { undo() }
        }
        // `-lookupWord N`: opens the word sheet for word N of the first card's sentence.
        if let i = args.firstIndex(of: "-lookupWord"), i + 1 < args.count, let n = Int(args[i + 1]),
           let sentence = queue.first?.reviewSentence?.dutch {
            let words = sentence.split(separator: " ")
            if n < words.count {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    lookup = SelectedWord(token: String(words[n]), gloss: nil, sentence: sentence)
                }
            }
        }
        if args.contains("-autoAnswer") {
            var kindaUsed = false
            while index < queue.count {
                let item = queue[index]
                let kinda = item.isSpotCheck && !kindaUsed
                kindaUsed = kindaUsed || kinda
                record(kinda ? .almost : .yes, item)
            }
        }
        #endif
    }

    /// Highlights the item inside the sentence, ignoring case, accents and a leading article.
    /// Returns nil when the item doesn't appear literally (e.g. an inflected form).
    static func highlight(_ item: String, in sentence: String) -> AttributedString? {
        guard let range = targetRange(item, in: sentence) else { return nil }
        var result = AttributedString(sentence)
        if let lower = AttributedString.Index(range.lowerBound, within: result),
           let upper = AttributedString.Index(range.upperBound, within: result) {
            result[lower..<upper].foregroundColor = .accentDeep
            result[lower..<upper].backgroundColor = .accentTint
            result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
        }
        return result
    }

    /// Where the item appears in the sentence, ignoring case, accents and a leading article.
    static func targetRange(_ item: String, in sentence: String) -> Range<String.Index>? {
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
        return found
    }
}
