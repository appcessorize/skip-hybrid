import Foundation
import AdDetectionKit
import TranscriptionBenchKit

/// `-hybridSelfTest`: runs a short made-up transcript through each detection
/// mode and prints who judged what. Checks Firebase AI Logic, App Check and
/// the on-device model without needing an episode.
enum HybridSelfTest {
    static let lines = [
        "So that was the moment the whole investigation changed direction.",
        "And we'll get to what the detectives found in just a minute.",
        "This episode is brought to you by Northwind Mattresses.",
        "Right now you can get twenty percent off your first order.",
        "Just go to northwind dot com slash podcast and use the code SLEEP at checkout.",
        "That's northwind dot com slash podcast, terms and conditions apply.",
        "OK, so back to the story.",
        "The police arrived at the house a little after nine that night.",
        "Her sister told us she had never seen the car before.",
    ]

    static func runIfAsked() {
        guard CommandLine.arguments.contains("-hybridSelfTest") else { return }
        Task.detached {
            print("[Skip] selftest on-device: \(AdModels.onDeviceUnavailableReason ?? "available")")
            var t = 0.0
            let segments = lines.map { text -> PresentationSegment in
                defer { t += 4 }
                return PresentationSegment(sourceUnitIDs: [], text: text, startSeconds: t, endSeconds: t + 3.8)
            }
            for mode in DetectionMode.allCases {
                let detector = AdDetector(client: AdModels.classifier(mode: mode), backExtension: nil)
                let start = Date()
                do {
                    let r = try await detector.detect(segments: segments)
                    let marks = r.verdicts.map { "\($0.noul >= 0.6 ? "AD" : "--")@\($0.source ?? "?")" }
                    print("[Skip] selftest \(mode.rawValue) \(String(format: "%.1fs", Date().timeIntervalSince(start))): \(marks.joined(separator: " "))")
                } catch {
                    print("[Skip] selftest \(mode.rawValue) FAILED: \(error)")
                }
            }
            print("[Skip] selftest done")
        }
    }
}
