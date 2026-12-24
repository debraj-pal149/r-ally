import Foundation

/// Rotating running tip / health tip / joke banks while cruising.
enum EngagementLines {
    enum Bucket: Int, CaseIterable {
        case runningTip
        case joke
        case healthTip
    }

    @MainActor
    static func line(persona: Persona.ID, elapsed: TimeInterval, sequence: Int, recent: [String]) -> String {
        // Weight the rotation toward jokes and health—the two categories runners
        // asked to hear more often—without dropping form coaching entirely.
        // Advance only when a line actually fires so a preempted slot cannot
        // silently skip the next joke or health beat.
        let rotation: [Bucket] = [.joke, .healthTip, .runningTip, .joke, .healthTip]
        let bucket = rotation[sequence % rotation.count]
        let bank = lines(persona: persona, bucket: bucket)
        let priors = recent + LifetimePromptMemory.shared.rejectionPriors
        let start = abs(Int(elapsed) + recent.count) % max(bank.count, 1)
        for offset in 0..<bank.count {
            let idx = (start + offset) % bank.count
            let candidate = bank[idx]
            if !PhraseFingerprint.isTooSimilar(candidate, to: priors) {
                return candidate
            }
        }
        return bank[start]
    }

    /// Static samples for cache priming (no MainActor / memory access).
    static func sampleBank(persona: Persona.ID) -> [String] {
        tips(for: persona).prefix(3).map { $0 }
            + jokes(for: persona).prefix(3).map { $0 }
            + health(for: persona).prefix(3).map { $0 }
    }

    static func bankCounts(persona: Persona.ID) -> (tips: Int, jokes: Int, health: Int) {
        (tips(for: persona).count, jokes(for: persona).count, health(for: persona).count)
    }

    private static func lines(persona: Persona.ID, bucket: Bucket) -> [String] {
        switch bucket {
        case .runningTip: return tips(for: persona)
        case .joke: return jokes(for: persona)
        case .healthTip: return health(for: persona)
        }
    }

    private static func tips(for p: Persona.ID) -> [String] {
        switch p {
        case .sarge, .major:
            [
                "Quick form check. Soft knees, tall spine, quiet shoulders. Hold that.",
                "Breathe in for three steps, out for two. Rhythm beats panic.",
                "Cadence up a notch. Shorter steps, quicker feet, same effort.",
                "Eyes ahead, not at your shoes. Drive from the hips and stay tall.",
                "Land under your center. Don't reach. Pull the road under you.",
                "Check the hands. Loose fists, elbows back, no wasted tension.",
                "On the climb, shorten the stride and keep the effort controlled.",
                "Let the feet turn over beneath you. Fast and compact beats long and heavy.",
                "Run tall through the hips. Do not fold when the road gets hard.",
                "Use the downhill, but keep the steps quick and land beneath your body.",
            ]
        case .southpaw, .whip:
            [
                "Stay light on the feet kid. Quick steps, loose hands, quiet jaw.",
                "Breathe like you mean it. Nose in, mouth out, keep the round honest.",
                "Don't slap the ground. Kiss it and roll. Soft landings win late rounds.",
                "Chin up, shoulders down. Looking tough starts with posture.",
                "Shorten the stride a hair and pick up the tempo. Stay mean.",
                "Loose hands kid. Save the squeeze for the finish, not every step.",
                "On this rise, shorten up and keep punching the ground behind you.",
                "Let those elbows swing back, champ. The legs will follow the rhythm.",
                "Keep your feet underneath you. Reaching forward only wastes the round.",
                "Downhill now, stay quick and light. Do not slam the brakes.",
            ]
        case .machine, .hardline:
            [
                "Optimize cadence. Quicker turnover, same power, less waste.",
                "Upright torso. Arms drive back. Forward is the only vector.",
                "Breathing protocol. Three in, two out. Lock the rhythm.",
                "Footstrike under the mass. No overstride. Efficiency first.",
                "Shoulders down. Jaw soft. Tension is stolen watts.",
                "Arm path check. Drive backward, not across the torso.",
                "Incline protocol. Shorten stride, preserve cadence, maintain effort.",
                "Reduce vertical bounce. Send the energy forward.",
                "Downhill control. Quick contacts, stable torso, no braking stride.",
                "Core stable. Hips forward. Keep the chassis aligned.",
            ]
        case .preacher, .steady:
            [
                "Settle tall. Soft knees. Let the breath lead the stride.",
                "Easy arms, quiet hands. The road meets you when you stay calm.",
                "Find a cadence you could hum to. Then stay with it.",
                "Look forward, not down. The path opens when you stand in it.",
                "Light feet, long spine. Effort without thrashing.",
                "Let the hands stay soft and the elbows drift behind you.",
                "On the hill, make the stride smaller and keep the breath peaceful.",
                "Feel the feet land beneath you, not far out in front.",
                "Keep the hips gently forward. Tall posture makes room for breath.",
                "Downhill, stay light and quick. Let gravity help without rushing you.",
            ]
        }
    }

