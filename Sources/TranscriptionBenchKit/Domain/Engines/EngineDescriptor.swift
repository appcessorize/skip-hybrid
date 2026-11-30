import Foundation

public enum TimingCapability: String, Codable, Sendable, CaseIterable {
    case segment
    case token
    case word
    case attributedAudioRange
    case dtwAlignment
}

public enum AudioCapability: String, Codable, Sendable, CaseIterable {
    case fileTranscription
    case streaming
    case pcm16kMono
}

/// How a model reaches the device. There is no `.downloaded` case and there
/// must never be one — see AGENTS.md invariant 5.
public enum ModelPackaging: String, Codable, Sendable {
    case bundled
    case systemManaged
    case none
}

public enum ResourceClass: String, Codable, Sendable {
    case trivial, small, medium, large
}

public enum LocalePolicy: String, Codable, Sendable {
    case systemManagedLocales
    case fixedEnglish
    case notApplicable
}

/// Declarative statement of what an engine can do.
///
/// The UI and benchmark system branch on these capabilities, never on engine
/// names. That is what makes adding a fourth engine cheap.
public struct EngineDescriptor: Codable, Sendable, Equatable, Identifiable {
    public var id: String { engineID }

    public let engineID: String
    public let displayName: String
    public let subtitle: String

    public let timingCapabilities: Set<TimingCapability>
    public let inputCapabilities: Set<AudioCapability>

    public let modelPackaging: ModelPackaging
    public let supportedLocales: LocalePolicy
    public let estimatedMemoryClass: ResourceClass

    public init(
        engineID: String,
        displayName: String,
        subtitle: String,
        timingCapabilities: Set<TimingCapability>,
        inputCapabilities: Set<AudioCapability>,
        modelPackaging: ModelPackaging,
        supportedLocales: LocalePolicy,
        estimatedMemoryClass: ResourceClass
    ) {
        self.engineID = engineID
        self.displayName = displayName
        self.subtitle = subtitle
        self.timingCapabilities = timingCapabilities
        self.inputCapabilities = inputCapabilities
        self.modelPackaging = modelPackaging
        self.supportedLocales = supportedLocales
        self.estimatedMemoryClass = estimatedMemoryClass
    }

    public var claimsWordTiming: Bool {
        !timingCapabilities.isDisjoint(with: [.word, .token, .attributedAudioRange, .dtwAlignment])
    }
}

/// Exactly which model bits produced a result. "Whisper Tiny" is not enough to
/// distinguish revisions.
public struct ModelIdentity: Codable, Sendable, Equatable {
    public let logicalName: String
    public let version: String?
    public let filename: String
    public let sha256: String?
    public let bytes: Int64?

    public init(logicalName: String, version: String? = nil, filename: String,
                sha256: String? = nil, bytes: Int64? = nil) {
        self.logicalName = logicalName
        self.version = version
        self.filename = filename
        self.sha256 = sha256
        self.bytes = bytes
    }

    public static let appleSystemManaged = ModelIdentity(
        logicalName: "Apple system speech asset",
        filename: "(system-managed)"
    )
}

public struct EngineIdentity: Codable, Sendable, Equatable {
    public let engineID: String
    public let displayName: String
    public let model: ModelIdentity

    public init(engineID: String, displayName: String, model: ModelIdentity) {
        self.engineID = engineID
        self.displayName = displayName
        self.model = model
    }
}
