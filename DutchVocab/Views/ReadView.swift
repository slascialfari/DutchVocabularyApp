import SwiftData
import SwiftUI

/// S3: short stories and dialogues written from the learner's known words.
struct ReadView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Story.createdAt, order: .reverse) private var stories: [Story]
    @State private var setting: StorySetting = .random
    @State private var format: StoryFormat = .story
    @State private var path: [Story] = []
    private let service = StoryService.shared

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Picker("Setting", selection: $setting) {
                        ForEach(StorySetting.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Format", selection: $format) {
                        ForEach(StoryFormat.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Button {
                        Task {
                            if let story = await service.write(setting: setting, format: format, context: context) {
                                path.append(story)
                            }
                        }
                    } label: {
                        HStack {
                            if service.isWriting { ProgressView().padding(.trailing, 6) }
                            Text(service.isWriting ? "Writing… (about 30 seconds)" : "Write a new \(format.label.lowercased())")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(service.isWriting || KeychainStore.loadKey() == nil)
                    if let error = service.lastError {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("New")
                } footer: {
                    Text(KeychainStore.loadKey() == nil
                         ? "Add your OpenAI key in Settings (Home → gear) to write stories."
                         : "Written mostly from words you marked known, plus a few you're learning.")
                }

                if !stories.isEmpty {
                    Section("Your stories") {
                        ForEach(stories) { story in
                            NavigationLink(value: story) {
                                StoryRow(story: story)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(stories[index]) }
                            try? context.save()
                        }
                    }
                }
            }
            .navigationTitle("Read")
            .navigationDestination(for: Story.self) { StoryView(story: $0) }
            #if DEBUG
            .onAppear {
                // `-openLatestStory`: open the newest story directly (Simulator screenshots).
                if ProcessInfo.processInfo.arguments.contains("-openLatestStory"), let latest = stories.first, path.isEmpty {
                    path.append(latest)
                }
            }
            #endif
        }
    }
}

private struct StoryRow: View {
    let story: Story

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(story.isRead ? Color.clear : Color.accent)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(story.content?.title ?? "Story").font(.headline)
                Text("\(story.format.label) · \(story.setting.label) · \(story.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(story.isRead ? "" : "Unread")
    }
}
