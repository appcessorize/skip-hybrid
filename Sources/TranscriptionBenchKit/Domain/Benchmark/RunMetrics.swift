import Foundation

/// Phase timings kept separate on purpose.
///
/// Folding a 3.4 s cold CoreML compile into "inference" would report ~12×
/// realtime for a clip that actually runs at 150× warm. Cold and warm are
/// different measurements of different things.
public struct RunMetrics: Codable, Sendable, Equatable {
    public let enginePreparationSeconds: Double
    public let audioPreparationSeconds: Double
    public let inferenceSeconds: Double
    public let postProcessingSeconds: Double
    public let totalWallSeconds: Double

    public let audioDurationSeconds: Double
    public let wasColdLoad: Bool

    public init(
        enginePreparationSeconds: Double,
        audioPreparationSeconds: Double,
        inferenceSeconds: Double,
        postProcessingSeconds: Double,
        totalWallSeconds: Double,
        audioDurationSeconds: Double,
        wasColdLoad: Bool
    ) {
        self.enginePreparationSeconds = enginePreparationSeconds
        self.audioPreparationSeconds = audioPreparationSeconds
        self.inferenceSeconds = inferenceSeconds
        self.postProcessingSeconds = postProcessingSeconds
        self.totalWallSeconds = totalWallSeconds
        self.audioDurationSeconds = audioDurationSeconds
        self.wasColdLoad = wasColdLoad
    }

    /// audio ÷ inference. 120 s of audio in 4 s is 30×.
    public var realtimeFactor: Double {
        inferenceSeconds > 0 ? audioDurationSeconds / inferenceSeconds : 0
    }

    /// The reciprocal, stated explicitly so "30×" can never be read backwards.
    public var processingRatio: Double {
        audioDurationSeconds > 0 ? inferenceSeconds / audioDurationSeconds : 0
    }
}

/// Recorded so a result stays interpretable months later.
public struct RuntimeEnvironment: Codable, Sendable, Equatable {
    public let appVersion: String
    public let buildNumber: String
    public let osVersion: String
    public let deviceModel: String
    public let locale: String
    public let thermalStateAtStart: String?
    public let thermalStateAtEnd: String?

    public init(
        appVersion: String, buildNumber: String, osVersion: String,
        deviceModel: String, locale: String,
        thermalStateAtStart: String? = nil, thermalStateAtEnd: String? = nil
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.locale = locale
        self.thermalStateAtStart = thermalStateAtStart
        self.thermalStateAtEnd = thermalStateAtEnd
    }

    public static func thermalLabel(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    public static func current(locale: String = "en-US") -> RuntimeEnvironment {
        let info = Bundle.main.infoDictionary
        var model = "unknown"
        #if os(iOS)
        var sysinfo = utsname(); uname(&sysinfo)
        model = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return RuntimeEnvironment(
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "0",
            buildNumber: info?["CFBundleVersion"] as? String ?? "0",
            osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            deviceModel: model,
            locale: locale,
            thermalStateAtStart: thermalLabel(ProcessInfo.processInfo.thermalState)
        )
    }
}
