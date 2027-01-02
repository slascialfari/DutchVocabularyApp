import SwiftUI

/// R2 "Say it": the meaning and an everyday Dutch question; I answer in Dutch using the word.
/// Only the word counts. A miss shows the word and gives one more try (or a skip).
struct SayItCard: View {
    let item: LearningItem
    /// Called once, when the card's outcome is known.
    let onResult: (SayItOutcome) -> Void
    let onContinue: () -> Void

    @State private var answer = ""
    @State private var showWord = false
    @State private var showEnglish = false
    @State private var checking = false
    @State private var result: SayItCheck?
    /// 0 the first try, 1 the second (the word is shown).
    @State private var attempt = 0
    @State private var reported = false
    /// The question as asked: saving the answer clears the item's prompt for next time.
    @State private var asked: SayItPrompt?
    @FocusState private var typing: Bool
    private let service = SayItService.shared

    private var prompt: SayItPrompt {
        asked ?? item.sayItPrompt ?? SayItPrompt(
            title: item.english.prefix(1).uppercased() + item.english.dropFirst(),
            question: "Maak een korte zin met het woord.",
            questionEnglish: "Make a short sentence with the word.",
            model: item.examples.first?.dutch ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble.fill").font(.caption)
                Text("Say it").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Color.accentDeep)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.accentTint, in: Capsule())
            .accessibilityElement(children: .combine)

            if item.sayItPrompt == nil, service.loading.contains(item.key) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Writing a question…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                question
                if let result { feedback(result) } else { entry }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .padding(22)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
        .task(id: item.key) {
            #if DEBUG
            // Simulator only: `-sayItAnswer TEXT` types an answer and checks it.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-sayItAnswer"), i + 1 < args.count, result == nil {
                try? await Task.sleep(for: .seconds(1.5))
                for _ in 0..<40 where item.sayItPrompt == nil { try? await Task.sleep(for: .seconds(0.5)) }
                answer = args[i + 1]
                await check()
            }
            #endif
        }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(prompt.title).font(.largeTitle.bold())
            Text(prompt.question).font(.title3.weight(.medium))
            if showEnglish {
                Text(prompt.questionEnglish).font(.subheadline).foregroundStyle(.secondary)
            } else if result == nil {
                Button("Show the question in English") { withAnimation(.snappy) { showEnglish = true } }
                    .font(.footnote)
            }
            if showWord {
                (Text("Use ") + Text(item.dutch).bold())
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.accentTint, in: Capsule())
                    .foregroundStyle(Color.accentDeep)
            }
        }
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Answer in Dutch…", text: $answer, axis: .vertical)
                .lineLimit(2...5)
                .focused($typing)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            Text("Only the word counts: typos and grammar are fine.")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                Task { await check() }
            } label: {
                HStack {
                    if checking { ProgressView().controlSize(.small) }
                    Text(checking ? "Checking…" : "Check")
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accent)
            .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || checking)
            if !showWord {
                Button("I can't think of it: show the word") {
                    withAnimation(.snappy) { showWord = true }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func feedback(_ result: SayItCheck) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if result.used {
                Label {
                    Text("You used ") + Text(item.dutch).bold()
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(MapState.known.color)
                }
                .font(.headline)
            } else {
                Label {
                    Text("The word is ") + Text(item.dutch).bold()
                } icon: {
                    Image(systemName: "arrow.uturn.left.circle.fill").foregroundStyle(MapState.notKnown.color)
                }
                .font(.headline)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(result.used ? "YOU WROTE" : "YOUR ANSWER").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(answer).foregroundStyle(.secondary)
                if !result.corrected.isEmpty {
                    Text(result.used ? "CORRECTED" : "WITH THE WORD").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.top, 4)
                    Group {
                        if let highlighted = ReviewView.highlight(result.target, in: result.corrected)
                            ?? ReviewView.highlight(item.dutch, in: result.corrected) {
                            Text(highlighted)
                        } else {
                            Text(result.corrected)
                        }
                    }
                    .font(.title3.weight(.medium))
                }
                if !result.note.isEmpty {
                    Text(result.note).font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

            if !result.used && attempt == 0 {
                HStack(spacing: 10) {
                    Button {
                        finish(.missed)
                        onContinue()
                    } label: {
                        Text("Skip").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        withAnimation(.snappy) {
                            attempt = 1
                            showWord = true
                            answer = ""
                            self.result = nil
                        }
                        typing = true
                    } label: {
                        Text("Try again").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accent)
                }
            } else {
                Button {
                    onContinue()
                } label: {
                    Text("Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accent)
            }
        }
    }

    private func check() async {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !checking else { return }
        typing = false
        checking = true
        let checked = await service.check(text, for: item)
        checking = false
        withAnimation(.snappy) { result = checked }
        if checked.used {
            finish(showWord || attempt > 0 ? .helped : .passed)
        } else if attempt > 0 {
            finish(.missed)
        }
    }

    private func finish(_ outcome: SayItOutcome) {
        guard !reported else { return }
        reported = true
        asked = prompt
        onResult(outcome)
    }
}
