import SwiftData
import SwiftUI

struct HomeView: View {
    var openCheck: () -> Void

    @Query private var items: [LearningItem]

    private var checked: Int { items.filter { $0.status != .unseen }.count }
    private var learning: Int { items.filter { $0.status == .learning }.count }
    private var known: Int { items.filter { $0.status == .known || $0.status == .mastered }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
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
                        .buttonStyle(.borderedProminent)
                        .tint(.accent)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("Your vocabulary")
                        HStack(spacing: 24) {
                            stat(known, "Known")
                            stat(learning, "To learn")
                        }
                        Text("Daily reviews of the items to learn arrive in the next update.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .card()
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Goedemorgen")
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
