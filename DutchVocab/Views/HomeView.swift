import SwiftData
import SwiftUI

struct HomeView: View {
    var openCheck: () -> Void
    var openReview: () -> Void

    @Query private var items: [LearningItem]
    @State private var showPlacement = ProcessInfo.processInfo.arguments.contains("-openPlacement")
    @AppStorage(LessonSettings.storageKey) private var lessonSize = LessonSettings.defaultSize
    @AppStorage(LessonSettings.newPerDayKey) private var newPerDay = LessonSettings.defaultNewPerDay
    @AppStorage(LessonSettings.spotChecksKey) private var spotChecksPerDay = LessonSettings.defaultSpotChecks

    private var checked: Int { items.filter { $0.status != .unseen }.count }
    private var learning: Int { items.filter { $0.status == .learning }.count }
    private var plan: DailyPlan { LessonPlanner.plan(items, newPerDay: newPerDay, spotChecksPerDay: spotChecksPerDay) }
    private var known: Int { items.filter { $0.status == .known }.count }
    private var mastered: Int { items.filter { $0.status == .mastered }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        let plan = self.plan
                        let lessons = plan.lessons(size: lessonSize).count
                        sectionTitle("Today")
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(lessons)").font(.system(size: 44, weight: .bold))
                            Text(lessons == 1 ? "lesson" : "lessons").foregroundStyle(.secondary)
                        }
                        if lessons > 0 {
                            Text("\(plan.cardCount) cards: \(plan.reviews.count) to review, \(plan.new.count) new"
                                 + (plan.spotChecks.isEmpty ? "" : ", \(plan.spotChecks.count) spot \(plan.spotChecks.count == 1 ? "check" : "checks")"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button(action: openReview) {
                                Text("Start lesson")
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
                                 ? "Mark words \"Not sure\" or \"Don't know\" in Check to start your lessons."
                                 : plan.extraNew.isEmpty
                                    ? "All done for today. Cards come back when they're due."
                                    : "All done for today. \(plan.extraNew.count) new words are waiting; an extra lesson is available in Lessons.")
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
                        Button(action: openCheck) {
                            Text(checked == 0 ? "Start check" : "Continue check")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(.accent)
                        // Worth it while a big part of the list is unchecked.
                        if items.count - checked > 200 {
                            Button {
                                showPlacement = true
                            } label: {
                                Label("Quick placement test · 5 min", systemImage: "wand.and.stars")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .tint(.accent)
                            Text("Skip the words you already know: about 40 cards from easy to rare.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Goedemorgen")
            .sheet(isPresented: $showPlacement) { PlacementView() }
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