    private static func jokes(for p: Persona.ID) -> [String] {
        switch p {
        case .sarge, .major:
            [
                "Why did the runner bring a ladder? To reach a new personal best.",
                "My GPS says you're crushing it. My stopwatch says don't get cocky.",
                "Running is free therapy. The sweat is just the co-pay.",
                "You vs. the couch. Spoiler. You're winning this round.",
                "Your comfort zone called in sick. Good. Keep moving.",
                "The hill has requested a ceasefire. Request denied.",
                "If excuses burned calories, we'd be done already.",
                "Your legs filed a grievance. Command rejected.",
                "That pace is classified. Keep it away from the couch.",
                "You paid for the whole road. Use it.",
                "The treadmill asked for backup. You chose the entire outdoors.",
                "Your alarm clock takes full credit for this run. Typical desk officer.",
                "The finish line submitted a complaint. You are approaching too aggressively.",
                "Your socks report difficult working conditions. Mission continues.",
                "The road is long because shortcuts failed inspection.",
                "Your watch wanted a quiet morning. Request denied.",
                "Gravity is doing its job. You are still doing yours better.",
                "The next lamp post looks nervous. Advance on it.",
                "Your legs asked for a committee meeting. Motion carried without them.",
                "This hill has terrible leadership. Take over.",
            ]
        case .southpaw, .whip:
            [
                "Kid, if this were easy they'd call it sitting. Keep swinging.",
                "Your shoes are filing a complaint. Tell them to toughen up.",
                "I told a hill to move. It laughed. So we ran it anyway.",
                "Champ, the only bad run is the one that stayed on the couch.",
                "The road threw a jab. Cute. Keep your feet moving.",
                "Your lungs are being dramatic. They've done this before.",
                "That hill talks big for something that cannot chase you.",
                "Kid, sweat is just your body leaking applause.",
                "Your watch says one more kilometre. I say it has excellent taste.",
                "The couch misses you. Let it learn independence.",
                "Kid, your shoelaces are the only things allowed to tie today.",
                "The road tried a feint. Nice try. Keep coming forward.",
                "Champ, your legs want a timeout. Wrong sport, keep moving.",
                "That puddle saw you coming and immediately lowered its expectations.",
                "Your watch is counting steps because it cannot throw punches.",
                "The hill brought height to a foot fight. Bad strategy.",
                "Kid, the finish line is playing hard to get. Chase it anyway.",
                "Your lungs sent a strongly worded letter. I filed it under later.",
                "The road has no corner stool. Good thing you do not need one.",
                "Champ, even your shadow is struggling to keep up.",
            ]
        case .machine, .hardline:
            [
                "Humor module online. Your pace is the punchline. Keep crushing it.",
                "Error four zero four. Quit not found. Continue sequence.",
                "Calories fear you. That is scientifically hilarious. Keep going.",
                "Motivation.exe is running. Do not close the window.",
                "Complaint detected. Permission denied. Maintain output.",
                "Couch compatibility test failed. Excellent result.",
                "Hill resistance identified. Applying legs.",
                "System alert. You are making this look suspiciously possible.",
                "Sarcasm battery full. Energy battery still operational.",
                "Rest-day software attempted installation. Blocked.",
                "Warning. Couch signal lost. Performance has improved.",
                "Stride update installed successfully. Restart not required.",
                "Hill detected. Confidence settings automatically increased.",
                "Your shoes requested lower bandwidth. Request timed out.",
                "Fatigue popup detected. Select continue forever.",
                "Road resistance remains stubbornly analog. Apply legs.",
                "System scan complete. Excuse files quarantined.",
                "Finish line loading. Do not unplug the runner.",
                "Comfort mode is unavailable in this region.",
                "Your pace has exceeded the couch's processing capacity.",
            ]
        case .preacher, .steady:
            [
                "Even the sidewalk is rooting for you. Quietly. Like sidewalks do.",
                "You are outrunning yesterday. Yesterday is not even dressed yet.",
                "If peace had a pace, you'd be close. Stay with this calm fire.",
                "The finish line called. It said take your time. Lie. Speed up a little.",
                "Your inner critic is out of breath. How peaceful.",
                "The hill is temporary. Your bragging rights are annoyingly permanent.",
                "A gentle reminder. Nobody has ever regretted passing a lamppost.",
                "Your shoes know the route. They're just pretending to need supervision.",
                "The breeze is free air-conditioning. Luxury run.",
                "You left the couch on read. Healthy boundaries.",
                "The road says it is a long story. You brought running shoes.",
                "Your watch is very supportive for something that only counts.",
                "That hill is just the earth forgetting to stay flat.",
                "Your shadow came along because it hates missing cardio.",
                "The next tree has been waiting all morning to see you pass.",
                "Your shoes are overqualified for sitting still.",
                "A kilometre is just a thousand tiny opportunities to look dramatic.",
                "The breeze heard you were warm and arrived underprepared.",
                "Your legs are composing a complaint in very breathless handwriting.",
                "You and the finish line are in a slow-burn romance. Keep going.",
            ]
        }
    }

