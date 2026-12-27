import SwiftUI

/// A practice exercise for a tricky word, answered with taps only (R1–R4).
/// Reports the result once (`onResult`), then waits for `onContinue`; a right answer moves on
/// by itself after a moment.
struct DrillCard: View {
    let item: LearningItem
    let drill: Drill
    let onResult: (Bool) -> Void
    let onContinue: () -> Void

    @State private var picked: String?
    /// order: indices of the tiles placed so far.
    @State private var placed: [Int] = []
    @State private var result: Bool?
    @State private var speaker = Speaker()

    private static let green = MapState.solid.color
    private static let red = MapState.notKnown.color

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 18) {
                header
                Text(LocalizedStringKey(drill.prompt))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                question
            }
            .frame(maxWidth: .infinity, minHeight: drill.style == .web ? 0 : 240, alignment: .topLeading)
            .padding(drill.style == .web ? 18 : 22)
            .background(.background, in: RoundedRectangle(cornerRadius: 24))

            if let result {
                feedback(result)
            } else if drill.style == .order {
                tiles
            } else {
                options
            }
        }
        .sensoryFeedback(trigger: result) { _, new in
            new.map { $0 ? .success : .error }
        }
        #if DEBUG
        .task {
            // `-drillPick right|wrong`: answer automatically (Simulator screenshots).
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-drillPick"), i + 1 < args.count {
                try? await Task.sleep(for: .seconds(1))
                let right = args[i + 1] == "right"
                if drill.style == .order {
                    if right {
                        for word in drill.answerWords {
                            if let t = drill.tiles.indices.first(where: { !placed.contains($0) && Drill.norm(drill.tiles[$0]) == Drill.norm(word) }) { tap(tile: t) }
                        }
                    } else if let t = drill.tiles.indices.first(where: { Drill.norm(drill.tiles[$0]) != Drill.norm(drill.answerWords[0]) }) {
                        tap(tile: t)
                    }
                } else if let option = drill.options.first(where: { drill.isCorrect($0) == right }) {
                    pick(option)
                }
            }
        }
        #endif
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill").font(.caption)
            Text("Practice · \(styleName)").font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color.accentDeep)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.accentTint, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private var styleName: String {
        switch drill.style {
        case .gap: "fill the gap"
        case .meaning: "what it means"
        case .order: "build it"
        case .web: "word web"
        }
    }

    @ViewBuilder
    private var question: some View {
        switch drill.style {
        case .gap:
            gapSentence
        case .meaning:
            Text(LocalizedStringKey(drill.text))
                .font(.title3.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        case .order:
            VStack(alignment: .leading, spacing: 12) {
                Text(drill.text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(placed, id: \.self) { index in
                        tileLabel(drill.tiles[index], color: result == false ? Self.red : Self.green)
                    }
                    if result == nil {
                        ForEach(placed.count..<drill.answerWords.count, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color(.separator), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                .frame(width: 54, height: 40)
                        }
                    }
                }
            }
        case .web:
            WordWebView(center: item.dutch, nodes: drill.web, hidden: drill.answer, hiddenResult: result.map { _ in true })
        }
    }

    /// The sentence with its gap: a dashed slot until answered, then the answer in colour.
    private var gapSentence: some View {
        let parts = drill.parts
        let slot: Text = if let result {
            Text(drill.answer).bold().foregroundColor(Self.green)
        } else {
            Text(" _____ ").foregroundColor(Color.accent)
        }
        return (Text(parts.before) + slot + Text(parts.after))
            .font(.title2.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(result == nil ? drill.text.replacingOccurrences(of: Drill.gap, with: "blank") : drill.filled)
    }

    /// Short options side by side (one row of taps), longer ones stacked.
    @ViewBuilder
    private var options: some View {
        if drill.options.allSatisfy({ $0.count <= 13 }) {
            HStack(spacing: 8) { optionButtons(oneLine: true) }
        } else {
            VStack(spacing: 8) { optionButtons(oneLine: false) }
        }
    }

    private func optionButtons(oneLine: Bool) -> some View {
        ForEach(drill.options, id: \.self) { option in
                Button { pick(option) } label: {
                    Text(LocalizedStringKey(option))
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(oneLine ? 1 : 3)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, 12)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator)))
                }
                .buttonStyle(.plain)
        }
    }

    private var tiles: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tap the words in order").font(.subheadline).foregroundStyle(.secondary)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(drill.tiles.indices, id: \.self) { index in
                    Button { tap(tile: index) } label: {
                        tileLabel(drill.tiles[index], color: Color(.separator))
                    }
                    .buttonStyle(.plain)
                    .opacity(placed.contains(index) ? 0.25 : 1)
                    .disabled(placed.contains(index))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tileLabel(_ word: String, color: Color) -> some View {
        Text(word)
            .font(.body.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, lineWidth: 1.5))
    }

    /// Right or not, the answer, why, and Continue (kept at the top so it's always in view).
    private func feedback(_ right: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label(right ? "Right" : "Not quite", systemImage: right ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(right ? Self.green : Self.red)
                Spacer()
                if drill.style != .web {
                    Button { speaker.speak(spoken) } label: {
                        Image(systemName: "speaker.wave.2.fill")
                            .frame(width: 44, height: 44)
                            .background(Color(.secondarySystemBackground), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play sentence")
                }
                Button(action: onContinue) {
                    Text("Continue").font(.headline).frame(minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accent)
            }
            if !right {
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Answer: ") + Text(drill.answer).bold().foregroundColor(Self.green))
                    if let picked {
                        (Text("You picked: ") + Text(LocalizedStringKey(picked)).foregroundColor(Self.red))
                    }
                }
                .font(.subheadline)
            }
            if !drill.english.isEmpty, drill.style != .order {
                Text(drill.english).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(LocalizedStringKey(drill.why))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    /// What the speaker reads after answering.
    private var spoken: String {
        switch drill.style {
        case .gap: drill.filled
        case .meaning: drill.text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "A:", with: "").replacingOccurrences(of: "B:", with: "")
        case .order: drill.answer
        case .web: item.dutch
        }
    }

    private func pick(_ option: String) {
        guard result == nil else { return }
        picked = option
        finish(drill.isCorrect(option))
    }

    /// order: a right tile is placed; the first wrong tap ends it and shows the right order.
    private func tap(tile index: Int) {
        guard result == nil else { return }
        let expected = drill.answerWords[placed.count]
        if Drill.norm(drill.tiles[index]) == Drill.norm(expected) {
            withAnimation(.snappy) { placed.append(index) }
            if placed.count == drill.answerWords.count { finish(true) }
        } else {
            // Show the whole chunk in its right order.
            var order: [Int] = []
            for word in drill.answerWords {
                if let t = drill.tiles.indices.first(where: { !order.contains($0) && Drill.norm(drill.tiles[$0]) == Drill.norm(word) }) {
                    order.append(t)
                }
            }
            withAnimation(.snappy) { placed = order }
            finish(false)
        }
    }

    private func finish(_ right: Bool) {
        withAnimation(.snappy) { result = right }
        onResult(right)
        if right {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.6))
                onContinue()
            }
        }
    }
}
