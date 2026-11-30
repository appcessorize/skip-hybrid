import Testing
import FoundationModels
@testable import AdDetectionKit

struct HybridClassifierTests {
    typealias Classifier = LanguageModelClassifier<SystemLanguageModel>

    @Test func parsesRangesAndSingles() throws {
        #expect(try Classifier.parse("ADS: 4-6, 9", count: 10) == [4, 5, 6, 9])
        #expect(try Classifier.parse("Sure.\nADS: 2–3", count: 5) == [2, 3])
        #expect(try Classifier.parse("ADS: none", count: 5) == [])
    }

    @Test func rejectsSentencesOutsideTheBatch() {
        #expect(throws: (any Error).self) { try Classifier.parse("ADS: 9-12", count: 10) }
        #expect(throws: (any Error).self) { try Classifier.parse("I can't help with that.", count: 10) }
    }

    @Test func keepsOnlyRunsWhenUsedAlone() {
        let flagged: Set<Int> = [1, 4, 5, 6, 9, 10]
        #expect(HybridClassifier<SystemLanguageModel>.runs(in: flagged, atLeast: 3) == [4, 5, 6])
        #expect(HybridClassifier<SystemLanguageModel>.runs(in: flagged, atLeast: 1) == flagged)
    }
}
