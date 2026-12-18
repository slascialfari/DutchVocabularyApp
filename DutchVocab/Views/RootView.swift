import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case home, check, review, texts, progress
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    /// `-openCheck` launch argument opens the Check tab directly (used for Simulator screenshots).
    @State private var tab: AppTab = ProcessInfo.processInfo.arguments.contains("-openCheck") ? .check : .home

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView(openCheck: { tab = .check })
            }
            Tab("Check", systemImage: "rectangle.on.rectangle", value: AppTab.check) {
                CheckView()
            }
            Tab("Review", systemImage: "arrow.trianglehead.2.clockwise", value: AppTab.review) {
                PlaceholderScreen(title: "Review", message: "Daily spaced-repetition reviews (S2).")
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
