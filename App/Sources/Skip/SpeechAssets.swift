import Foundation
@preconcurrency import Speech

/// Makes sure Apple's on-device English dictation model is installed.
///
/// The Lab's benchmark adapter deliberately never downloads it (it reports
/// "supported, not installed" instead), so the listening app asks the system
/// for it once, up front. The system owns the download; nothing about the
/// audio leaves the phone.
enum SpeechAssets {

    enum Failure: LocalizedError {
        case unsupported
        var errorDescription: String? {
            "On-device speech recognition isn't available here. Ad detection needs a real iPhone on iOS 26."
        }
    }

    static func ensureInstalled() async throws {
        let locale = Locale(identifier: "en-US")
        let tag = locale.identifier(.bcp47)

        let supported = await DictationTranscriber.supportedLocales
        guard supported.contains(where: { $0.identifier(.bcp47) == tag }) else {
            throw Failure.unsupported
        }
        let installed = await DictationTranscriber.installedLocales
        if installed.contains(where: { $0.identifier(.bcp47) == tag }) { return }

        let module = DictationTranscriber(locale: locale, preset: .timeIndexedLongDictation)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
    }
}
