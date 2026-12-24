import Foundation
import Testing
@testable import RAlly

struct OutboundPrivacyGuardTests {
    @Test func sanitizesCustomIntentOnceBeforeStorageOrPrompting() {
        let raw = "Email alex@example.com, at 12.9716, 77.5946, heart rate 184 bpm, user id 123456789."
        let sanitized = OutboundPrivacyGuard.sanitizeCustomIntent(raw)

        #expect(sanitized.contains("alex@example.com") == false)
        #expect(sanitized.contains("12.9716") == false)
        #expect(sanitized.contains("184 bpm") == false)
        #expect(sanitized.contains("123456789") == false)
        #expect(sanitized.count <= OutboundPrivacyGuard.customIntentLimit)
        #expect(OutboundPrivacyGuard.firstViolation(in: sanitized) == nil)
    }

    @Test func detectsEveryForbiddenPayloadClass() {
        let samples = [
            "coordinates 12.9716, 77.5946",
            "runner@example.com",
            "heart rate 181 bpm",
            "firebase uid ABCDEF123456789012345",
            "age 34",
            "weight 72 kg",
        ]

        for sample in samples {
            #expect(OutboundPrivacyGuard.firstViolation(in: sample) != nil)
        }
    }

    @Test func generatedLivePromptContainsNoAthleteIdentityOrForbiddenData() {
        let custom = OutboundPrivacyGuard.sanitizeCustomIntent(
            "Push me harder and email runner@example.com if I slow down"
        )
        let prompt = PromptBuilder.user(.init(
            activity: .running,
            elapsed: 600,
            progressLabel: "3.2 km of 5.0 km (64%)",
            snapshot: "holding steady",
            prompt: custom,
            intensityMaximum: true,
            recent: [],
            persona: Persona.named(.sarge)
        ))

        #expect(prompt.contains("Debraj") == false)
        #expect(prompt.contains("runner@example.com") == false)
        #expect(OutboundPrivacyGuard.firstViolation(in: prompt) == nil)
    }

    @Test func outboundGuardRejectsBeforeCloudTransmission() async {
        let privateValue = "runner@example.com"
        do {
            try await OutboundPrivacyGuard.shared.validate(
                "Send this to \(privateValue)",
                provider: .aiText,
                requestType: .liveCoaching,
                field: "live_prompt"
            )
            Issue.record("Expected a privacy violation")
        } catch let violation as PrivacyGuardViolation {
            #expect(violation.type == "email_pattern")
            #expect(violation.field == "live_prompt")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

    }

    @Test func outboundPreparationRedactsThenContinuesCloudRequest() async throws {
        let original = "RUN CONTEXT\n- custom_intent: email runner@example.com\nGenerate JSON:"
        let prepared = try await OutboundPrivacyGuard.shared.prepare(
            original,
            provider: .aiText,
            requestType: .liveCoaching,
            field: "live_prompt"
        )

        #expect(prepared.contains("runner@example.com") == false)
        #expect(prepared.contains("[private detail removed]"))
        #expect(prepared.contains("\n"))
        #expect(OutboundPrivacyGuard.firstViolation(in: prepared) == nil)
    }
}
