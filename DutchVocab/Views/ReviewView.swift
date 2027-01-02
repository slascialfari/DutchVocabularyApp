import SwiftData
import SwiftUI

/// S2: daily recognition reviews, as one session a day (time and mix from Settings). Close it
/// any time: reopened, it carries on with what's left, since cards done today aren't planned again.
struct ReviewView: View {
    @Environment(\.modelContext) private var context
    @State private var tally = (knew: 0, almost: 0, missed: 0)
    @State private var queue: [LessonCard] = []
    /// Practice exercises answered in this lesson.
    @State private var drillTally = (right: 0, wrong: 0)
    /// Bumped by "Back" so an exercise card starts fresh.
    @State private var drillAttempt = 0
    /// Exercise cards (by position) shown as a flashcard because the learner didn't wait.
    @State private var skippedDrills: Set<Int> = []
    @State private var spot = (confirmed: 0, shaky: 0)
    @State private var sayItTally = (recalled: 0, helped: 0, missed: 0)
    @State private var requeued: Set<String> = []
    /// Answers given in this lesson, newest last, so "Back" can undo them one by one.
    @State private var history: [Answered] = []
    @State private var loaded = false
    @State private var index = 0
    @State private var revealed = ProcessInfo.processInfo.arguments.contains("-revealed")
    @State private var networkRequest: NetworkRequest?
    @State private var isExtra = false
    /// The day's session: cards done before this sitting, the whole day, and the day it's for.
    @State private var doneAtLoad = 0
    @State private var dayTotal = 0
    @State private var loadedDay: Date?
    /// Cards in the queue when it was loaded (sets the exercise limit).
    @State private var plannedCount = 0
    /// A practice lesson: words already seen, trickiest first; any "No" or "Kinda" gets an exercise.
    @State private var isPractice = false
    @State private var speaker = Speaker()
    @State private var lookup: SelectedWord?
    private let sentences = SentenceService.shared
    private let drills = DrillService.shared
    private let sayIt = SayItService.shared

    /// A card in the lesson: a flashcard, or a practice exercise that follows a tricky word.
    struct LessonCard {
        let item: LearningItem
        /// Set for an exercise: how the word's flashcard was answered.
        var drillAfter: ReviewAnswer? = nil
        /// A Say it card (R2): recall the word by using it.
        var sayIt = false
    }

    private enum Shown { case flashcard, drill(Drill), writingDrill, sayIt }

