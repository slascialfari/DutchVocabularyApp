import SwiftData
import SwiftUI

struct HomeView: View {
    var openMap: () -> Void
    var openReview: () -> Void

    @Query private var items: [LearningItem]
    // Read so Home updates when the daily time or mix changes in Settings.
    @AppStorage(LessonSettings.minutesKey) private var minutes = LessonSettings.defaultMinutes
    @AppStorage(LessonSettings.newPercentKey) private var newPercent = LessonSettings.defaultNewPercent
    @AppStorage(LessonSettings.spotPercentKey) private var spotPercent = LessonSettings.defaultSpotPercent
    @AppStorage(LessonSettings.pauseNewKey) private var pauseNew = true
    @State private var query = ProcessInfo.processInfo.arguments.firstIndex(of: "-search").flatMap {
        let args = ProcessInfo.processInfo.arguments
        return $0 + 1 < args.count ? args[$0 + 1] : nil
    } ?? ""
    @State private var selected: SelectedWord?
    /// Simulator only: `-openSettings` opens Settings at launch (screenshots).
    @State private var settingsAtLaunch = ProcessInfo.processInfo.arguments.contains("-openSettings")

    private var checked: Int { items.filter { $0.status != .unseen }.count }
    private var learning: Int { items.filter { $0.status == .learning }.count }
    private var plan: DailyPlan {
        _ = (minutes, newPercent, spotPercent, pauseNew)
        return LessonPlanner.plan(items, mix: LessonSettings.mix)
    }
    private var known: Int { items.filter { $0.status == .known }.count }
    private var mastered: Int { items.filter { $0.status == .mastered }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    searchResults.padding(20)
                } else {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        let plan = self.plan
                        sectionTitle("Today")
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(plan.total)").font(.system(size: 44, weight: .bold))
                            Text("cards · about \(max(1, (plan.total * DailyMix.secondsPerCard + 30) / 60)) min")
                                .foregroundStyle(.secondary)
                        }
                        if plan.total > 0 {
                            ProgressView(value: Double(plan.doneToday), total: Double(plan.total))
                                .tint(.accent)
                        }
                        if !plan.isEmpty {
                            Text((plan.doneToday > 0 ? "\(plan.doneToday) done · \(plan.cardCount) to go: " : "")
                                 + "\(plan.reviews.count) to review, \(plan.new.count) new"
                                 + (plan.spotChecks.isEmpty ? "" : ", \(plan.spotChecks.count) spot \(plan.spotChecks.count == 1 ? "check" : "checks")")
                                 + (plan.laterReviews.isEmpty ? "." : ". \(plan.laterReviews.count) more reviews wait for tomorrow."))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button(action: openReview) {
                                Text(plan.doneToday > 0 ? "Continue" : "Start")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.accent)
                            if KeychainStore.loadKey() == nil {
                                Text("Add your OpenAI key in Settings (gear, top right) for a fresh sentence on every card.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text(learning == 0
                                 ? "Mark words you don't know in Progress (✕ or ?) to start your lessons."
                                 : !plan.laterReviews.isEmpty
                                    ? "All done for today. \(plan.laterReviews.count) more reviews can wait for tomorrow; Keep going in Lessons if you have time."
                                    : plan.extraNew.isEmpty
                                        ? "All done for today. Cards come back when they're due."
                                        : "All done for today. \(plan.extraNew.count) new words are waiting; Keep going in Lessons if you have time.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("Map your vocabulary")
                        Text("Checked **\(checked)** of \(items.count) words & expressions")
                        ProgressView(value: Double(checked), total: Double(max(items.count, 1)))
                            .tint(.accent)
                        Button(action: openMap) {
                            Text("Open the map")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(.accent)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("Your vocabulary")
                        HStack(spacing: 24) {
                            stat(known, "Known")
                            stat(learning, "Learning")
                            stat(mastered, "Mastered")
                        }
                    }
                    .card()
                }
                .padding(20)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Goedemorgen")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search words & expressions")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .sheet(item: $selected) { word in
                WordSheet(word: word).presentationDetents([.medium, .large])
            }
            #if DEBUG
            .task {
                // `-search x -searchLookup`: open the AI lookup for the query (Simulator screenshots).
                if ProcessInfo.processInfo.arguments.contains("-searchLookup"), !query.isEmpty {
                    try? await Task.sleep(for: .seconds(1))
                    selected = SelectedWord(token: query, gloss: nil, sentence: "")
                }
            }
            #endif
            .navigationDestination(isPresented: $settingsAtLaunch) { SettingsView() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
    }

    /// Matches from the word list, plus an AI lookup when nothing matches exactly.
    private var searchResults: some View {
        let results = WordSearch.results(query, in: items)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return VStack(alignment: .leading, spacing: 0) {
            if results.isEmpty {
                Text("Not in your word list.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
            ForEach(results, id: \.key) { item in
                Button {
                    selected = SelectedWord(
                        token: item.dutch,
                        gloss: .init(form: item.dutch, lemma: item.dutch, english: item.english),
                        sentence: item.examples.first?.dutch ?? "")
                } label: {
                    searchRow(item)
                }
                .buttonStyle(.plain)
                Divider()
            }
            if !WordSearch.hasExactMatch(trimmed, in: items) {
                Button {
                    selected = SelectedWord(token: trimmed, gloss: nil, sentence: "")
                } label: {
                    Label("Look up \u{201C}\(trimmed)\u{201D}", systemImage: "sparkle.magnifyingglass")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .tint(.accent)
                .padding(.top, 16)
                .disabled(KeychainStore.loadKey() == nil)
                Text("Meaning from AI; you can add it to your lessons.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
        }
        .card()
    }

    private func searchRow(_ item: LearningItem) -> some View {
        let state = item.mapState()
        return HStack(spacing: 12) {
            Circle().fill(state.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.dutch).font(.body.weight(.medium))
                Text(item.english).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(state.label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.largeTitle.bold())
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