    private static func health(for p: Persona.ID) -> [String] {
        switch p {
        case .sarge, .major:
            [
                "Sip water when you can. Dehydration makes quitters loud.",
                "Sharp pain is a stop signal. Dull burn is work. Know the difference.",
                "Warm muscles move better. You earned this stride. Protect it.",
                "After this, protein and sleep. Recovery is part of the mission.",
                "Hot day protocol. Ease the pace, drink early, and respect the heat.",
                "Cold day protocol. Stay covered until your engine is properly warm.",
                "Headache, chills, or dizziness means stop and cool down. No debate.",
                "Loose shoulders save energy. Tension is not toughness.",
                "Fuel longer runs before you feel empty. Late rescue is bad logistics.",
                "Recovery starts now. Smooth form beats reckless speed.",
                "Chest pain or unusual breathlessness means stop and get help. That is an order.",
                "Dark urine later means you need more fluids. Correct it early.",
                "Do not turn every run into a test. Easy effort builds durable fitness.",
                "If your form breaks badly, reduce pace before the body collects the debt.",
                "New pain that changes your stride is not weakness. Stop and assess it.",
                "Long run protocol. Take carbohydrates before energy falls off a cliff.",
                "Give hard sessions recovery space. Adaptation happens between missions.",
                "In humidity, effort rises before pace shows it. Adjust the objective.",
                "A gradual cooldown helps the system settle. Do not stop dead after the finish.",
                "Repeated soreness in one spot needs attention, not another motivational speech.",
            ]
        case .southpaw, .whip:
            [
                "Hydrate when you get a window kid. Dry mouths lose rounds.",
                "If something sharp lights up, we smart-stop. Heroics can wait.",
                "Fuel later. A real meal beats a sugar crash every time.",
                "Sleep is training too. Don't skip the quiet work tonight.",
                "Feeling dizzy or chilled? Stop the round, cool down, and get fluids.",
                "On hot roads, slow the opening pace. Save your best work for later.",
                "A little water early beats a desperate bottle late, kid.",
                "Keep the jaw loose and hands soft. Save that energy for the legs.",
                "Long run today? Carbs are corner support, not a character flaw.",
                "Recovery pace is still training. Smart fighters do not brawl every round.",
                "Chest pain or breathing that feels wrong ends the round. Get help, kid.",
                "If pain changes your stride, step out of the fight and check it.",
                "Humid day, champ. Judge the effort, not just the watch.",
                "Take fuel before the legs go empty. Good corners work early.",
                "Easy rounds build fighters too. You do not need a war every day.",
                "Cool down after the bell. Let the heart settle before you park it.",
                "One stubborn sore spot needs recovery and attention, not denial.",
                "If your form falls apart, back the pace off and keep the movement clean.",
                "Hard work needs sleep afterward. That is where the repair crew lives.",
                "Dark urine later means more water, kid. Listen before the body shouts.",
            ]
        case .machine, .hardline:
            [
                "Hydration check. Fluids in, output holds. Do not ignore thirst.",
                "Sharp pain equals abort. Muscular burn equals continue.",
                "Post-run protocol. Protein, carbs, sleep. Rebuild the system.",
                "Mobility later. Tight hips steal pace. Stay loose when you can.",
                "Thermal warning. In heat, reduce output and increase fluids.",
                "Dizziness, confusion, or chills. Terminate run and cool down.",
                "Fuel before depletion. Carbohydrates sustain long-duration output.",
                "Relax upper-body tension. Wasted force lowers efficiency.",
                "Easy sessions build the system. Maximum output is not daily protocol.",
                "Recovery input required. Fluids, food, and sleep complete the workout.",
                "Chest pain or abnormal breathing detected. Stop activity and seek assistance.",
                "Gait altered by pain. Terminate output and assess the fault.",
                "Humidity raises thermal load. Reduce pace to preserve safe effort.",
                "Carbohydrate input should precede depletion on extended sessions.",
                "Low-intensity volume is productive data. Maximum mode is not required daily.",
                "Cooldown protocol. Reduce gradually before returning to idle.",
                "Persistent localized pain requires diagnosis, not an output override.",
                "Form degradation increases cost. Lower pace and restore mechanics.",
                "Adaptation cycle requires recovery time after high-load work.",
                "Hydration status check later. Dark urine indicates insufficient fluid replacement.",
            ]
        case .preacher, .steady:
            [
                "Drink when you need. The body asks quietly before it shouts.",
                "Honor sharp pain with a stop. Honor fatigue with courage.",
                "Eat real food after. Your future self is already grateful.",
                "Rest is sacred too. Finish strong, then recover kindly.",
                "If heat makes you dizzy or chilled, stop and find shade. Listen early.",
                "Drink before thirst becomes a demand. Small sips are enough.",
                "On longer runs, a little carbohydrate can keep the road friendly.",
                "Let the shoulders fall away from the ears. Ease creates endurance.",
                "An easy day is not a lesser day. It is where strength settles in.",
                "Cool down gently after this. Your heart deserves a graceful landing.",
                "Chest pain or breathing that feels unusual means stop and ask for help.",
                "If pain changes the way you move, pause and care for it early.",
                "Humidity asks more of the body. Let effort guide you more than pace.",
                "On a long run, take energy before emptiness arrives.",
                "Gentle miles are part of growth. Not every day must prove something.",
                "Ease down slowly at the end and give the heart a calm return.",
                "A sore place that keeps returning deserves rest and professional attention.",
                "When form becomes strained, soften the pace and find clean movement again.",
                "Strength settles during recovery. Leave room for sleep and stillness.",
                "Notice hydration afterward. Very dark urine is a quiet request for more fluid.",
            ]
        }
    }
}
