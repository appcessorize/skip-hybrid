import Foundation

public enum EngineAvailability: Codable, Sendable, Equatable {
    case available
    /// Engine is supported but its language asset is not installed locally.
    /// We report this; we never trigger a download.
    case supportedNotInstalled(detail: String)
    case unsupported(reason: String)
    case modelMissing(detail: String)
    case modelIntegrityFailure(detail: String)

    public var isAvailable: Bool { self == .available }

    public var shortStatus: String {
        switch self {
        case .available:                  return "Available"
        case .supportedNotInstalled:      return "Asset not installed"
        case .unsupported:                return "Unsupported"
        case .modelMissing:               return "Model missing"
        case .modelIntegrityFailure:      return "Integrity failure"
        }
    }

    public var detailText: String? {
        switch self {
        case .available: return nil
        case .supportedNotInstalled(let d), .unsupported(let d),
             .modelMissing(let d), .modelIntegrityFailure(let d):
            return d
        }
    }
}

public struct EngineConfigurationSnapshot: Codable, Sendable, Equatable {
    public let localeIdentifier: String
    /// Anything that affects output and must not be hidden: temperature,
    /// beam size, sampling options, seeds.
    public let options: [String: String]

    public init(localeIdentifier: String, options: [String: String] = [:]) {
        self.localeIdentifier = localeIdentifier
        self.options = options
    }

    public static let defaultEnglish = EngineConfigurationSnapshot(localeIdentifier: "en-US")
}

public struct TranscriptionRequest: Sendable {
    public let audioURL: URL
    public let audio: AudioIdentity
    public let configuration: EngineConfigurationSnapshot

    public init(audioURL: URL, audio: AudioIdentity, configuration: EngineConfigurationSnapshot) {
        self.audioURL = audioURL
        self.audio = audio
        self.configuration = configuration
    }
}

/// An engine that has been loaded and is ready to transcribe. Adapters put
/// their own state behind this; nothing above the adapter inspects it.
public protocol PreparedEngine: AnyObject, Sendable {
    var modelIdentity: ModelIdentity { get }
    /// True when this preparation paid a cold-start cost.
    var wasColdLoad: Bool { get }
}

/// The single contract every engine implements.
///
/// Nothing outside `Engines/<Name>/` knows how FluidAudio, whisper.cpp or the
/// Speech framework work.
public protocol TranscriptionEngineAdapter: Sendable {
    var descriptor: EngineDescriptor { get }

    /// Cheap, side-effect free. Must never download anything.
    func probeAvailability() async -> EngineAvailability

    func prepare(configuration: EngineConfigurationSnapshot) async throws -> any PreparedEngine

    func transcribe(
        request: TranscriptionRequest,
        preparedEngine: any PreparedEngine
    ) async throws -> NativeTranscriptionResult

    /// Must be safe to call more than once, and after a failure.
    func release(preparedEngine: any PreparedEngine) async
}
