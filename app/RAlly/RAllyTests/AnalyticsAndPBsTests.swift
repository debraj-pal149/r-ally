import XCTest
@testable import RAlly

final class AnalyticsAndPBsTests: XCTestCase {

    func testHaikuConfigurationDisablesThinkingAndFitsLiveJSON() throws {
        XCTAssertEqual(AnthropicConfiguration.modelID, "claude-haiku-5-5")
        XCTAssertEqual(AnthropicConfiguration.thinkingType, "disabled")
        XCTAssertEqual(AnthropicConfiguration.effort, "low")
        XCTAssertGreaterThanOrEqual(AnthropicConfiguration.liveCoachMaxTokens, 1_000)
        XCTAssertGreaterThanOrEqual(AnthropicConfiguration.postRunReportMaxTokens, 400)
        XCTAssertGreaterThanOrEqual(AnthropicConfiguration.liveCoachTimeoutSec, 12)

        let body = AnthropicClient.liveRequestBody(system: "Stay with the stride.", user: "Generate JSON:")
        XCTAssertNil(body["temperature"])
        XCTAssertEqual((body["thinking"] as? [String: String])?["type"], "disabled")
        XCTAssertEqual((body["output_config"] as? [String: String])?["effort"], "low")
        let system = try XCTUnwrap(body["system"] as? [[String: Any]])
        XCTAssertEqual(system.first?["type"] as? String, "text")
        XCTAssertEqual((system.first?["cache_control"] as? [String: String])?["type"], "ephemeral")
    }

