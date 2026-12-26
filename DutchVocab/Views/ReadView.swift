import SwiftData
import SwiftUI

/// S3: short stories and dialogues written from the learner's known words.
struct ReadView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Story.createdAt, order: .reverse) private var stories: [Story]
    @Query private var items: [LearningItem]
    @State private var setting: StorySetting = .random
    @State private var format: StoryFormat = .story
    @State private var path: [Story] = []
    private let service = StoryService.shared

    var body: some View {
        let familiar = StoryService.familiarKeys(items)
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
                            Text(service.isWriting ? "Writing… (about a minute)" : "Write a new \(format.label.lowercased())")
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
                         : "Written at \(ReadingLevel.forFamiliar(familiar.count).rawValue) from your \(familiar.count) green and yellow words, plus a few you're learning. New words are allowed when the text needs them: tap one to add it.")
                }

                if !stories.isEmpty {
                    Section("Your stories") {
                        ForEach(stories) { story in
                            NavigationLink(value: story) {
                                StoryRow(story: story, familiar: familiar)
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
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-openLatestStory"), let latest = stories.first, path.isEmpty {
                    path.append(latest)
                }
                // `-writeStory news`: write a new text in that format and open it.
                if let i = args.firstIndex(of: "-writeStory"), i + 1 < args.count,
                   let format = StoryFormat(rawValue: args[i + 1]) {
                    Task {
                        while service.isWriting { try? await Task.sleep(for: .seconds(1)) }
                        if let story = await service.write(setting: .random, format: format, context: context) {
                            path.append(story)
                        }
                    }
                }
            }
            #endif
        }
    }
}

private struct StoryRow: View {
    let story: Story
    let familiar: Set<String>

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(story.isRead ? Color.clear : Color.accent)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(story.content?.title ?? "Story").font(.headline)
                Text(Self.details(story, familiar: familiar))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(story.isRead ? "" : "Unread")
    }

    /// "News · B1 · 92% familiar · 26 Dec 2026"
    static func details(_ story: Story, familiar: Set<String>) -> String {
        var parts = [story.format.label]
        if let level = story.level { parts.append(level.rawValue) }
        if let share = story.content?.familiarShare(familiar) {
            parts.append("\(Int((share * 100).rounded()))% familiar")
        }
        parts.append(story.createdAt.formatted(date: .abbreviated, time: .omitted))
        return parts.joined(separator: " · ")
    }
}
