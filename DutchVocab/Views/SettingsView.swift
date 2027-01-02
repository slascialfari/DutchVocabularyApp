import SwiftUI

/// Where the learner pastes their OpenAI key (stored in the iPhone's Keychain).
struct SettingsView: View {
    @State private var input = ""
    @State private var savedKey = KeychainStore.loadKey()
    @State private var status: String?
    @State private var testing = false
    @AppStorage(LessonSettings.minutesKey) private var minutes = LessonSettings.defaultMinutes
    @AppStorage(LessonSettings.newPercentKey) private var newPercent = LessonSettings.defaultNewPercent
    @AppStorage(LessonSettings.spotPercentKey) private var spotPercent = LessonSettings.defaultSpotPercent
    @AppStorage(LessonSettings.pauseNewKey) private var pauseNew = true
    @AppStorage(SayItSettings.perDayKey) private var sayItPerDay = SayItSettings.defaultPerDay
    @AppStorage(DrillSettings.aboutMeKey) private var aboutMe = ""

    /// The day split by the mix, as a bar and in words.
    private var mixPreview: some View {
        let mix = DailyMix(minutes: minutes, newPercent: newPercent, spotPercent: spotPercent)
        let shares = mix.shares
        let parts: [(String, Int, Color)] = [
            ("reviews", shares.reviews, MapState.likely.color),
            ("new", shares.new, MapState.notKnown.color),
            ("spot checks", shares.spot, MapState.solid.color),
        ]
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts.filter { $0.1 > 0 }, id: \.0) { part in
                        RoundedRectangle(cornerRadius: 3).fill(part.2)
                            .frame(width: max(4, (geo.size.width - 4) * CGFloat(part.1) / CGFloat(max(1, mix.cards))))
                    }
                }
            }
            .frame(height: 10)
            Text("\(mix.cards) cards a day: about \(shares.reviews) reviews, \(shares.new) new, \(shares.spot) spot \(shares.spot == 1 ? "check" : "checks")")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        Form {
            Section {
                Picker("Time per day", selection: $minutes) {
                    ForEach(LessonSettings.minutesOptions, id: \.self) {
                        Text("\($0) min · \($0 * 60 / DailyMix.secondsPerCard) cards").tag($0)
                    }
                }
                Picker("New words", selection: $newPercent) {
                    ForEach(LessonSettings.newPercentOptions, id: \.self) { Text("\($0)%").tag($0) }
                }
                Picker("Spot checks", selection: $spotPercent) {
                    ForEach(LessonSettings.spotPercentOptions, id: \.self) { Text($0 == 0 ? "Off" : "\($0)%").tag($0) }
                }
                mixPreview
                Picker("Say it cards", selection: $sayItPerDay) {
                    ForEach(SayItSettings.perDayOptions, id: \.self) { Text($0 == 0 ? "Off" : "\($0) a day").tag($0) }
                }
                Toggle("Pause new words when reviews pile up", isOn: $pauseNew)
            } header: {
                Text("Daily practice")
            } footer: {
                Text("One session a day: close it any time and it carries on where you left off. Reviews get what new words and spot checks don't use\(pauseNew ? "; when more reviews are due than their share, new words pause until you've caught up" : ""). Reviews that don't fit wait for tomorrow, most fragile first. A missed card comes back \(LessonSettings.requeueGap) cards later, then tomorrow. Spot checks re-test words you marked as known, so nothing quietly fades. Say it cards ask you to use a verb or expression you know in a typed answer; only the word counts, not the grammar.")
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