    func testAnthropicUsageCountsCachedInputAndBilledFailures() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "content": [["type": "thinking", "thinking": ""]],
            "usage": [
                "input_tokens": 400,
                "output_tokens": 300,
                "cache_creation_input_tokens": 700,
                "cache_read_input_tokens": 0,
            ],
            "stop_reason": "max_tokens",
        ])
        let usage = try XCTUnwrap(AnthropicClient.usage(from: data))
        XCTAssertEqual(usage.totalInputTokens, 1_100)
        XCTAssertEqual(usage.output_tokens, 300)
        XCTAssertEqual(AnthropicClient.classify(AnthropicAPIError.truncated), .maxTokens)
        XCTAssertEqual(AnthropicClient.classify(URLError(.timedOut)), .timeout)
        XCTAssertEqual(AnthropicClient.classify(AnthropicAPIError.http(status: 400, message: "bad")), .httpError)
        XCTAssertEqual(AnthropicClient.classify(AnthropicAPIError.missingText), .parseFailure)

        let thinkingOnly = try AnthropicClient.decodeResponse(
            data: data,
            response: try XCTUnwrap(HTTPURLResponse(
                url: URL(string: "https://api.anthropic.com/v1/messages")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            ))
        )
        XCTAssertTrue(AnthropicClient.isThinkingOnlyEmptyReply(thinkingOnly))
        XCTAssertEqual(EngineConstants.thinkingOnlyFailureLimit, 3)
    }

    func testRunCostSummaryRecordsBilledFailuresWithoutPromptText() {
        var summary = RunCostSummary(
            runID: UUID(), distanceM: 7_040, durationSeconds: 2_388, pricing: .current
        )
        summary.liveInput = 1_166
        summary.liveOutput = 300
        summary.liveRequests = 1
        summary.liveMaxTokens = 1
        let properties = summary.mixpanelProperties
        XCTAssertEqual(properties["anthropic_live_input_tokens"] as? Int, 1_166)
        XCTAssertEqual(properties["anthropic_live_output_tokens"] as? Int, 300)
        XCTAssertEqual(properties["anthropic_live_requests"] as? Int, 1)
        XCTAssertEqual(properties["anthropic_live_max_tokens_count"] as? Int, 1)
        XCTAssertNil(properties["prompt"])
        XCTAssertFalse(properties.keys.contains(where: { $0.localizedCaseInsensitiveContains("prompt") }))
    }

    func testCachedInputUsesWriteAndReadMultipliers() {
        let pricing = MLPricingCatalog.current
        let uncached = RunCostSummary.anthropicCost(
            totalInput: 1_000, cacheWrite: 0, cacheRead: 0, output: 0, pricing: pricing
        )
        let written = RunCostSummary.anthropicCost(
            totalInput: 1_000, cacheWrite: 1_000, cacheRead: 0, output: 0, pricing: pricing
        )
        let read = RunCostSummary.anthropicCost(
            totalInput: 1_000, cacheWrite: 0, cacheRead: 1_000, output: 0, pricing: pricing
        )
        XCTAssertEqual(written, uncached * 1.25, accuracy: 0.000_000_1)
        XCTAssertEqual(read, uncached * 0.10, accuracy: 0.000_000_1)
    }

    @MainActor
    func testLiveCoachSavesBilledThinkingOnlyFailuresAndStopsAfterThree() async throws {
        AnthropicStubProtocol.reset()
        AnthropicStubProtocol.responses = Array(repeating: (200, Self.thinkingOnlyBody), count: 4)
        let session = Self.stubSession()
        let cache = LineCache(client: AnthropicClient(apiKey: "test-key", session: session))
        await RunCostLedger.shared.begin()

        for elapsed in [80.0, 320.0, 560.0] {
            cache.maybePrefetch(ctx: Self.lineContext(elapsed: elapsed), risk: 50)
            try await Self.waitForLiveRequests(Int(elapsed == 80 ? 1 : elapsed == 320 ? 2 : 3))
        }

        let afterThree = await RunCostLedger.shared.snapshot()
        XCTAssertEqual(AnthropicStubProtocol.requests.count, 3)
        XCTAssertEqual(afterThree.liveRequests, 3)
        XCTAssertEqual(afterThree.liveInput, 3_498)
        XCTAssertEqual(afterThree.liveOutput, 900)
        XCTAssertEqual(afterThree.liveMaxTokens, 3)

        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 80), risk: 50)
        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 800), risk: 50)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(AnthropicStubProtocol.requests.count, 3)

        let popped = cache.pop(kind: .keepGoing, ctx: Self.lineContext(elapsed: 800))
        XCTAssertFalse(popped.sourceLLM)
        XCTAssertFalse(popped.text.isEmpty)

        cache.resetForNewRun()
        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 80), risk: 50)
        try await Self.waitForLiveRequests(4)
        XCTAssertEqual(AnthropicStubProtocol.requests.count, 4)

        _ = await RunCostLedger.shared.finalize(runID: UUID(), distanceM: 1_000, duration: 800)
    }

    @MainActor
    func testLiveCoachBackoffBlocksImmediateRetryAfterBilledFailure() async throws {
        AnthropicStubProtocol.reset()
        AnthropicStubProtocol.responses = [(200, Self.thinkingOnlyBody), (200, Self.thinkingOnlyBody)]
        let cache = LineCache(client: AnthropicClient(apiKey: "test-key", session: Self.stubSession()))
        await RunCostLedger.shared.begin()

        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 80), risk: 50)
        try await Self.waitForLiveRequests(1)
        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 200), risk: 50)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(AnthropicStubProtocol.requests.count, 1)

        cache.maybePrefetch(ctx: Self.lineContext(elapsed: 320), risk: 50)
        try await Self.waitForLiveRequests(2)
        XCTAssertEqual(AnthropicStubProtocol.requests.count, 2)
        _ = await RunCostLedger.shared.finalize(runID: UUID(), distanceM: 1_000, duration: 320)
    }

    private static var thinkingOnlyBody: Data {
        try! JSONSerialization.data(withJSONObject: [
            "content": [["type": "thinking", "thinking": ""]],
            "usage": [
                "input_tokens": 464,
                "output_tokens": 300,
                "cache_creation_input_tokens": 702,
                "cache_read_input_tokens": 0,
            ],
            "stop_reason": "max_tokens",
        ])
    }

    private static func stubSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AnthropicStubProtocol.self]
        return URLSession(configuration: config)
    }

    private static func lineContext(elapsed: TimeInterval) -> LineContext {
        LineContext(
            activity: .running,
            elapsed: elapsed,
            distanceM: 1_000,
            goal: .distance(meters: 5_000),
            snapshot: "output holding near their normal",
            prompt: nil,
            intensityMaximum: false,
            recent: [],
            persona: .named(.steady),
            progressLabel: "1.00 km of 5.00 km goal"
        )
    }

    private static func waitForLiveRequests(_ count: Int) async throws {
        for _ in 0..<40 {
            let snapshot = await RunCostLedger.shared.snapshot()
            if AnthropicStubProtocol.requests.count >= count, snapshot.liveRequests >= count { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting for \(count) live Claude requests")
    }

    func testAnthropicResponseSelectsTextAfterThinkingBlock() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "content": [
                ["type": "thinking", "thinking": "omitted"],
                ["type": "text", "text": "{\"headline\":\"DONE\"}"],
            ],
            "usage": ["input_tokens": 12, "output_tokens": 8],
            "stop_reason": "end_turn",
        ])
        let response = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        ))

        let decoded = try AnthropicClient.decodeResponse(data: data, response: response)

        XCTAssertEqual(decoded.text, "{\"headline\":\"DONE\"}")
        XCTAssertEqual(decoded.stop_reason, "end_turn")
    }

    func testAnthropicHTTPErrorIsNotDecodedAsSuccessfulContent() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "type": "error",
            "error": ["type": "invalid_request_error", "message": "Bad model settings"],
        ])
        let response = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            statusCode: 400,
            httpVersion: nil,
            headerFields: nil
        ))

        XCTAssertThrowsError(try AnthropicClient.decodeResponse(data: data, response: response)) { error in
            XCTAssertEqual(error as? AnthropicAPIError, .http(status: 400, message: "Bad model settings"))
        }
    }

    func testAppearanceDefaultsToDarkWhilePreservingExplicitSelection() throws {
        let suiteName = "AppearanceModeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppearanceMode.load(defaults: defaults), .dark)

        defaults.set(AppearanceMode.light.rawValue, forKey: AppearanceMode.defaultsKey)
        XCTAssertEqual(AppearanceMode.load(defaults: defaults), .light)

        defaults.set(AppearanceMode.system.rawValue, forKey: AppearanceMode.defaultsKey)
        XCTAssertEqual(AppearanceMode.load(defaults: defaults), .system)
    }

    func testHomeTaglineCatalogContainsOnlyTheApprovedCopy() {
        let taglines = HomeTaglineConfig.taglines

        XCTAssertEqual(taglines.count, 33)
        XCTAssertEqual(Set(taglines.map(\.id)).count, 33)
        XCTAssertEqual(taglines.filter { $0.attribution != nil }.count, 12)
        XCTAssertTrue(taglines.allSatisfy { (2...3).contains($0.lines.count) })
        XCTAssertGreaterThan(taglines.filter { $0.lines.count == 2 }.count, taglines.filter { $0.lines.count == 3 }.count)
        XCTAssertTrue(taglines.flatMap(\.lines).allSatisfy { !$0.isEmpty })
        XCTAssertEqual(HomeTaglineConfig.minimumDurationSeconds, 2 * 86_400)
        XCTAssertEqual(HomeTaglineConfig.maximumDurationSeconds, 4 * 86_400)
        XCTAssertEqual(HomeTaglineConfig.rotationCheckIntervalSeconds, 3_600)

        let allCopy = taglines.flatMap(\.lines).joined(separator: " ")
        XCTAssertFalse(allCopy.contains("MOOD OPTIONAL"))
        XCTAssertFalse(allCopy.contains("ZERO HYPE"))
        XCTAssertFalse(allCopy.contains("LOW BATTERY"))
        XCTAssertTrue(allCopy.contains("ONE MORE MILE."))
        XCTAssertTrue(allCopy.contains("NO HUMAN"))
    }

    func testHomeTaglineRotationPersistsUntilExpiryThenAvoidsImmediateRepeat() throws {
        let suiteName = "HomeTaglineRotationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        let first = HomeTaglineRotation.current(
            now: start,
            defaults: defaults,
            chooseIndex: { _ in 0 },
            chooseDurationSeconds: { _ in 2 * 86_400 }
        )
        let beforeExpiry = HomeTaglineRotation.current(
            now: start.addingTimeInterval((2 * 86_400) - 1),
            defaults: defaults,
            chooseIndex: { _ in XCTFail("Must not reroll before expiry"); return 0 },
            chooseDurationSeconds: { _ in XCTFail("Must not reroll before expiry"); return 2 * 86_400 }
        )
        XCTAssertEqual(beforeExpiry, first)

        let afterExpiry = HomeTaglineRotation.current(
            now: start.addingTimeInterval(2 * 86_400),
            defaults: defaults,
            chooseIndex: { _ in 0 },
            chooseDurationSeconds: { _ in 4 * 86_400 }
        )
        XCTAssertNotEqual(afterExpiry.id, first.id)
        XCTAssertEqual(defaults.string(forKey: HomeTaglineRotation.selectedIDKey), afterExpiry.id)

        let savedExpiry = try XCTUnwrap(defaults.object(forKey: HomeTaglineRotation.expiresAtKey) as? Date)
        XCTAssertEqual(savedExpiry.timeIntervalSince(start), 6 * 86_400, accuracy: 1)
    }

    func testHomeTaglineRotationUsesRandomSelectionRatherThanCatalogOrder() throws {
        let firstSuite = "HomeTaglineRandomA.\(UUID().uuidString)"
        let secondSuite = "HomeTaglineRandomB.\(UUID().uuidString)"
        let firstDefaults = try XCTUnwrap(UserDefaults(suiteName: firstSuite))
        let secondDefaults = try XCTUnwrap(UserDefaults(suiteName: secondSuite))
        defer {
            firstDefaults.removePersistentDomain(forName: firstSuite)
            secondDefaults.removePersistentDomain(forName: secondSuite)
        }

        let firstUserSelection = HomeTaglineRotation.current(
            defaults: firstDefaults,
            chooseIndex: { _ in 2 },
            chooseDurationSeconds: { _ in 2 * 86_400 }
        )
        let secondUserSelection = HomeTaglineRotation.current(
            defaults: secondDefaults,
            chooseIndex: { count in count - 3 },
            chooseDurationSeconds: { _ in 2 * 86_400 }
        )

        XCTAssertNotEqual(firstUserSelection.id, secondUserSelection.id)
    }

    func testRunSetupPreferencesPersistDistancePromptAndCustomCalls() throws {
        let suiteName = "RunSetupPreferencesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        RunSetupPreferences.saveGoal(.distance(meters: 6_000), defaults: defaults)
        XCTAssertEqual(RunSetupPreferences.loadGoal(defaults: defaults), .distance(meters: 6_000))

        RunSetupPreferences.saveSelectedPrompt("Hold the line", defaults: defaults)
        XCTAssertEqual(RunSetupPreferences.loadSelectedPrompt(defaults: defaults), "Hold the line")
        RunSetupPreferences.saveSelectedPrompt(nil, defaults: defaults)
        XCTAssertNil(RunSetupPreferences.loadSelectedPrompt(defaults: defaults))

        RunSetupPreferences.saveCustomPrompts(
            ["Remember why you started", "Remember why you started", "Finish strong"],
            defaults: defaults
        )
        XCTAssertEqual(
            RunSetupPreferences.loadCustomPrompts(defaults: defaults),
            ["Remember why you started", "Finish strong"]
        )

        let coach = Persona.named(.southpaw)
        RunSetupPreferences.savePersona(coach, defaults: defaults)
        XCTAssertEqual(RunSetupPreferences.loadPersona(defaults: defaults).id, coach.id)
    }

    func testRunSetupPreferencesRejectInvalidSavedDistance() throws {
        let suiteName = "RunSetupPreferencesInvalidTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(100, forKey: RunSetupPreferences.goalMetersKey)
        XCTAssertEqual(RunSetupPreferences.loadGoal(defaults: defaults), .distance(meters: 5_000))
    }

    func testDistanceStepperDecreasesAndStopsAtMinimum() {
        XCTAssertEqual(
            RunDistanceStepper.nextMeters(current: 6_000, deltaUnits: -0.5, unit: .kilometre),
            5_500,
            accuracy: 0.001
        )
        XCTAssertEqual(
            RunDistanceStepper.nextMeters(current: 800, deltaUnits: -0.5, unit: .kilometre),
            500,
            accuracy: 0.001
        )
        XCTAssertEqual(
            RunDistanceStepper.nextMeters(current: 3_218.688, deltaUnits: -0.5, unit: .mile),
            2_414.016,
            accuracy: 0.001
        )
    }

    func testPastWorkoutAlwaysHasShareContentAndItsOriginalCoach() {
        let record = WorkoutSessionRecord(
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 2_500),
            activityRaw: ActivityKind.running.rawValue,
            durationSec: 1_500,
            distanceM: 6_000,
            avgHR: 150,
            rallyCount: 3,
            outputSpark: [],
            personaRaw: Persona.ID.southpaw.rawValue,
            finishedAfterCritical: true,
            routeCoordinates: [
                GPSBreadcrumb(latitude: 19.0596, longitude: 72.8295, altitudeM: 8, speedMps: 3.1, paceSecPerKm: 322, timestamp: 0),
                GPSBreadcrumb(latitude: 19.0618, longitude: 72.8320, altitudeM: 9, speedMps: 3.2, paceSecPerKm: 302, timestamp: 300),
                GPSBreadcrumb(latitude: 19.0644, longitude: 72.8348, altitudeM: 12, speedMps: 2.8, paceSecPerKm: 351, timestamp: 600),
                GPSBreadcrumb(latitude: 19.0670, longitude: 72.8324, altitudeM: 10, speedMps: 3.4, paceSecPerKm: 286, timestamp: 900),
                GPSBreadcrumb(latitude: 19.0698, longitude: 72.8355, altitudeM: 8, speedMps: 3.0, paceSecPerKm: 330, timestamp: 1_200),
                GPSBreadcrumb(latitude: 19.0720, longitude: 72.8390, altitudeM: 7, speedMps: 2.7, paceSecPerKm: 367, timestamp: 1_500),
            ],
            activeEnergyKcal: 412
        )

        XCTAssertFalse(record.shareReport.headline.isEmpty)
        XCTAssertTrue(record.shareReport.debrief.contains(Formatters.km(6_000)))
        XCTAssertEqual(record.sharePersona.id, .southpaw)
        let message = ShareStoryCopy.message(
            record: record,
            report: record.shareReport,
            persona: record.sharePersona,
            unit: .kilometre
        )
        XCTAssertTrue(message.contains(Formatters.km(6_000)))
        XCTAssertTrue(message.contains(Formatters.clock(1_500)))
        XCTAssertTrue(message.contains("kilometres ran with R·ALLY"))
        XCTAssertTrue(message.contains("The run is in the book."))
        XCTAssertFalse(message.contains("banked"))
        XCTAssertFalse(message.contains(" active "))
        XCTAssertFalse(message.contains("—"))
        XCTAssertTrue(message.contains("#RALLY"))
        XCTAssertEqual(ShareStoryRenderer.pixelSize, CGSize(width: 2_160, height: 3_840))
    }

    @MainActor
    func testShareStoryRendererProducesActual4KBitmap() async throws {
        let route = [
            GPSBreadcrumb(latitude: 19.0596, longitude: 72.8295, altitudeM: 8, speedMps: 3.1, paceSecPerKm: 322, timestamp: 0),
            GPSBreadcrumb(latitude: 19.0618, longitude: 72.8320, altitudeM: 9, speedMps: 3.2, paceSecPerKm: 302, timestamp: 300),
            GPSBreadcrumb(latitude: 19.0644, longitude: 72.8348, altitudeM: 12, speedMps: 2.8, paceSecPerKm: 351, timestamp: 600),
            GPSBreadcrumb(latitude: 19.0670, longitude: 72.8324, altitudeM: 10, speedMps: 3.4, paceSecPerKm: 286, timestamp: 900),
            GPSBreadcrumb(latitude: 19.0698, longitude: 72.8355, altitudeM: 8, speedMps: 3.0, paceSecPerKm: 330, timestamp: 1_200),
            GPSBreadcrumb(latitude: 19.0720, longitude: 72.8390, altitudeM: 7, speedMps: 2.7, paceSecPerKm: 367, timestamp: 1_500),
        ]
        let record = WorkoutSessionRecord(
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 2_500),
            activityRaw: ActivityKind.running.rawValue,
            durationSec: 1_500,
            distanceM: 6_000,
            avgHR: 150,
            rallyCount: 3,
            outputSpark: [],
            personaRaw: Persona.ID.southpaw.rawValue,
            finishedAfterCritical: true,
            routeCoordinates: route,
            activeEnergyKcal: 412
        )

        for theme in [ShareStoryTheme.light, .dark] {
            let renderedImage = await ShareStoryRenderer.renderImage(
                record: record,
                report: record.shareReport,
                persona: record.sharePersona,
                theme: theme
            )
            let image = try XCTUnwrap(renderedImage)
            let bitmap = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(bitmap.width, 2_160)
            XCTAssertEqual(bitmap.height, 3_840)
            let attachment = XCTAttachment(image: image)
            attachment.name = "share-card-\(theme.rawValue)-2160x3840"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testActiveWorkoutClockRemovesPausedWallTime() {
        let start = Date(timeIntervalSince1970: 1_000)
        var clock = ActiveWorkoutClock()

        clock.setPaused(true, now: start.addingTimeInterval(30 * 60))
        clock.setPaused(false, now: start.addingTimeInterval(40 * 60))

        // Raw sensors report 40 minutes, but only 30 were active.
        XCTAssertEqual(clock.activeTimestamp(for: 40 * 60), 30 * 60, accuracy: 0.001)
        XCTAssertEqual(clock.accumulatedPause, 10 * 60, accuracy: 0.001)
    }

    func testActiveWorkoutClockDoesNotDoubleCountPauseToggles() {
        let start = Date(timeIntervalSince1970: 2_000)
        var clock = ActiveWorkoutClock()

        clock.setPaused(true, now: start)
        clock.setPaused(true, now: start.addingTimeInterval(5))
        clock.setPaused(false, now: start.addingTimeInterval(10))

        XCTAssertEqual(clock.accumulatedPause, 10, accuracy: 0.001)
        XCTAssertEqual(clock.activeTimestamp(for: 25), 15, accuracy: 0.001)
    }

    func testShareStoryThemeFollowsAppAppearance() {
        XCTAssertEqual(ShareStoryTheme.forColorScheme(.light), .light)
        XCTAssertEqual(ShareStoryTheme.forColorScheme(.dark), .dark)
    }

    func testCoachGradeIsStrictStructuredOutput() {
        XCTAssertEqual(CoachGrade.normalized("A+"), "A+")
        XCTAssertEqual(CoachGrade.normalized(" grade: b+ "), "B+")
        XCTAssertEqual(CoachGrade.normalized("excellent"), "A")
    }

    // MARK: - GAP (Grade-Adjusted Pace) Tests

    func testGradeAdjustedPaceCalculations() {
        // Flat ground (0% grade) should have cost ratio == 1.0 and GAP == raw pace
        let flatCost = GradeAdjustedCalculator.costRatio(gradePercent: 0)
        XCTAssertEqual(flatCost, 1.0, accuracy: 0.05)
        let flatGAP = GradeAdjustedCalculator.gradeAdjustedPace(rawPaceSecPerKm: 300, gradePercent: 0)
        XCTAssertEqual(flatGAP, 300, accuracy: 1.0)

        // Uphill (+6% grade) makes equivalent flat pace faster (lower seconds)
        let uphillCost = GradeAdjustedCalculator.costRatio(gradePercent: 6.0)
        XCTAssertGreaterThan(uphillCost, 1.2)
        let uphillGAP = GradeAdjustedCalculator.gradeAdjustedPace(rawPaceSecPerKm: 360, gradePercent: 6.0) // 6:00 /km uphill
        XCTAssertLessThan(uphillGAP, 320) // Equivalent to < 5:20 /km on flat

        // Downhill (-5% grade) makes equivalent flat pace slower (higher seconds)
        let downhillCost = GradeAdjustedCalculator.costRatio(gradePercent: -5.0)
        XCTAssertLessThan(downhillCost, 1.0)
        let downhillGAP = GradeAdjustedCalculator.gradeAdjustedPace(rawPaceSecPerKm: 300, gradePercent: -5.0)
        XCTAssertGreaterThan(downhillGAP, 300)
    }

    // MARK: - Periodic 1-Kilometer Split Engine Tests

    func testPeriodicSplitEngineAnnouncements() {
        let engine = PeriodicSplitEngine()
        engine.reset()

        // Before 1KM, no split announcement
        let line0 = engine.checkKilometerSplit(
            currentDistanceM: 850,
            currentElapsedT: 250,
            persona: Persona.named(.sarge),
            currentPaceSecPerKm: 300
        )
        XCTAssertNil(line0)

        // Crossing 1KM mark
        let line1 = engine.checkKilometerSplit(
            currentDistanceM: 1050,
            currentElapsedT: 312,
            persona: Persona.named(.sarge),
            currentPaceSecPerKm: 300
        )
        XCTAssertNotNil(line1)
        XCTAssertTrue(line1!.contains("Kilometre 1") || line1!.contains("Kilometer 1"))
        XCTAssertTrue(line1!.contains("5:12"))

        // Still in KM 1, should not repeat
        let line1Repeat = engine.checkKilometerSplit(
            currentDistanceM: 1400,
            currentElapsedT: 420,
            persona: Persona.named(.sarge),
            currentPaceSecPerKm: 300
        )
        XCTAssertNil(line1Repeat)

        // Crossing KM 2
        let line2 = engine.checkKilometerSplit(
            currentDistanceM: 2050,
            currentElapsedT: 600,
            persona: Persona.named(.southpaw),
            currentPaceSecPerKm: 288
        )
        XCTAssertNotNil(line2)
        XCTAssertTrue(line2!.contains("Round 2"))
    }

    // MARK: - Lifetime Personal Bests Store Tests

    @MainActor
    func testPersonalBestStoreEvaluation() {
        let store = PersonalBestStore()
        store.reset()

        // Five ~1 km splits → real consecutive 5K (not average-pace scaled).
        let splits: [LapSplitRecord] = (1...5).map { n in
            LapSplitRecord(
                splitNumber: n,
                distanceM: 1000,
                durationSec: n == 2 ? 260 : 280,
                paceSecPerKm: n == 2 ? 260 : 280,
                gapPaceSecPerKm: n == 2 ? 260 : 280
            )
        }

        let newPBs = store.evaluateSession(
            distanceM: 5200,
            durationSec: 1400,
            elevationGainM: 45,
            splits: splits
        )

        XCTAssertFalse(newPBs.isEmpty)
        let kinds = newPBs.map(\.kind)
        XCTAssertTrue(kinds.contains(.longestRun))
        XCTAssertTrue(kinds.contains(.maxElevation))
        XCTAssertTrue(kinds.contains(.fastest1K))
        XCTAssertTrue(kinds.contains(.fastest5K))
        // Sum of the five split durations — not (1400/5200)*5000.
        XCTAssertEqual(store.records[.fastest5K]?.recordValue, 280 + 260 + 280 + 280 + 280)

        // Without 5 consecutive km splits, no 5K PB even if distance ≥ 5 km.
        store.reset()
        let shortSplits = [
            LapSplitRecord(splitNumber: 1, distanceM: 1000, durationSec: 280, paceSecPerKm: 280, gapPaceSecPerKm: 280),
            LapSplitRecord(splitNumber: 2, distanceM: 1000, durationSec: 260, paceSecPerKm: 260, gapPaceSecPerKm: 260),
        ]
        let noFive = store.evaluateSession(distanceM: 5200, durationSec: 1400, elevationGainM: 45, splits: shortSplits)
        XCTAssertFalse(noFive.map(\.kind).contains(.fastest5K))

        // 7 km: fastest 5K is the best of km 1–5 / 2–6 / 3–7, not a scaled average.
        store.reset()
        let seven: [LapSplitRecord] = (1...7).map { n in
            let dur: Double = n <= 5 ? 300 - Double(n) * 4 : 400
            return LapSplitRecord(splitNumber: n, distanceM: 1000, durationSec: dur, paceSecPerKm: dur, gapPaceSecPerKm: dur)
        }
        _ = store.evaluateSession(distanceM: 7000, durationSec: 2400, elevationGainM: 20, splits: seven)
        let expected = seven.prefix(5).reduce(0.0) { $0 + $1.durationSec }
        XCTAssertEqual(store.records[.fastest5K]?.recordValue, expected)

        // A glitch lap in the middle must not join km 2 and km 4 as "consecutive".
        store.reset()
        var glitchy = (1...5).map { n in
            LapSplitRecord(splitNumber: n, distanceM: 1000, durationSec: 280, paceSecPerKm: 280, gapPaceSecPerKm: 280)
        }
        glitchy.insert(
            LapSplitRecord(splitNumber: 3, distanceM: 1000, durationSec: 20, paceSecPerKm: 20, gapPaceSecPerKm: 20),
            at: 2
        )
        let glitchPBs = store.evaluateSession(distanceM: 6000, durationSec: 1500, elevationGainM: 20, splits: glitchy)
        XCTAssertFalse(glitchPBs.map(\.kind).contains(.fastest5K))
    }

    // MARK: - Telemetry HR Zones & Breadcrumb Tests

    func testTelemetryAnalyticsAggregation() {
        let tracker = TelemetryTrendTracker()
        tracker.reset()

        // Record 10 minutes of steady running
        for i in 0..<60 {
            let t = Double(i) * 10.0 // 0 to 600 seconds
            tracker.recordPoint(
                t: t,
                speedMps: 3.33, // ~5:00 /km
                hrBpm: 155,
                maxHR: 190,
                cadenceSpm: 175,
                powerWatts: 260,
                altitudeM: 50.0 + Double(i) * 0.5,
                gradePercent: 2.0,
                latitude: 37.7749 + Double(i) * 0.0001,
                longitude: -122.4194 + Double(i) * 0.0001,
                cumulativeDistanceM: Double(i) * 33.3
            )
        }

        XCTAssertGreaterThan(tracker.totalElevationGainM, 5.0)
        XCTAssertGreaterThan(tracker.breadcrumbs.count, 5)

        let zones = tracker.computeHRZones(maxHR: 190)
        XCTAssertEqual(zones.count, 5)
        // 155 BPM / 190 = 81.5% => Zone 4 (Threshold)
        let z4 = zones.first(where: { $0.zoneIndex == 4 })
        XCTAssertNotNil(z4)
        XCTAssertGreaterThan(z4!.percentage, 80)
    }
}

