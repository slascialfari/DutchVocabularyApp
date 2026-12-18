import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house") {
                PlaceholderScreen(title: "Goedemorgen", message: "Today's review and benchmarks will appear here.")
            }
            Tab("Check", systemImage: "rectangle.on.rectangle") {
                PlaceholderScreen(title: "Check", message: "Flashcards to map what you already know (S1).")
            }
            Tab("Review", systemImage: "arrow.trianglehead.2.clockwise") {
                PlaceholderScreen(title: "Review", message: "Daily spaced-repetition reviews (S2).")
            }
            Tab("Texts", systemImage: "doc.text") {
                PlaceholderScreen(title: "Texts", message: "Import Dutch texts and pin benchmarks (S4).")
            }
            Tab("Progress", systemImage: "chart.bar") {
                PlaceholderScreen(title: "Progress", message: "Your vocabulary and coverage over time.")
            }
        }
        .tint(.accent)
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

extension Color {
    /// Burnt orange from the prototype (#C2410C).
    static let accent = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
}

#Preview {
    RootView()
}
