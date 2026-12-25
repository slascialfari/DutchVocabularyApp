import Foundation
import Testing
@testable import DutchVocab

struct TopicTests {
    @Test func topicsRotateAcrossCalls() throws {
        let defaults = try #require(UserDefaults(suiteName: "TopicTests-\(UUID())"))
        let first = SentenceTopics.next(10, defaults: defaults)
        let second = SentenceTopics.next(10, defaults: defaults)
        #expect(Set(first).count == 10)                    // no repeats inside a lesson
        #expect(Set(first).isDisjoint(with: second))       // the next batch continues the rotation
        #expect(SentenceTopics.next(1, defaults: defaults) == [SentenceTopics.all[0]]) // wraps around
    }

    @Test func randomStorySettingAvoidsRecentOnes() {
        let recent: [StorySetting] = [.baby, .inLaws, .admin, .shopping]
        for _ in 0..<50 {
            let pick = StorySetting.resolved(.random, avoiding: recent)
            #expect(pick != .random && !recent.contains(pick))
        }
        #expect(StorySetting.resolved(.baby, avoiding: recent) == .baby)   // a chosen setting is kept
    }

    @Test func requestsCarryTheirTopic() throws {
        var request = SentenceRequest(key: "zin", item: "de zin", meaning: "sentence", previous: [])
        request.topic = "the weather"
        let json = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        #expect(json.contains("the weather"))
    }
}