final class AnalyticsMemoryTests: XCTestCase {
    func testActivationFiresOnceAfterOnboardingStartAndFinish() {
        var memory = AnalyticsMemory.new(now: Date(timeIntervalSince1970: 1_700_000_000))
        memory.onboardingCompleted = true
        memory.workoutStarted = true
        XCTAssertFalse(memory.noteReadyForActivation())
        memory.workoutFinished = true
        XCTAssertTrue(memory.noteReadyForActivation())
        XCTAssertFalse(memory.noteReadyForActivation())
    }

    func testShortFinishDoesNotQualifyAsWorking() {
        XCTAssertFalse(AnalyticsMemory.isQualifyingWorkout(activeSeconds: 45))
        XCTAssertFalse(AnalyticsMemory.isQualifyingWorkout(activeSeconds: 59))
        XCTAssertTrue(AnalyticsMemory.isQualifyingWorkout(activeSeconds: 60))
    }

    func testHealthPermissionTracksOnlyWhenTheAnswerChanges() {
        var memory = AnalyticsMemory.new(now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertTrue(memory.noteHealthPermission(granted: true))
        XCTAssertFalse(memory.noteHealthPermission(granted: true))
        XCTAssertTrue(memory.noteHealthPermission(granted: false))
    }

    func testDaysSinceInstallUsesCalendarDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let install = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 22))!
        let later = calendar.date(from: DateComponents(year: 2026, month: 10, day: 3, hour: 1))!
        XCTAssertEqual(AnalyticsMemory.daysSinceInstall(installAt: install, now: later, calendar: calendar), 2)
    }
}

private final class AnthropicStubProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) static var responses: [(Int, Data)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func reset() {
        lock.lock()
        responses = []
        requests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.anthropic.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let next = Self.responses.isEmpty ? (500, Data("{}".utf8)) : Self.responses.removeFirst()
        Self.lock.unlock()
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://api.anthropic.com/v1/messages")!,
            statusCode: next.0,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: next.1)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
