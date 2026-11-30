import Foundation
import TranscriptionBenchKit

/// Classifies transcript sentences as advertisement or not, then merges
/// contiguous positives into ad blocks.
///
/// Timing is never requested from, or adjusted by, the classifier.
public struct AdDetector: Sendable {

    public let client: any SentenceClassifier
    /// Noul probability at or above which a sentence counts as an ad.
    public let threshold: Double
    /// Sentences per HTTP call. Batching keeps a 50-minute episode from
    /// becoming hundreds of round trips.
    public let batchSize: Int
    /// Bridge a gap of this many non-ad sentences inside an ad block, so one
    /// misread line does not split a single read into two.
    public let bridgeGap: Int

    /// Defaults measured against ground truth on a 57-minute episode
    /// (see DECISIONS.md): batch 150 cuts the call count from 32 to 6 and the
    /// token bill by 72% with no loss of accuracy, and bridgeGap 4 recovers
    /// the ~22s of mid-block gaps that a gap of 1 was splitting.
    /// Widens a confirmed ad block backwards to catch the lead-in.
    ///
    /// Ad reads open with a segue that contains no brand, code or CTA, so those
    /// sentences score near zero and the block starts late (measured: 15s on a
    /// pre-roll, 19s on a post-roll). This walks back from a confirmed start
    /// through preceding sentences, stopping at a silence gap large enough to
    /// look like the DAI splice point.
    ///
    /// Timing still comes only from native sentence starts. Nothing is invented.
    ///
    /// NOT free. Measured at n=3 (see DECISIONS.md):
    ///
    ///     off                      P97.1  R84.2  F90.2   11.4s wrongly skipped
    ///     gap>=0.25 max30  (this)  P96.3  R87.2  F91.4   14.7s
    ///     gap>=0.50 max30          P94.2  R90.0  F92.0   26.4s
    ///     gap>=0.80 max30          P93.5  R91.8  F92.6   32.4s
    ///
    /// Higher F1 is available but costs precision, and precision is what stops
    /// real content being cut. `.conservative` is the best recall-per-second-
    /// skipped ratio: +3.0 recall for +3.3s.
    public struct BackExtension: Sendable, Equatable {
        /// Stop walking back when the silence before a sentence is at least this.
        public let spliceGapSeconds: Double
        /// Never extend a block start earlier than this.
        public let maxSeconds: Double

        public init(spliceGapSeconds: Double, maxSeconds: Double) {
            self.spliceGapSeconds = spliceGapSeconds
            self.maxSeconds = maxSeconds
        }

        /// +3.0 recall for +3.3s wrongly skipped. The default.
        public static let conservative = BackExtension(spliceGapSeconds: 0.25, maxSeconds: 30)
        /// +5.8 recall for +15.0s wrongly skipped. Prefer only if leftover ad
        /// audio annoys users more than clipped content does.
        public static let aggressive   = BackExtension(spliceGapSeconds: 0.50, maxSeconds: 30)
    }

    /// `nil` disables back-extension entirely.
    public let backExtension: BackExtension?

    public init(client: any SentenceClassifier, threshold: Double = 0.6, batchSize: Int = 150,
                bridgeGap: Int = 4, backExtension: BackExtension? = .conservative) {
        self.backExtension = backExtension
        self.client = client
        self.threshold = threshold
        self.batchSize = batchSize
        self.bridgeGap = bridgeGap
    }

    /// Stated once per call, in `state`, not per question.
    private static let guide = """
        You are labelling a podcast transcript. \
        AD = paid promotion: a brand plus a call to action, a promo code, a \
        discount, free trial or pricing, an app-store mention, sponsorship \
        wording ("brought to you by", "sponsored by"), a legal disclaimer \
        ("terms apply"), or an ad-break transition ("we'll be right back"). \
        NOT AD = editorial content: hosts talking, interviewing, telling a \
        story, bantering, or reporting news. The show promoting its OWN \
        patreon, merchandise, social media or back catalogue is NOT an ad.
        """

