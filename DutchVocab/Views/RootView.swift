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
        if args.contains("-openProgress") { return .progress }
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
                KnowledgeMapView()
            }
        }
        .tint(.accent)
        .task {
            do {
                try SeedImporter.importIfNeeded(into: context)
                FrequencyTable.rebaseIfNeeded(in: context)
                #if DEBUG
                // Simulator only: take the key from the launch environment (SIMCTL_CHILD_OPENAI_API_KEY).
                if KeychainStore.loadKey() == nil,
                   let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty {
                    KeychainStore.saveKey(key)
                }
                // `-demoAdded`: five words added from a story (meaning only; level, type and theme come later).
                if ProcessInfo.processInfo.arguments.contains("-demoAdded") {
                    let words = [("de zorgverzekering", "health insurance"), ("het paspoort", "passport"),
                                 ("de toestemming", "permission"), ("het nachtje", "a night (away)"),
                                 ("ergens van uitgaan", "to assume something")]
                    for (dutch, english) in words where (try? context.fetch(FetchDescriptor<LearningItem>(
                        predicate: #Predicate { $0.key == dutch })))?.isEmpty ?? true {
                        let item = LearningItem(key: dutch, dutch: dutch, english: english, kind: .word, cefr: "–",
                                                frequencyRank: FrequencyTable.shared.rank(dutch),
                                                checkOrder: LearningItem.userAddedCheckOrder)
                        item.isUserAdded = true
                        context.insert(item)
                        item.markNotKnown()
                    }
                    try context.save()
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
                // `-demoMap`: a varied history over the first 1,000 cards, for the progress map (Simulator only).
                if ProcessInfo.processInfo.arguments.contains("-demoMap") {
                    var first = FetchDescriptor<LearningItem>(sortBy: [SortDescriptor(\.checkOrder)])
                    first.fetchLimit = 1000
                    let day: TimeInterval = 86_400
                    for item in try context.fetch(first) where item.status == .unseen {
                        let ago = { (days: Double) in Date.now.addingTimeInterval(-days * day) }
                        switch ReviewScheduler.stableHash(item.key) % 10 {
                        case 0, 1, 2: item.applyCheck(.known, now: ago(5))                      // not proven yet
                        case 3, 4: item.applyCheck(.known, now: ago(60)); item.applyReview(.yes, now: ago(20))
                        case 5: item.applyCheck(.unknown, now: ago(3))                          // not known
                        case 6: item.applyCheck(.unknown, now: ago(10)); item.applyReview(.almost, now: ago(9))
                        case 7: item.applyCheck(.unknown, now: ago(3)); item.applyReview(.yes, now: ago(1))
                        case 8:
                            item.applyCheck(.known, now: ago(200)); item.applyReview(.yes, now: ago(150))
                            item.applyReview(.yes, now: ago(100))
                        default: item.applyCheck(.unknown, now: ago(2)); item.applyReview(.no, now: ago(1))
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
                StoryService.removeTextsWithoutLevel(in: context)
                // Write fresh sentences for today's reviews in the background.
                let lessons = LessonPlanner.today(in: context).lessons(size: LessonSettings.size)
                await SentenceService.shared.prepare(lessons.prefix(2).flatMap { $0 }, context: context)
                // Keep one unread story ready in Read.
                await StoryService.shared.prepareIfNeeded(context: context)
                // Words I added without a level, type or theme get one (AI lookup, one by one).
                await WordLookup.shared.enrichUserWords(in: context)
            } catch {
                assertionFailure("Seed import failed: \(error)")
            }
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [LearningItem.self, SavedText.self, Story.self], inMemory: true)
}
