import Foundation

struct HomeTagline: Identifiable, Equatable {
    let id: String
    let lines: [String]
    let attribution: String?

    init(_ id: String, _ lines: [String], attribution: String? = nil) {
        self.id = id
        self.lines = lines
        self.attribution = attribution
    }
}

/// The complete Home hero content and rotation policy live here so copy and timing
/// can be adjusted without touching layout code.
enum HomeTaglineConfig {
    static let minimumDurationSeconds = 2 * 86_400
    static let maximumDurationSeconds = 4 * 86_400
    static let rotationCheckIntervalSeconds = min(3_600, max(1, minimumDurationSeconds / 5))

    static let taglines: [HomeTagline] = [
        // R·ALLY originals approved for the Home screen.
        HomeTagline("street", ["THE STREET DOESN’T", "CARE. WE DO."]),
        HomeTagline("no-crowd", ["NO CROWD. NO CAMERA.", "STILL SHOW UP."]),
        HomeTagline("unimpressed", ["NOT FEELING IT?", "DO IT UNIMPRESSED."]),
        HomeTagline("excuses-shoes", ["YOUR EXCUSES DON’T", "HAVE RUNNING SHOES."]),
        HomeTagline("days-count", ["SOME DAYS FLY.", "SOME DAYS FIGHT.", "BOTH COUNT."]),
        HomeTagline("start-ugly", ["THE PLAN: START UGLY.", "FINISH PROUD."]),
        HomeTagline("sign", ["YOU DON’T NEED A SIGN.", "THIS IS IT."]),
        HomeTagline("pace-grit", ["PACE FADES.", "GRIT DOESN’T."]),
        HomeTagline("today", ["NO PERFECT DAY.", "JUST TODAY."]),
        HomeTagline("future-self", ["MAKE YOUR FUTURE SELF", "NERVOUS."]),
        HomeTagline("hard-part", ["THE HARD PART", "IS THE PART", "THAT CHANGES YOU."]),
        HomeTagline("one-more-k", ["TIRED IS REAL.", "SO IS ONE MORE K."]),
        HomeTagline("rude-to-stop", ["YOU CAME THIS FAR.", "BE RUDE TO STOP NOW."]),
        HomeTagline("comeback", ["THE COMEBACK", "STARTS QUIETLY."]),
        HomeTagline("doubt-money", ["RUN LIKE YOUR DOUBT", "OWES YOU MONEY."]),
        HomeTagline("discipline", ["DISCIPLINE LOOKS GOOD", "ON YOU."]),
        HomeTagline("needs-to-happen", ["NOT EVERY RUN", "NEEDS TO SLAP.", "IT NEEDS TO HAPPEN."]),
        HomeTagline("bad-day", ["BAD DAY?", "TAKE IT OUTSIDE."]),
        HomeTagline("goal-ready", ["THE GOAL ISN’T READY.", "GO ANYWAY."]),
        HomeTagline("one-more-mile", ["ONE MORE MILE.", "THEN LIE AGAIN."]),
        HomeTagline("keep-promise", ["KEEP THE PROMISE", "NOBODY ELSE HEARD."]),

        // Verified quotations, displayed with attribution.
        HomeTagline("kipchoge", ["“NO HUMAN", "IS LIMITED.”"], attribution: "ELIUD KIPCHOGE"),
        HomeTagline("kobe", ["“JOB’S NOT", "FINISHED.”"], attribution: "KOBE BRYANT"),
        HomeTagline("mandela", ["“IT ALWAYS SEEMS", "IMPOSSIBLE", "UNTIL IT’S DONE.”"], attribution: "NELSON MANDELA"),
        HomeTagline("mlk", ["“WHATEVER YOU DO,", "YOU HAVE TO KEEP", "MOVING FORWARD.”"], attribution: "MARTIN LUTHER KING JR."),
        HomeTagline("ali", ["“WHAT YOU’RE THINKING", "IS WHAT YOU’RE", "BECOMING.”"], attribution: "MUHAMMAD ALI"),
        HomeTagline("rowling", ["“ROCK BOTTOM BECAME", "THE SOLID FOUNDATION", "ON WHICH I REBUILT MY LIFE.”"], attribution: "J.K. ROWLING"),
        HomeTagline("jobs", ["“THE ONLY WAY TO", "DO GREAT WORK IS TO", "LOVE WHAT YOU DO.”"], attribution: "STEVE JOBS"),
        HomeTagline("bolt", ["“I’LL JUST KEEP", "DOING THE WORK.”"], attribution: "USAIN BOLT"),
        HomeTagline("serena", ["“I HAVE TO BE WILLING", "TO DO THE WORK.”"], attribution: "SERENA WILLIAMS"),
        HomeTagline("roosevelt", ["“THE CREDIT BELONGS", "TO THE ONE WHO IS", "ACTUALLY IN THE ARENA.”"], attribution: "THEODORE ROOSEVELT"),
        HomeTagline("obama", ["“WE JUST HAVE TO HAVE", "THE COURAGE TO KEEP", "MOVING FORWARD.”"], attribution: "BARACK OBAMA"),
        HomeTagline("coventry", ["“SETBACKS DO NOT", "DEFINE YOU.”"], attribution: "KIRSTY COVENTRY"),
    ]
}

enum HomeTaglineRotation {
    static let selectedIDKey = "home.tagline.selectedID"
    static let expiresAtKey = "home.tagline.expiresAt"

    static func current(
        now: Date = Date(),
        defaults: UserDefaults = .standard,
        chooseIndex: (Int) -> Int = { Int.random(in: 0..<$0) },
        chooseDurationSeconds: (ClosedRange<Int>) -> Int = { Int.random(in: $0) }
    ) -> HomeTagline {
        let savedID = defaults.string(forKey: selectedIDKey)
        let saved = HomeTaglineConfig.taglines.first { $0.id == savedID }
        let expiry = defaults.object(forKey: expiresAtKey) as? Date

        if let saved, let expiry, now < expiry,
           expiry.timeIntervalSince(now) <= TimeInterval(HomeTaglineConfig.maximumDurationSeconds) + 1 {
            return saved
        }

        let candidates = HomeTaglineConfig.taglines.filter { $0.id != savedID }
        let pool = candidates.isEmpty ? HomeTaglineConfig.taglines : candidates
        let safeIndex = min(max(chooseIndex(pool.count), 0), pool.count - 1)
        let selected = pool[safeIndex]
        let durationRange = HomeTaglineConfig.minimumDurationSeconds...HomeTaglineConfig.maximumDurationSeconds
        let duration = min(max(chooseDurationSeconds(durationRange), durationRange.lowerBound), durationRange.upperBound)
        let expiryDate = now.addingTimeInterval(TimeInterval(duration))

        defaults.set(selected.id, forKey: selectedIDKey)
        defaults.set(expiryDate, forKey: expiresAtKey)
        return selected
    }
}
