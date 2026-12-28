import SwiftData
import SwiftUI

@main
struct DutchVocabApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [LearningItem.self, SavedText.self, Story.self, NetworkLink.self, LinkMemory.self])
    }
}