    /// How the card at `index` is shown: an exercise not written yet waits (or, when writing
    /// failed or was skipped, falls back to the flashcard).
    private func shown(_ position: Int) -> Shown {
        let card = queue[position]
        if card.sayIt { return .sayIt }
        guard card.drillAfter != nil, !skippedDrills.contains(position) else { return .flashcard }
        if let drill = card.item.drill { return .drill(drill) }
        return drills.loading.contains(card.item.key) ? .writingDrill : .flashcard
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !loaded {
                        ProgressView()
                    } else if queue.isEmpty {
                        nothingPlanned
                    } else if index < queue.count {
                        ProgressView(value: Double(progress.done), total: Double(max(1, progress.total)))
                            .tint(.accent)
                        switch shown(index) {
                        case .drill(let drill):
                            let at = index
                            DrillCard(item: queue[at].item, drill: drill,
                                      onResult: { recordDrill($0, at: at) },
                                      onContinue: { continueDrill(at: at) })
                                .id("\(at)-\(drillAttempt)")
                        case .writingDrill:
                            writingDrillCard
                        case .sayIt:
                            let at = index
                            SayItCard(item: queue[at].item,
                                      onResult: { recordSayIt($0, at: at) },
                                      onContinue: { continueSayIt(at: at) })
                                .id("say-\(at)-\(drillAttempt)")
                        case .flashcard:
                            flashcard(queue[index].item)
                        }
                    } else {
                        summary
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(isPractice ? "Practice" : isExtra ? "Keep going" : "Today")
            .navigationBarTitleDisplayMode(.inline)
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
                        // The card I'm on, counted over the whole day (or the round).
                        Text("\(min(progress.done + 1, progress.total)) of \(progress.total)")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(isPractice || isExtra
                                ? "Card \(min(progress.done + 1, progress.total)) of \(progress.total)"
                                : "\(progress.done) of \(progress.total) cards done today")
                    }
                }
            }
            .sheet(item: $lookup) { word in
                WordSheet(word: word)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $networkRequest) { request in
                NetworkSheet(key: request.key)
            }
            .onChange(of: index) { _, new in prepareAhead(from: new) }
            .onAppear {
                // Reload when returning after a finished or empty session, or on a new day.
                let newDay = loadedDay.map { !Calendar.current.isDateInToday($0) } ?? false
                if !loaded || index >= queue.count || newDay {
                    #if DEBUG
                    // Simulator only: `-practice` opens a practice lesson; `-practiceDone` shows the
                    // "All done" card with its Practice lesson button.
                    let args = ProcessInfo.processInfo.arguments
                    if !loaded, args.contains("-practiceDone") { loaded = true; return }
                    if !loaded, args.contains("-practice") { return loadQueue(practice: true) }
                    #endif
                    loadQueue()
                }
            }
        }
    }

    @ViewBuilder
    private func flashcard(_ item: LearningItem) -> some View {
                        if !revealed, item.nextExample == nil, sentences.isGenerating {
                            writingCard
                        } else {
                            reviewCard(item)
                        }
                        if revealed {
                            answers(for: item)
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
                            .disabled(item.nextExample == nil && sentences.isGenerating)
                        }
    }

    private var writingDrillCard: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Writing a practice exercise…")
                .foregroundStyle(.secondary)
            Button("Show the card instead") {
                skippedDrills.insert(index)
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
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
                    if !item.isSayItCandidate || item.sayItPinned {
                        Button {
                            item.sayItPinned.toggle()
                            try? context.save()
                        } label: {
                            Label(item.sayItPinned ? "In Say it practice" : "Practise saying it",
                                  systemImage: item.sayItPinned ? "checkmark.bubble.fill" : "text.bubble")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(item.sayItPinned ? .secondary : .accent)
                        .padding(.top, 2)
                        .accessibilityHint(item.sayItPinned ? "Takes it out of Say it practice"
                                                            : "Adds it to Say it: recall it by using it in a sentence")
                    }
                    if WordNetwork.shared.index[item.key] != nil || item.isUserAdded {
                        Button {
                            networkRequest = NetworkRequest(key: item.key)
                        } label: {
                            Label("See in network", systemImage: "point.3.connected.trianglepath.dotted")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(.accent)
                        .padding(.top, 2)
                        #if DEBUG
                        .task {
                            // Simulator only: `-lessonNetwork` opens the network from the first revealed card.
                            if ProcessInfo.processInfo.arguments.contains("-lessonNetwork"), networkRequest == nil {
                                try? await Task.sleep(for: .seconds(1))
                                networkRequest = NetworkRequest(key: item.key)
                            }
                        }
                        #endif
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

    /// Cards done (each once, whatever its repeats) out of the session's total.
    private var progress: (done: Int, total: Int) {
        let answered = Set(history.filter { $0.drillCorrect == nil }
            .map { $0.sayIt != nil ? "say:" + $0.item.key : $0.item.key }).count
        if isPractice || isExtra { return (min(answered, plannedCount), plannedCount) }
        return (min(doneAtLoad + answered, dayTotal), dayTotal)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isPractice ? "Practice done" : isExtra ? "Round done" : "Done for today").font(.title2.bold())
            HStack(spacing: 24) {
                resultStat(tally.knew, "Got it")
                resultStat(tally.almost, "Kinda")
                resultStat(tally.missed, "Missed")
            }
            if drillTally.right + drillTally.wrong > 0 {
                Text("Practice: \(drillTally.right) of \(drillTally.right + drillTally.wrong) right.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            let said = sayItTally.recalled + sayItTally.helped + sayItTally.missed
            if said > 0 {
                Text("Say it: \(sayItTally.recalled) of \(said) recalled on your own\(sayItTally.helped > 0 ? ", \(sayItTally.helped) with the word shown" : "").")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let text = spotSummary {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            let plan = LessonPlanner.today(in: context)
            if !plan.isEmpty {
                Text("\(plan.cardCount) more \(plan.cardCount == 1 ? "card" : "cards") planned for today.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                primaryButton("Continue today") { loadQueue() }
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
        if !plan.laterReviews.isEmpty {
            Text("Today's \(plan.total) cards are done. \(plan.laterReviews.count) more reviews didn't fit and come first tomorrow. Do \(min(LessonSettings.roundSize, plan.laterReviews.count)) more now if you have time.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            primaryButton("Keep going") { loadQueue(extra: true) }
        } else if !plan.extraNew.isEmpty {
            Text("\(plan.extraNew.count) new words are waiting beyond today's share. They'll come in over the next days, or you can start \(min(LessonSettings.roundSize, plan.extraNew.count)) now.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            primaryButton("Extra lesson") { loadQueue(extra: true) }
        } else {
            Text("Today's plan is finished. Cards come back when they're due, or mark new words in Progress.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        if !LessonPlanner.practice(in: context, size: 1).isEmpty {
            Text("Or practise words you've already seen, trickiest first. Answer No or Kinda and an exercise follows; Got it doesn't change when a word is due.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button { loadQueue(practice: true) } label: {
                Label("Practice lesson", systemImage: "bolt")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .tint(.accent)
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
        /// Where a "No" put the card back in the queue (or its exercise), if it did.
        let requeuedAt: Int?
        /// For an exercise answer: whether it was right.
        var drillCorrect: Bool? = nil
        /// For a Say it card: how it went.
        var sayIt: SayItOutcome? = nil
    }

    private func record(_ answer: ReviewAnswer, _ item: LearningItem) {
        let before = ScheduleSnapshot(item)
        let wasSpotCheck = item.isSpotCheck
        var requeuedAt: Int?
        if item.isSpotCheck {
            if answer == .yes { spot.confirmed += 1 } else { spot.shaky += 1 }
        }
        if isPractice { item.applyPractice(answer) } else { item.applyReview(answer) }
        try? context.save()
        // N1: words recalled together strengthen the link between them; a miss weakens its links.
        LinkStrength.record(answer, for: item, in: context)
        switch answer {
        case .yes: tally.knew += 1
        case .almost: tally.almost += 1
        case .no: tally.missed += 1
        }
        // A missed item comes back a few cards later in this lesson, while it's still fresh,
        // with a new sentence (written now in the background) so the word is tested, not the sentence.
        // A tricky word (missed or half-known) gets a practice exercise there instead.
        let follow = DrillSettings.followUp(
            after: answer, isTricky: item.isTricky || isPractice, alreadyFollowed: requeued.contains(item.key),
            drillsInLesson: queue.filter { $0.drillAfter != nil }.count,
            limit: DrillSettings.perLesson * max(1, (plannedCount + 9) / 10))
        if follow != .none {
            requeued.insert(item.key)
            let at = min(index + 1 + LessonSettings.requeueGap, queue.count)
            queue.insert(LessonCard(item: item, drillAfter: follow == .drill ? answer : nil), at: at)
            requeuedAt = at
            // The sentence is also the fallback if the exercise isn't ready.
            Task { await sentences.prepare([item], context: context) }
            if follow == .drill, item.drill == nil {
                Task { await drills.prepare([item], context: context) }
            }
        }
        history.append(Answered(item: item, answer: answer, before: before, wasSpotCheck: wasSpotCheck,
                                index: index, requeuedAt: requeuedAt))
        revealed = false
        withAnimation(.snappy) { index += 1 }
    }

    /// An exercise answered: saved straight away; the card stays to show why.
    private func recordDrill(_ correct: Bool, at position: Int) {
        guard position == index, let after = queue[position].drillAfter else { return }
        let item = queue[position].item
        let before = ScheduleSnapshot(item)
        item.applyDrill(correct: correct, after: after)
        try? context.save()
        if correct { drillTally.right += 1 } else { drillTally.wrong += 1 }
        history.append(Answered(item: item, answer: after, before: before, wasSpotCheck: false,
                                index: position, requeuedAt: nil, drillCorrect: correct))
    }

    /// A Say it card answered: saved straight away; the card stays to show the corrected sentence.
    private func recordSayIt(_ outcome: SayItOutcome, at position: Int) {
        guard position == index, queue[position].sayIt else { return }
        let item = queue[position].item
        let before = ScheduleSnapshot(item)
        item.applySayIt(outcome)
        try? context.save()
        switch outcome {
        case .passed: sayItTally.recalled += 1
        case .helped: sayItTally.helped += 1
        case .missed: sayItTally.missed += 1
        }
        history.append(Answered(item: item, answer: outcome == .passed ? .yes : .no, before: before,
                                wasSpotCheck: false, index: position, requeuedAt: nil, sayIt: outcome))
    }

    private func continueSayIt(at position: Int) {
        guard position == index else { return }
        revealed = false
        withAnimation(.snappy) { index += 1 }
    }

    /// Moves on from an answered exercise (by tap, or by itself after a right answer).
    private func continueDrill(at position: Int) {
        guard position == index, let last = history.last, last.drillCorrect != nil, last.index == position else { return }
        queue[position].item.finishDrill()
        try? context.save()
        revealed = false
        withAnimation(.snappy) { index += 1 }
    }

    /// Undoes the last answer: the card's schedule and sentence go back to how they were,
    /// the tallies are corrected, and the card is shown again with its meaning.
    private func undo() {
        guard let last = history.popLast() else { return }
        last.before.restore(to: last.item)
        try? context.save()
        if let outcome = last.sayIt {
            switch outcome {
            case .passed: sayItTally.recalled -= 1
            case .helped: sayItTally.helped -= 1
            case .missed: sayItTally.missed -= 1
            }
            drillAttempt += 1
            withAnimation(.snappy) { index = last.index; revealed = false }
            return
        }
        if let correct = last.drillCorrect {
            if correct { drillTally.right -= 1 } else { drillTally.wrong -= 1 }
            drillAttempt += 1
            withAnimation(.snappy) {
                index = last.index
                revealed = false
            }
            return
        }
        switch last.answer {
        case .yes: tally.knew -= 1
        case .almost: tally.almost -= 1
        case .no: tally.missed -= 1
        }
        if last.wasSpotCheck {
            if last.answer == .yes { spot.confirmed -= 1 } else { spot.shaky -= 1 }
        }
        if let at = last.requeuedAt, at < queue.count, queue[at].item.key == last.item.key {
            queue.remove(at: at)
            requeued.remove(last.item.key)
        }
        withAnimation(.snappy) {
            index = last.index
            revealed = true
        }
    }

    /// Loads today's session (what's left of it), or a "Keep going" or practice round of 10.
    private func loadQueue(extra: Bool = false, practice: Bool = false) {
        let plan = LessonPlanner.today(in: context)
        let cards = practice
            ? LessonPlanner.practice(in: context, size: LessonSettings.roundSize)
            : extra ? Array(plan.extra.prefix(LessonSettings.roundSize)) : plan.cards
        queue = cards.map { LessonCard(item: $0) }
        // Today's Say it cards spread through the session (not in extra or practice rounds).
        if !practice && !extra {
            queue = DailyPlan.interleave(queue, plan.sayIt.map { LessonCard(item: $0, sayIt: true) })
        }
        isExtra = extra && !queue.isEmpty
        isPractice = practice && !queue.isEmpty
        doneAtLoad = plan.doneToday
        dayTotal = plan.total
        plannedCount = queue.count
        loadedDay = .now
        prepareAhead(from: 0, force: true)
        requeued = []
        skippedDrills = []
        drillTally = (0, 0)
        history = []
        index = 0
        revealed = false
        tally = (0, 0, 0)
        spot = (0, 0)
        sayItTally = (0, 0, 0)
        loaded = true
        #if DEBUG
        // Simulator only: `-reviewStart N` opens the lesson at card N; `-autoAnswer` answers the
        // whole lesson (first spot check "Kinda", everything else "Got it") to show the summary.
        let args = ProcessInfo.processInfo.arguments
        // `-drillKey KEY`: puts that word first, as a tricky word just missed, and opens its exercise.
        if let i = args.firstIndex(of: "-drillKey"), i + 1 < args.count {
            let key = args[i + 1]
            var fetch = FetchDescriptor<LearningItem>(predicate: #Predicate { $0.key == key })
            fetch.fetchLimit = 1
            if let item = try? context.fetch(fetch).first {
                if args.contains("-freshDrill") { item.drill = nil }
                queue.removeAll { $0.item.key == key }
                queue.insert(LessonCard(item: item), at: 0)
                item.lapses = max(item.lapses, 1)
                record(.no, item)
                index = min(1 + LessonSettings.requeueGap, queue.count - 1)
            }
        }
        // `-sayItKey KEY`: puts a Say it card for that word first.
        if let i = args.firstIndex(of: "-sayItKey"), i + 1 < args.count {
            let key = args[i + 1]
            var fetch = FetchDescriptor<LearningItem>(predicate: #Predicate { $0.key == key })
            fetch.fetchLimit = 1
            if let item = try? context.fetch(fetch).first {
                if args.contains("-freshSayIt") { item.sayItPrompt = nil }
                queue.insert(LessonCard(item: item, sayIt: true), at: 0)
                Task { await sayIt.prepare([item], context: context) }
            }
        }
        if let i = args.firstIndex(of: "-reviewStart"), i + 1 < args.count, let n = Int(args[i + 1]) {
            index = min(n, queue.count)
        }
        // `-revealed`: show the meaning straight away.
        if args.contains("-revealed") { revealed = true }
        // `-answerFirst yes|almost|no`: answer the current card (to show "Back"); `-thenBack` undoes it.
        if let i = args.firstIndex(of: "-answerFirst"), i + 1 < args.count,
           let answer = ReviewAnswer.allCases.first(where: { "\($0)" == args[i + 1] }), index < queue.count {
            record(answer, queue[index].item)
            if args.contains("-thenBack") { undo() }
        }
        // `-lookupWord N`: opens the word sheet for word N of the first card's sentence.
        if let i = args.firstIndex(of: "-lookupWord"), i + 1 < args.count, let n = Int(args[i + 1]),
           let sentence = queue.first?.item.reviewSentence?.dutch {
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
                let item = queue[index].item
                let kinda = item.isSpotCheck && !kindaUsed
                kindaUsed = kindaUsed || kinda
                record(kinda ? .almost : .yes, item)
            }
        }
        #endif
    }

    /// Sentences (and exercises for words one slip from tricky) for the next 20 cards, written in
    /// the background every 10 cards, so the session never waits.
    private func prepareAhead(from position: Int, force: Bool = false) {
        guard force || position % 10 == 0, position < queue.count else { return }
        let ahead = queue[position..<min(position + 20, queue.count)]
        let next = ahead.filter { !$0.sayIt }.map(\.item)
        Task { await sentences.prepare(next, context: context) }
        Task { await sayIt.prepare(ahead.filter(\.sayIt).map(\.item), context: context) }
        // In a practice round any word may get an exercise.
        Task { await drills.prepare(isPractice ? next : next.filter(\.mayNeedDrill), context: context) }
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
