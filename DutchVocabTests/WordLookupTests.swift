import Foundation
import Testing
@testable import DutchVocab

struct WordLookupTests {
    @Test func decodesLookupReply() throws {
        let content = #"{"lemma":"opbellen","english":"to call, to phone","kind":"separableVerb","cefr":"A2","theme":"talking & communication"}"#
        let body = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let result: WordLookup.Result = try OpenAIClient.decodeContent(body)
        #expect(result.lemma == "opbellen")
        #expect(ItemKind(rawValue: result.kind) == .separableVerb)
        #expect(Themes.all.contains(result.theme))
    }

    @Test func targetRangeCoversEveryWordOfAnExpression() throws {
        let sentence = "Ik ben op zoek naar mijn sleutels."
        let range = try #require(ReviewView.targetRange("op zoek naar", in: sentence))
        let marked = sentence.split(separator: " ").filter { range.overlaps($0.startIndex..<$0.endIndex) }
        #expect(marked == ["op", "zoek", "naar"])
    }
}
