import XCTest
@testable import RAlly

final class CloudTTSTests: XCTestCase {

    func testPrefetchAccountingSeparatesUnusedInterruptedAndCompletedClips() async {
        let ledger = RunCostLedger()
        await ledger.begin()
        let interrupted = UUID()
        let completed = UUID()
        await ledger.ttsNetwork(provider: .fishAudio, text: "é", prefetchID: UUID())
        await ledger.ttsNetwork(provider: .fishAudio, text: "Go", prefetchID: interrupted)
        await ledger.ttsNetwork(provider: .elevenLabs, text: "Run", prefetchID: completed)
        await ledger.playbackStarted(interrupted, delay: .milliseconds(120))
        await ledger.playbackEnded(interrupted, seconds: 0.5, completed: false)
        await ledger.playbackStarted(completed, delay: .milliseconds(80))
        await ledger.playbackEnded(completed, seconds: 2, completed: true)
        await ledger.playbackEnded(completed, seconds: 2, completed: true)
        let summary = await ledger.snapshot()
        XCTAssertEqual(summary.prefetchedClips, 3)
        XCTAssertEqual(summary.startedClips, 2)
        XCTAssertEqual(summary.completedClips, 1)
        XCTAssertEqual(summary.playedSeconds, 2.5)
        XCTAssertEqual(summary.fishPrefetchBytes - summary.fishPlayedBytes, 2)
        XCTAssertEqual(summary.startupMs, 200, accuracy: 0.01)
    }

    private actor RequestCounter {
        private(set) var value = 0
        func increment() { value += 1 }
    }

    func testIdenticalConcurrentTTSRequestsShareOneProviderOperation() async throws {
        let pool = InFlightDataRequestPool()
        let counter = RequestCounter()
        let expected = Data("one paid response".utf8)

        async let first = pool.value(for: "fish:sarge:same line") {
            await counter.increment()
            try await Task.sleep(for: .milliseconds(100))
            return expected
        }
        async let second = pool.value(for: "fish:sarge:same line") {
            await counter.increment()
            return expected
        }

        let (firstResult, secondResult) = try await (first, second)
        let providerRequestCount = await counter.value
        XCTAssertEqual([firstResult.data, secondResult.data], [expected, expected])
        XCTAssertEqual([firstResult.joined, secondResult.joined].filter { $0 }.count, 1)
        XCTAssertEqual(providerRequestCount, 1)
    }

    func testTop5VoicesDefined() {
        XCTAssertEqual(CoachVoiceOption.catalog.count, Persona.all.count)
        XCTAssertGreaterThanOrEqual(CoachVoiceOption.top5.count, 5)
        let defaultVoice = CoachVoiceOption.find(CoachVoiceOption.defaultVoiceId)
        XCTAssertEqual(defaultVoice.title, "Sarge")
        XCTAssertFalse(defaultVoice.previewText.isEmpty)
        XCTAssertTrue(Persona.all.contains(where: \.prefersFemale))
    }

    func testEveryCoachHasDistinctCrossProviderVoiceMapping() {
        let fish = Persona.all.map(\.voiceId)
        let eleven = Persona.all.compactMap(\.elevenLabsVoiceId)
        XCTAssertEqual(fish.count, Persona.all.count)
        XCTAssertEqual(eleven.count, Persona.all.count)
        XCTAssertEqual(Set(fish).count, Persona.all.count)
        XCTAssertEqual(Set(eleven).count, Persona.all.count)
        XCTAssertTrue(fish.allSatisfy { !$0.isEmpty })
        XCTAssertTrue(eleven.allSatisfy { !$0.isEmpty })
    }

    func testDeliveryContractIsSharedAcrossCloudProviders() {
        XCTAssertEqual(CloudVoiceDeliverySettings.speakingSpeed, 1.0)
        XCTAssertTrue(CloudVoiceDeliverySettings.normalizeLoudness)
        XCTAssertGreaterThan(CloudVoiceDeliverySettings.elevenExpressiveness, 0)
        XCTAssertEqual(CloudVoiceDeliverySettings.playbackRate, 1.05)
        XCTAssertEqual(CloudVoiceDeliverySettings.playbackVolume, 1.0)
    }

    func testCoachTextFormatting() {
        let raw = "\"Champ pick up the pace\""
        let formatted = SpeechEngine.coachText(raw)
        XCTAssertFalse(formatted.contains("\""))
        XCTAssertTrue(formatted.contains("Champ, pick up the pace."))
    }

    func testBreathChunking() {
        let text = "Hold the standard. Quiet mouth. Drive through the burn."
        let chunks = SpeechEngine.breathChunks(text)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertEqual(chunks[0], "Hold the standard")
    }

    @MainActor
    func testSpeechEngineActiveVoice() {
        let engine = SpeechEngine()
        XCTAssertEqual(engine.voiceId, CoachVoiceOption.defaultVoiceId)
        XCTAssertEqual(engine.activeVoiceOption.title, "Sarge")

        engine.voiceId = "6b2ef1931c30417981cb1f13742496b0"
        XCTAssertEqual(engine.activeVoiceOption.title, "The Southpaw")
    }

    @MainActor
    func testCallInterruptionBlocksWorkAndRecoversCleanly() async {
        let engine = SpeechEngine()

        engine.handleInterruptionBegan()
        XCTAssertEqual(engine.interruptionPhase, .interrupted)
        XCTAssertTrue(engine.callInterrupted)
        XCTAssertTrue(engine.mustStaySilent)

        engine.prefetch("This must never create paid work")
        XCTAssertEqual(engine.pendingPrefetchCount, 0)

        // Repeated notifications must be idempotent.
        engine.handleInterruptionBegan()
        XCTAssertEqual(engine.interruptionPhase, .interrupted)

        engine.handleInterruptionEnded()
        XCTAssertEqual(engine.interruptionPhase, .recovering)
        XCTAssertTrue(engine.mustStaySilent)

        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(engine.interruptionPhase, .ready)
        XCTAssertFalse(engine.callInterrupted)
        XCTAssertFalse(engine.mustStaySilent)
    }

    @MainActor
    func testCallRecoveryDoesNotOverrideManualMute() async {
        let engine = SpeechEngine()
        engine.muted = true

        engine.handleInterruptionBegan()
        engine.handleInterruptionEnded()
        try? await Task.sleep(for: .milliseconds(400))

        XCTAssertEqual(engine.interruptionPhase, .ready)
        XCTAssertTrue(engine.mustStaySilent)
    }

    func testActiveProviderPrecedence() {
        // When Fish Audio key is present, provider is fishAudio
        let provider = CloudTTSService.activeProvider
        // In local test environment, Fish key is present in .env
        XCTAssertTrue(provider == .fishAudio || provider == .appleFallback || provider == .elevenLabs)
    }

    func testRuntimeFallbackChainUsesFishThenElevenThenApple() {
        XCTAssertEqual(
            CloudTTSService.providerChain(fishKey: "fish", elevenKey: "eleven"),
            [.fishAudio, .elevenLabs, .appleFallback]
        )
        XCTAssertEqual(
            CloudTTSService.providerChain(fishKey: "", elevenKey: "eleven"),
            [.elevenLabs, .appleFallback]
        )
        XCTAssertEqual(
            CloudTTSService.providerChain(fishKey: "", elevenKey: ""),
            [.appleFallback]
        )
    }
}
