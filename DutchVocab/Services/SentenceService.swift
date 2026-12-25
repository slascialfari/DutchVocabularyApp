import Foundation
import Observation
import SwiftData

/// Prepares a fresh AI sentence for each card due for review, in the background.
@MainActor
@Observable
final class SentenceService {
    static let shared = SentenceService()

    private(set) var isGenerating = false
    private(set) var lastError: String?

    static let chunkSize = 10

    /// Items waiting for a sentence; picked up by the running generation loop.
    private var pending: [LearningItem] = []

    /// Generates sentences for the given items that don't have one yet. Safe to call often:
    /// items requested while a batch is running are queued and generated right after it.
    func prepare(_ items: [LearningItem], context: ModelContext) async {
        guard let key = KeychainStore.loadKey() else { return }
        pending.append(contentsOf: items.filter { $0.nextExample == nil })
        guard !isGenerating else { return }

        isGenerating = true
        defer { isGenerating = false }
        while !pending.isEmpty {
            var seen = Set<String>()
            let batch = pending.filter { $0.nextExample == nil && seen.insert($0.key).inserted }
            pending = []
            if !batch.isEmpty {
                await generate(batch, key: key, context: context)
            }
        }
    }

    private func generate(_ todo: [LearningItem], key: String, context: ModelContext) async {
        let requests = zip(todo, SentenceTopics.next(todo.count)).map { item, topic in
            var request = item.sentenceRequest
            request.topic = topic
            return request
        }
        let chunks = stride(from: 0, to: requests.count, by: Self.chunkSize).map {
            Array(requests[$0..<min($0 + Self.chunkSize, requests.count)])
        }
        let byKey = Dictionary(todo.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        var failure: Error?
        await withTaskGroup(of: Result<[GeneratedSentence], Error>.self) { group in
            for chunk in chunks {
                group.addTask {
                    do { return .success(try await OpenAIClient.freshSentences(for: chunk, key: key)) }
                    catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let sentences):
                    for sentence in sentences {
                        byKey[sentence.key]?.nextExample = GeneratedExample(
                            dutch: sentence.dutch, english: sentence.english, target: sentence.target)
                    }
                    try? context.save()
                case .failure(let error):
                    failure = error
                }
            }
        }
        lastError = failure?.localizedDescription
    }
}

extension LearningItem {
    var sentenceRequest: SentenceRequest {
        // Everything the learner has already seen for this item, so the new sentence differs.
        let seen = Array(Set(pastSentences + examples.prefix(1).map(\.dutch)))
        return SentenceRequest(key: key, item: dutch, meaning: english, previous: seen)
    }
}
