import Foundation
import Testing
import TranscriptionBenchKit
@testable import AdDetectionKit

@Suite struct AdTimelineTests {

    let detector = AdDetector(client: JevClient(apiKey: ""), backExtension: nil)

    func v(_ s: Double, _ e: Double, _ p: Double) -> SentenceVerdict {
        SentenceVerdict(id: UUID(), startSeconds: s, endSeconds: e, text: "x", noul: p)
    }

    @Test func planShortFirstThenFiveMinutes() {
        let w = AdTimeline.plan(duration: 600)
        #expect(w.map(\.start) == [0, 90, 390])
        #expect(w.map(\.end) == [90, 390, 600])
    }

    @Test func planFoldsShortTail() {
        let w = AdTimeline.plan(duration: 400)
        #expect(w.map(\.end) == [90, 400])
    }

    @Test func planShorterThanFirstWindow() {
        #expect(AdTimeline.plan(duration: 40).map(\.end) == [40])
        #expect(AdTimeline.plan(duration: 0).isEmpty)
    }

    @Test func overlapPadsAudioNotOwnership() {
        let w = AdTimeline.plan(duration: 600)[1]
        #expect(w.audioStart == 75 && w.audioEnd == 405)
        let segs = [80.0, 90, 200, 389.9, 390].map {
            PresentationSegment(sourceUnitIDs: [], text: "", startSeconds: $0, endSeconds: $0 + 3)
        }
        #expect(AdTimeline.owned(segs, by: w).map(\.startSeconds) == [90, 200, 389.9])
    }

    @Test func mergesAcrossContiguousWindows() {
        var t = AdTimeline(windows: AdTimeline.plan(duration: 600))
        t.record(window: 0, verdicts: [v(80, 85, 0.9), v(85, 89.5, 0.9)])
        t.record(window: 1, verdicts: [v(90, 95, 0.9), v(95, 100, 0.1), v(100, 105, 0.1),
                                       v(105, 110, 0.1), v(110, 115, 0.1), v(115, 120, 0.1)])
        let b = t.blocks(using: detector)
        #expect(b.count == 1)
        #expect(b[0].startSeconds == 80 && b[0].endSeconds == 95)
    }

    @Test func neverBridgesAnUnanalysedGap() {
        var t = AdTimeline(windows: AdTimeline.plan(duration: 1200))
        t.record(window: 0, verdicts: [v(85, 89, 0.9)])
        t.record(window: 2, verdicts: [v(390, 395, 0.9)])   // window 1 not done
        let b = t.blocks(using: detector)
        #expect(b.count == 2)
    }

    @Test func pendingStartsAtPlayhead() {
        var t = AdTimeline(windows: AdTimeline.plan(duration: 1200))
        t.record(window: 0, verdicts: [])
        #expect(t.pending(from: 400).map(\.id) == [2, 3, 4, 1])
        #expect(t.coveredSeconds == 90)
    }

    @Test func replanKeepsUnchangedWindows() {
        var t = AdTimeline(windows: AdTimeline.plan(duration: 3600))
        t.record(window: 0, verdicts: [v(1, 2, 0.9)])
        t.record(window: 3, verdicts: [v(700, 702, 0.9)])
        t.replan(duration: 1000)
        #expect(t.isDone(0))
        #expect(!t.isDone(3))   // 690–990 became 690–1000
    }
}
