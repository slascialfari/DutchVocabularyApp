import Foundation
import Testing
@testable import DutchVocab

struct TopicTests {
    @Test func randomStorySettingAvoidsRecentOnes() {
        let recent: [StorySetting] = [.baby, .inLaws, .admin, .shopping]
        for _ in 0..<50 {
            let pick = StorySetting.resolved(.random, avoiding: recent)
            #expect(pick != .random && !recent.contains(pick))
        }
        #expect(StorySetting.resolved(.baby, avoiding: recent) == .baby)   // a chosen setting is kept
    }
}
