import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case home, check, review, texts, progress
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    /// `-openCheck` / `-openReview` launch arguments open that tab directly (used for Simulator screenshots).
    @State private var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-openCheck") { return .check }
        if args.contains("-openReview") { return .review }
        if args.contains("-openRead") { return .texts }
        return .home
    }()

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView(openCheck: { tab = .check }, openReview: { tab = .review })
            }
            Tab("Check", systemImage: "rectangle.on.rectangle", value: AppTab.check) {
                CheckView()
            }
            Tab("Lessons", systemImage: "arrow.trianglehead.2.clockwise", value: AppTab.review) {
                ReviewView()
            }
            Tab("Read", systemImage: "book", value: AppTab.texts) {
                ReadView()
            }
            Tab("Progress", systemImage: "chart.bar", value: AppTab.progress) {
                PlaceholderScreen(title: "Progress", message: "Your vocabulary and coverage over time.")
            }
        }
        .tint(.accent)
        .task {
            do {
                try SeedImporter.importIfNeeded(into: context)
                #if DEBUG
                // Simulator only: take the key from the launch environment (SIMCTL_CHILD_OPENAI_API_KEY).
                if KeychainStore.loadKey() == nil,
                   let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty {
                    KeychainStore.saveKey(key)
                }
                // `-demoKnown`: mark the first 250 unchecked cards known and practise 3 learning words (Simulator only).
                if ProcessInfo.processInfo.arguments.contains("-demoKnown") {
                    var first = FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)])
                    first.fetchLimit = 260
                    let batch = try context.fetch(first).filter { $0.status == .unseen }
                    for (i, item) in batch.enumerated() {
                        if i % 80 == 79 {
                            item.applyCheck(.unknown, now: .now.addingTimeInterval(-86_400))
                            item.applyReview(.almost, now: .now.addingTimeInterval(-86_400))
                        } else {
                            // Checked 40 days ago, so their first spot checks are due now.
                            item.applyCheck(.known, now: .now.addingTimeInterval(-40 * 86_400))
                        }
                    }
                    try context.save()
                }
                // `-demoReview`: mark the first 12 cards "Don't know" so Review has content (Simulator only).
                if ProcessInfo.processInfo.arguments.contains("-demoReview") {
                    var first = FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)])
                    first.fetchLimit = 12
                    for item in try context.fetch(first) where item.status == .unseen {
                        item.applyCheck(.unknown, now: .now.addingTimeInterval(-60))
                    }
                    try context.save()
                }
                #endif
                // Known words from before spot checks existed get a first test date (S6).
                ReviewScheduler.scheduleUntestedKnown(in: context)
                // Write fresh sentences for today's reviews in the background.
                let lessons = LessonPlanner.today(in: context).lessons(size: LessonSettings.size)
                await SentenceService.shared.prepare(lessons.prefix(2).flatMap { $0 }, context: context)
                // Keep one unread story ready in Read.
                await StoryService.shared.prepareIfNeeded(context: context)
            } catch {
                assertionFailure("Seed import failed: \(error)")
            }
        }
    }
}

private struct PlaceholderScreen: View {
    let title: String
    let message: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text(message))
                .navigationTitle(title)
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [LearningItem.self, SavedText.self, Story.self], inMemory: true)
}
