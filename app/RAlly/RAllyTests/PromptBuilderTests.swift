import Foundation
import Testing
@testable import RAlly

struct PromptBuilderTests {
    @Test func fillsPersonaSlots() {
        let p = Persona.named(.southpaw)
        let sys = PromptBuilder.system(persona: p)
        #expect(sys.contains("The Southpaw"))
        #expect(sys.contains("{persona_name}") == false)
        let user = PromptBuilder.user(.init(
            activity: .running, elapsed: 1300, progressLabel: "3.4 km of 5.0 km goal (68%)",
            snapshot: "pace slipping", prompt: "Don't let me negotiate with myself",
            intensityMaximum: false, recent: ["Go"], persona: p
        ))
        #expect(user.contains("Deb") == false)
        #expect(user.contains("running"))
    }

    @Test func requestsBothFinishPushCategories() {
        let sys = PromptBuilder.system(persona: .named(.sarge))
        #expect(sys.contains("\"final_push\""))
        #expect(sys.contains("\"final_final_push\""))
    }
}

struct FallbackLinesTests {
    @Test func banksAreLarge() {
        for p in Persona.ID.allCases {
            for k in TriggerKind.allCases where k != .engagement {
                let lines = FallbackLines.all(persona: p, kind: k)
                #expect(lines.count >= 40)
            }
            let engagement = FallbackLines.all(persona: p, kind: .engagement)
            #expect(engagement.count >= 3)
        }
    }

    @Test func engagementBanksAreDoubled() {
        for persona in Persona.ID.allCases {
            let counts = EngagementLines.bankCounts(persona: persona)
            #expect(counts.tips >= 10)
            #expect(counts.jokes >= 20)
            #expect(counts.health >= 20)
        }
        #expect(CoachRhythm.engagementSec <= 80 / 1.3)
    }
}

struct SpeechCoachTests {
    @Test func coachTextAddsCadence() {
        #expect(SpeechEngine.coachText("Kid stay in it") == "Kid, stay in it.")
        #expect(SpeechEngine.breathChunks("Hold.. Now go.").count == 2)
    }
}
