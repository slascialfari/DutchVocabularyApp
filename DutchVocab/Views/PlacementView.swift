import SwiftData
import SwiftUI

/// S8: quick placement test, opened from Home.
struct PlacementView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var bands: [PlacementTest.Band] = []
    @State private var queue: [LearningItem] = []
    @State private var index = 0
    @State private var answers: [String: Bool] = [:]
    @State private var showMeaning = false
    @State private var speaker = Speaker()

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if queue.isEmpty {
                    ContentUnavailableView("Nothing to test", systemImage: "checkmark.circle",
                                           description: Text("Every card has been checked already."))
                } else if index < queue.count {
                    ProgressView(value: Double(index), total: Double(queue.count)).tint(.accent)
                    card(queue[index])
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        answerButton("Don't know", prominent: false) { answer(false) }
                        answerButton("Know it", prominent: true) { answer(true) }
                    }
                } else {
                    result
                    Spacer(minLength: 0)
                }
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Placement test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if index < queue.count {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(index + 1) of \(queue.count)").foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func card(_ item: LearningItem) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Badge(text: item.kind.label)
                Badge(text: item.cefr)
            }
            Text(item.dutch)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            if showMeaning {
                Text(item.english)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentDeep)
                    .multilineTextAlignment(.center)
            } else {
                Button("Show meaning") { withAnimation(.snappy) { showMeaning = true } }
                    .font(.subheadline.weight(.semibold))
                    .tint(.accent)
                    .frame(minHeight: 44)
            }
            Button {
                speaker.speak(item.dutch)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .frame(width: 44, height: 44)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play pronunciation")
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
        .overlay(alignment: .bottom) {
            Text("Do you know what it means? Answer quickly: spot checks catch mistakes later.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .offset(y: 44)
        }
    }

    private var result: some View {
        let outcome = PlacementTest.outcome(bands, answers: answers)
        let unseenTotal = bands.reduce(0) { $0 + $1.items.count }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Your result").font(.title2.bold())
            if outcome.passedBands == 0 {
                Text("You're starting near the beginning of the list, so there's nothing to skip. Mark the words you know or don't in Progress, most common first.")
                    .foregroundStyle(.secondary)
            } else {
                Text("You know most of the first **\(outcome.cardsCovered)** of \(unseenTotal) unchecked cards.")
                Text("\(outcome.toMarkKnown) cards will be marked **not proven yet**. Spot checks test them over the coming weeks, so any you don't really know come back into your lessons.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if outcome.toLearn > 0 {
                Text("\(outcome.toLearn) you didn't know go into your lessons as new words.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("The rest stays unchecked in Progress, starting where your knowledge thins out.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                PlacementTest.apply(bands, answers: answers)
                try? context.save()
                dismiss()
            } label: {
                Text("Apply").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accent)
            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .card()
    }

    private func answerButton(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(prominent ? Color(.systemBackground) : Color.primary)
                .background(prominent ? Color.primary : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator), lineWidth: prominent ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    private func answer(_ knew: Bool) {
        answers[queue[index].key] = knew
        showMeaning = false
        withAnimation(.snappy) { index += 1 }
    }

    private func load() {
        guard bands.isEmpty else { return }
        let items = (try? context.fetch(FetchDescriptor<LearningItem>())) ?? []
        bands = PlacementTest.bands(from: items)
        queue = bands.flatMap(\.sample)
        #if DEBUG
        // Simulator only: `-placementAuto N` answers the test as someone who knows the first N bands.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-placementAuto"), i + 1 < args.count, let n = Int(args[i + 1]) {
            for (b, band) in bands.enumerated() {
                for (j, item) in band.sample.enumerated() { answers[item.key] = b < n ? j != 2 : j == 0 }
            }
            index = queue.count
        }
        #endif
    }
}