    public func detect(
        segments: [PresentationSegment],
        onProgress: @Sendable (Int, Int) -> Void = { _, _ in }
    ) async throws -> AdDetectionResult {

        let start = Date()
        guard !segments.isEmpty else {
            return AdDetectionResult(ads: [], verdicts: [], elapsedSeconds: 0,
                                     apiCalls: 0, inputTokens: 0, outputTokens: 0,
                                     threshold: threshold, model: client.model)
        }

        var verdicts: [SentenceVerdict] = []
        var calls = 0, inTok = 0, outTok = 0
        var model = client.model

        // A small on-device model has a small context window, so the
        // classifier may ask for smaller batches than the cloud default.
        let size = max(1, client.preferredBatchSize ?? batchSize)
        let batches = stride(from: 0, to: segments.count, by: size).map {
            Array(segments[$0..<min($0 + size, segments.count)])
        }

        for (bi, batch) in batches.enumerated() {
            // Stable ids within the call; index-based so they map straight back.
            let items = batch.enumerated().map { i, s in
                (id: "s\(i)",
                 at: TimestampFormatter.simple(s.startSeconds),
                 text: s.text)
            }

            let (answers, usage, sources) = try await client.classifyWithSources(
                sentences: items, guide: Self.guide)

            calls += 1
            inTok += usage.inputTokens
            outTok += usage.outputTokens
            model = usage.model

            for (i, seg) in batch.enumerated() {
                let noul = answers["s\(i)"] ?? 0
                verdicts.append(SentenceVerdict(
                    id: seg.id, startSeconds: seg.startSeconds,
                    endSeconds: seg.endSeconds, text: seg.text, noul: noul,
                    source: sources["s\(i)"] ?? usage.model))
            }
            onProgress(bi + 1, batches.count)
        }

        return AdDetectionResult(
            ads: blocks(from: verdicts),
            verdicts: verdicts,
            elapsedSeconds: Date().timeIntervalSince(start),
            apiCalls: calls, inputTokens: inTok, outputTokens: outTok,
            threshold: threshold, model: model)
    }

    /// Ad blocks for a run of verdicts that are contiguous in time: merge,
    /// bridge, then back-extend. Public so a caller that classifies an episode
    /// window by window can rebuild blocks across windows (`AdTimeline`).
    public func blocks(from verdicts: [SentenceVerdict]) -> [AdSegment] {
        extend(merge(verdicts), over: verdicts)
    }

    /// Merges runs of ad-positive sentences into blocks. Block boundaries are
    /// the native start of the first sentence and native end of the last.
    private func merge(_ verdicts: [SentenceVerdict]) -> [AdSegment] {
        var blocks: [[SentenceVerdict]] = []
        var current: [SentenceVerdict] = []
        var gap = 0

        for v in verdicts {
            if v.noul >= threshold {
                current.append(v); gap = 0
            } else if !current.isEmpty {
                gap += 1
                if gap > bridgeGap {
                    blocks.append(current); current = []; gap = 0
                } else {
                    current.append(v)   // bridged; trimmed below
                }
            }
        }
        if !current.isEmpty { blocks.append(current) }

        return blocks.compactMap { block in
            // Trim any bridged non-ad sentences off the ends.
            var b = block
            while let f = b.first, f.noul < threshold { b.removeFirst() }
            while let l = b.last,  l.noul < threshold { b.removeLast() }
            guard !b.isEmpty else { return nil }

            let positives = b.filter { $0.noul >= threshold }
            return AdSegment(
                startSeconds: b.map(\.startSeconds).min() ?? 0,
                endSeconds:   b.map(\.endSeconds).max() ?? 0,
                text: b.map(\.text).joined(separator: " "),
                confidence: positives.isEmpty ? 0
                    : positives.map(\.noul).reduce(0,+) / Double(positives.count),
                sourceSegmentIDs: b.map(\.id))
        }
    }

    /// Walks each block's start backwards to the splice point. No-op when
    /// `backExtension` is nil.
    private func extend(_ ads: [AdSegment], over verdicts: [SentenceVerdict]) -> [AdSegment] {
        guard let cfg = backExtension, !ads.isEmpty, !verdicts.isEmpty else { return ads }

        var widened: [AdSegment] = []
        for ad in ads {
            guard var i = verdicts.firstIndex(where: { $0.startSeconds >= ad.startSeconds - 1e-6 })
            else { widened.append(ad); continue }

            let origin = i
            while i > 0 {
                let prev = verdicts[i - 1]
                let gap = verdicts[i].startSeconds - prev.endSeconds
                if gap >= cfg.spliceGapSeconds { break }              // splice point
                if ad.startSeconds - prev.startSeconds > cfg.maxSeconds { break }
                i -= 1
            }
            guard i < origin else { widened.append(ad); continue }

            let added = Array(verdicts[i..<origin])
            widened.append(AdSegment(
                id: ad.id,
                startSeconds: verdicts[i].startSeconds,   // native sentence start
                endSeconds: ad.endSeconds,
                text: (added.map(\.text) + [ad.text]).joined(separator: " "),
                confidence: ad.confidence,
                sourceSegmentIDs: added.map(\.id) + ad.sourceSegmentIDs))
        }

        // Extension can make neighbours touch; coalesce.
        var out: [AdSegment] = []
        for ad in widened.sorted(by: { $0.startSeconds < $1.startSeconds }) {
            if let last = out.last, ad.startSeconds <= last.endSeconds {
                out[out.count - 1] = AdSegment(
                    id: last.id,
                    startSeconds: last.startSeconds,
                    endSeconds: max(last.endSeconds, ad.endSeconds),
                    text: last.text + " " + ad.text,
                    confidence: max(last.confidence, ad.confidence),
                    sourceSegmentIDs: last.sourceSegmentIDs + ad.sourceSegmentIDs)
            } else { out.append(ad) }
        }
        return out
    }

}
