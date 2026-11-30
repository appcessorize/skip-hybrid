import Foundation

/// Owns engine lifecycle, measurement, error conversion and evidence
/// assembly. SwiftUI views ask this to do work; they never drive an engine.
public actor BenchmarkCoordinator {

    private let grouping: any TranscriptGroupingPolicy

    public init(grouping: any TranscriptGroupingPolicy = SentenceGroupingPolicyV2()) {
        self.grouping = grouping
    }

    public func run(
        audioURL: URL,
        adapter: any TranscriptionEngineAdapter,
        configuration: EngineConfigurationSnapshot = .defaultEnglish,
        onState: @Sendable (BenchmarkExecutionState) -> Void = { _ in }
    ) async -> Result<BenchmarkRun, BenchmarkFailure> {

        let wallStart = Date()
        let env = RuntimeEnvironment.current(locale: configuration.localeIdentifier)

        onState(.validating)
        let availability = await adapter.probeAvailability()
        guard availability.isAvailable else {
            return .failure(BenchmarkFailure(
                kind: availability == .available ? .engineUnavailable : failureKind(for: availability),
                explanation: "\(adapter.descriptor.displayName): \(availability.shortStatus).",
                technicalDiagnostic: availability.detailText,
                suggestedRecovery: recovery(for: availability)
            ))
        }

        onState(.preparingAudio)
        let audioStart = Date()
        let audio: AudioIdentity
        do {
            audio = try AudioPreparationService.identity(for: audioURL)
        } catch {
            return .failure(BenchmarkFailure(
                kind: .audioUnreadable,
                explanation: "Could not read the audio file.",
                technicalDiagnostic: String(describing: error)))
        }
        let audioSeconds = Date().timeIntervalSince(audioStart)

        onState(.preparingEngine)
        let engineStart = Date()
        let prepared: any PreparedEngine
        do {
            prepared = try await adapter.prepare(configuration: configuration)
        } catch {
            return .failure(asFailure(error, kind: .engineInitializationFailed,
                                      explanation: "Could not initialise \(adapter.descriptor.displayName)."))
        }
        let engineSeconds = Date().timeIntervalSince(engineStart)

        onState(.transcribing)
        let inferStart = Date()
        let native: NativeTranscriptionResult
        do {
            native = try await adapter.transcribe(
                request: TranscriptionRequest(audioURL: audioURL, audio: audio, configuration: configuration),
                preparedEngine: prepared)
        } catch {
            await adapter.release(preparedEngine: prepared)
            return .failure(asFailure(error, kind: .transcriptionFailed,
                                      explanation: "\(adapter.descriptor.displayName) failed while transcribing."))
        }
        let inferSeconds = Date().timeIntervalSince(inferStart)
        await adapter.release(preparedEngine: prepared)

        onState(.normalizing)
        let postStart = Date()

        let segments = native.segments
        let tokens = native.tokens ?? []
        let validation = TimestampInvariants.validate(
            segments: segments, tokens: tokens, audioDurationSeconds: audio.durationSeconds)

        let canonical = CanonicalTranscriptionEvidence(
            fullText: native.text, segments: segments, tokens: tokens, validation: validation)

        // The project measures timestamps. Text without timing is a failure,
        // not a partial success.
        guard canonical.hasNativeTiming else {
            return .failure(.timingUnavailable(engine: adapter.descriptor.displayName))
        }

        let presentation = PresentationTranscript(
            segments: grouping.group(evidence: canonical),
            groupingPolicyID: grouping.policyID)
        let postSeconds = Date().timeIntervalSince(postStart)

        onState(.saving)
        let run = BenchmarkRun(
            audio: audio,
            engine: EngineIdentity(
                engineID: adapter.descriptor.engineID,
                displayName: adapter.descriptor.displayName,
                model: prepared.modelIdentity),
            configuration: configuration,
            environment: env,
            rawEvidence: native,
            canonicalEvidence: canonical,
            presentation: presentation,
            metrics: RunMetrics(
                enginePreparationSeconds: engineSeconds,
                audioPreparationSeconds: audioSeconds,
                inferenceSeconds: inferSeconds,
                postProcessingSeconds: postSeconds,
                totalWallSeconds: Date().timeIntervalSince(wallStart),
                audioDurationSeconds: audio.durationSeconds,
                wasColdLoad: prepared.wasColdLoad),
            warnings: validation.warnings)

        onState(.completed(run.id))
        return .success(run)
    }

    private func failureKind(for a: EngineAvailability) -> BenchmarkFailureKind {
        switch a {
        case .modelMissing:          return .modelMissing
        case .modelIntegrityFailure: return .modelIntegrityFailure
        default:                     return .engineUnavailable
        }
    }

    private func recovery(for a: EngineAvailability) -> String? {
        switch a {
        case .supportedNotInstalled:
            return "Install the language asset in Settings. This app will not download it for you."
        case .modelMissing:
            return "Place the model in Resources/Models. There is no download path by design."
        default: return nil
        }
    }

    private func asFailure(_ error: Error, kind: BenchmarkFailureKind, explanation: String) -> BenchmarkFailure {
        if let f = error as? BenchmarkFailure { return f }
        return BenchmarkFailure(kind: kind, explanation: explanation,
                                technicalDiagnostic: String(describing: error))
    }
}
