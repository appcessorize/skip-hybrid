import Foundation
import PodcastDirectoryKit
import AdDetectionKit
import FoundationModels
import FirebaseAILogic

/// Listener preferences, read from anywhere (the engine reads them off the
/// main actor). Views bind the same keys with `@AppStorage`.
enum Settings {
    static let autoSkipKey = "autoSkip"
    static let catchLeadInKey = "catchLeadIn"

    static var autoSkip: Bool { UserDefaults.standard.object(forKey: autoSkipKey) as? Bool ?? true }
    /// Widen each ad block back to its lead-in. +3.0 recall for ~3 s of
    /// content wrongly skipped per episode (DECISIONS.md).
    static var catchLeadIn: Bool { UserDefaults.standard.object(forKey: catchLeadInKey) as? Bool ?? true }

    static let detectionModeKey = "detectionMode"
    /// Where ads are detected: on the iPhone first with Gemini confirming
    /// (auto), only on the iPhone, or only in the cloud.
    static var detectionMode: DetectionMode {
        DetectionMode(rawValue: UserDefaults.standard.string(forKey: detectionModeKey) ?? "") ?? .auto
    }
}

typealias DetectionMode = HybridClassifier<GeminiLanguageModel>.Mode

/// The two models behind ad detection, both used through Apple's Foundation
/// Models framework: Apple's on-device model, and Gemini in the cloud through
/// Firebase AI Logic.
enum AdModels {
    /// The cloud half. Fast and cheap: it only confirms what the phone flagged.
    static let cloudModelName = "gemini-3.5-flash-lite"

    static func classifier(mode: DetectionMode = Settings.detectionMode) -> HybridClassifier<GeminiLanguageModel> {
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        return HybridClassifier(
            mode: mode,
            cloud: ai.geminiLanguageModel(name: cloudModelName),
            cloudName: cloudModelName,
            onEscalation: { e in
                print("[Skip] hybrid: \(e.sentences) sentences · \(e.reason)")
            })
    }

    /// Nil when the on-device model can be used right now; otherwise why not.
    static var onDeviceUnavailableReason: String? {
        HybridClassifier<GeminiLanguageModel>.onDeviceUnavailableReason
    }
}

let podcastIndex = PodcastIndexClient(key: Secrets.podcastIndexKey, secret: Secrets.podcastIndexSecret)

func clock(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "--:--" }
    let t = Int(s), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
