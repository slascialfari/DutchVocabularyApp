import Foundation
import SwiftData

enum TextType: String, Codable, CaseIterable {
    case easyDutch = "Easy Dutch"
    case news = "News"
    case message = "Message"
    case letter = "Letter"
    case other = "Other"
}

/// A Dutch text the learner imported (S4). Pinned texts are benchmarks shown on Home.
@Model
final class SavedText {
    var title: String
    var type: TextType
    var body: String
    var addedAt: Date
    var isBenchmark: Bool
    /// Last computed share of the text's items the learner knows (0–1).
    var coverage: Double?

    init(title: String, type: TextType, body: String, isBenchmark: Bool = false) {
        self.title = title
        self.type = type
        self.body = body
        self.addedAt = .now
        self.isBenchmark = isBenchmark
        self.coverage = nil
    }
}
