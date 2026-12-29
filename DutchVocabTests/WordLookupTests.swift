import Foundation
import Testing
@testable import DutchVocab

struct WordLookupTests {
    @Test func decodesLookupReply() throws {
        let content = #"{"lemma":"opbellen","english":"to call, to phone","meanings":["to call"],"expression":"","expressionEnglish":"","kind":"separableVerb","cefr":"A2","theme":"talking & communication"}"#
        let body = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let result: WordLookup.Result = try OpenAIClient.decodeContent(body)
        #expect(result.lemma == "opbellen")
        #expect(ItemKind(rawValue: result.kind) == .separableVerb)
        #expect(Themes.all.contains(result.theme))
    }

    @Test func showsTheExpressionOnlyWhenItIsMoreThanTheWord() {
        func result(_ lemma: String, _ expression: String, meanings: [String] = []) -> WordLookup.Result {
            WordLookup.Result(lemma: lemma, english: "", meanings: meanings, expression: expression,
                              expressionEnglish: "", kind: "word", cefr: "A2", theme: Themes.all[0])
        }
        #expect(result("de zin", "zin hebben in").shownExpression == "zin hebben in")
        #expect(result("de zin", "").shownExpression == nil)
        #expect(result("de zin", "zin").shownExpression == nil)
        #expect(result("opbellen", " opbellen ").shownExpression == nil)
        // The "in this sentence" line only when it adds something.
        #expect(result("de zin", "zin hebben in").showsMeaningHere)
        #expect(result("de zin", "", meanings: ["sense", "sentence"]).showsMeaningHere)
        #expect(!result("de trein", "", meanings: ["train"]).showsMeaningHere)
    }

    @Test func targetRangeCoversEveryWordOfAnExpression() throws {
        let sentence = "Ik ben op zoek naar mijn sleutels."
        let range = try #require(ReviewView.targetRange("op zoek naar", in: sentence))
        let marked = sentence.split(separator: " ").filter { range.overlaps($0.startIndex..<$0.endIndex) }
        #expect(marked == ["op", "zoek", "naar"])
    }
}

@MainActor
struct ExplainTests {
    @Test func offeredForEverythingButPlainWords() {
        func item(_ kind: ItemKind) -> LearningItem {
            LearningItem(key: "x", dutch: "x", english: "", kind: kind, cefr: "A1", frequencyRank: 1)
        }
        #expect(!ExplainService.offers(item(.word)))
        #expect(ExplainService.offers(item(.expression)))
        #expect(ExplainService.offers(item(.separableVerb)))
        #expect(ExplainService.offers(item(.particle)))
    }

    @Test func decodesExplanation() throws {
        let content = #"{"literal":"for each other","why":"Things are arranged.","contrast":"","hook":"Tickets sorted."}"#
        let body = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let result: ItemExplanation = try OpenAIClient.decodeContent(body)
        #expect(result.literal == "for each other" && result.contrast.isEmpty)
    }
}
