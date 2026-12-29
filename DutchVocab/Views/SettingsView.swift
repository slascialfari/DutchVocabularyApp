import SwiftUI

/// Where the learner pastes their OpenAI key (stored in the iPhone's Keychain).
struct SettingsView: View {
    @State private var input = ""
    @State private var savedKey = KeychainStore.loadKey()
    @State private var status: String?
    @State private var testing = false
    @AppStorage(LessonSettings.storageKey) private var lessonSize = LessonSettings.defaultSize
    @AppStorage(LessonSettings.newPerDayKey) private var newPerDay = LessonSettings.defaultNewPerDay
    @AppStorage(LessonSettings.spotChecksKey) private var spotChecksPerDay = LessonSettings.defaultSpotChecks
    @AppStorage(LessonSettings.cardsPerDayKey) private var cardsPerDay = LessonSettings.defaultCardsPerDay
    @AppStorage(DrillSettings.aboutMeKey) private var aboutMe = ""

    var body: some View {
        Form {
            Section {
                Picker("Cards per day", selection: $cardsPerDay) {
                    ForEach(LessonSettings.cardsPerDayOptions, id: \.self) {
                        Text($0 == 0 ? "No limit" : "\($0) (about \(max(1, $0 / 3)) min)").tag($0)
                    }
                }
                Picker("Cards per lesson", selection: $lessonSize) {
                    ForEach(LessonSettings.options, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("New cards per day", selection: $newPerDay) {
                    ForEach(LessonSettings.newPerDayOptions, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Spot checks per day", selection: $spotChecksPerDay) {
                    ForEach(LessonSettings.spotChecksOptions, id: \.self) { Text($0 == 0 ? "Off" : "\($0)").tag($0) }
                }
            } header: {
                Text("Lessons")
            } footer: {
                Text("Each day's lessons combine cards scheduled for review with up to \(newPerDay) new cards you marked in Progress\(cardsPerDay == 0 ? "" : ", up to \(cardsPerDay) cards in all. Reviews come first and new words fill the room that's left, so on a busy review day new words pause; reviews that don't fit wait for tomorrow"). About 20 seconds per card, so 10 cards is roughly a 3-minute lesson. A missed card comes back \(LessonSettings.requeueGap) cards later in the same lesson, then tomorrow. Spot checks re-test words you marked as known, so nothing quietly fades.")
            }

            Section {
                TextField("e.g. Dutch partner, baby on the way, work in IT, live in Haarlem",
                          text: $aboutMe, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("About me")
            } footer: {
                Text("Practice exercises for tricky verbs are little scenes from your own life, so they stick. A few words are enough; it's only sent to OpenAI with those exercises.")
            }

            Section {
                if let savedKey {
                    LabeledContent("Saved key", value: "…" + savedKey.suffix(4))
                    Button(testing ? "Testing…" : "Test connection") { Task { await test(savedKey) } }
                        .disabled(testing)
                    Button("Remove key", role: .destructive) {
                        KeychainStore.deleteKey()
                        self.savedKey = nil
                        status = nil
                    }
                } else {
                    SecureField("Paste your key (sk-…)", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save key") { save() }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("OpenAI key")
            } footer: {
                Text("Used to write a fresh sentence for every review card. The key is stored only in this iPhone's Keychain. Create one at platform.openai.com → API keys; usage is billed to your OpenAI account.")
            }
        }
        .navigationTitle("Settings")
    }

    private func save() {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard KeychainStore.saveKey(key) else {
            status = "Couldn't save the key."
            return
        }
        input = ""
        savedKey = key
        Task { await test(key) }
    }

    private func test(_ key: String) async {
        testing = true
        defer { testing = false }
        do {
            try await OpenAIClient.testKey(key)
            status = "Connected. Fresh sentences are on."
        } catch {
            status = error.localizedDescription
        }
    }
}
