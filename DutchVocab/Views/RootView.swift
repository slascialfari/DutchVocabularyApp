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
            Tab("Review", systemImage: "arrow.trianglehead.2.clockwise", value: AppTab.review) {
                ReviewView()
            }
            Tab("Texts", systemImage: "doc.text", value: AppTab.texts) {
                PlaceholderScreen(title: "Texts", message: "Import Dutch texts and pin benchmarks (S4).")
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
        .modelContainer(for: [LearningItem.self, SavedText.self], inMemory: true)
}
