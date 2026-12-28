import Foundation
import SwiftData

/// A link added after the app was built: from a word I added to the words it connects to
/// (the shipped core links live in network.json). Kept forever, like the words themselves.
@Model
final class NetworkLink {
    var a: String
    var b: String
    /// `LinkKind` raw value.
    var kind: String
    var reason: String
    /// Made by me ("Link it"), not by the AI.
    var mine: Bool = false
    var createdAt: Date = Date.now

    init(a: String, b: String, kind: String, reason: String, mine: Bool = false) {
        self.a = a
        self.b = b
        self.kind = kind
        self.reason = reason
        self.mine = mine
    }
}
