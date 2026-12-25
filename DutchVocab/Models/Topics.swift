import Foundation

/// Everyday themes for fresh sentences, handed out in rotation so lessons don't all
/// circle one subject (they kept drifting to the baby).
enum SentenceTopics {
    static let all = [
        "work and colleagues",
        "food and cooking",
        "the weather",
        "the train, bike or car",
        "neighbours and the street",
        "friends and going out",
        "the doctor or pharmacy",
        "the gemeente, letters and admin",
        "hobbies and sport",
        "holidays and travel",
        "the house and repairs",
        "the news and the world",
        "the partner's parents and family",
        "the supermarket and shops",
        "money and the bank",
        "phones, apps and the computer",
        "plans for the weekend",
        "feelings and moods",
        "a café or restaurant",
        "the baby and being a parent",
    ]

    static let cursorKey = "sentenceTopicCursor"

    /// The next `count` topics in rotation; the position is remembered between launches.
    static func next(_ count: Int, defaults: UserDefaults = .standard) -> [String] {
        let start = defaults.integer(forKey: cursorKey)
        defaults.set((start + count) % all.count, forKey: cursorKey)
        return (0..<count).map { all[(start + $0) % all.count] }
    }
}
