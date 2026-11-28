# App Store Connect — Listing for R·ALLY

Paste into **App Store Connect → Your App → iOS App → version 1.0**.  
Screenshots: **not ready yet** — capture next; target `screenshots/asc/` at **1320 × 2868** (iPhone 6.9" / Dynamic Island large). Do not submit without them.

Copy below follows the same plain language as the app welcome flow and [runwithrally.app](https://runwithrally.app).

---

## Name (30 max)

```
R·ALLY
```

Fallback if the middle dot is rejected: `R-ALLY`  
If the name is taken: `RALLY Run Coach`

## Subtitle (30 max)

```
Running coach in your ear
```

## Promotional text (optional, 170 max)

```
Your own running coach, in your ear. Pace updates, encouragement, and a push when you need one.
```

## Description

```
A running coach in your ear.

Your own running coach talks to you while you run. You get pace updates, encouragement, and a push when you need one.

How it works
• Pick your coach. Eight coaches. Hear them before you choose.
• Start your run. Hit start and get moving. R·ALLY tracks your pace, distance and cadence.
• Keep moving. Your coach keeps you updated and cheers you on. If you start slowing down, you get an extra push.

After the run
See your route, pace, time, calories and the moments you kept going. Save the run to Apple Health. Share the card if you want.

No ads. Account is optional — use it as a guest, or sign in with Apple or Google to sync. Apple Health and Strava are optional. You control permissions on your phone.

R·ALLY is a running aid, not medical advice. Stop if something feels wrong.

Privacy: https://runwithrally.app/privacy
Terms: https://runwithrally.app/terms
```

## Keywords (100 max, commas, no spaces)

```
running,coach,gps,pace,motivation,audio,cadence,tracker,workout,fitness,voice,earbuds,run
```

(89 characters. Separate `running` + `coach` for search; no competitor names.)

## URLs

| Field | Value |
|---|---|
| Support URL | `https://runwithrally.app` |
| Marketing URL (optional) | `https://runwithrally.app` |
| Privacy Policy URL | `https://runwithrally.app/privacy` |
| Support email | `debraj@theminarnet.com` |

## Category

- Primary: **Health & Fitness**
- Secondary: **Sports**

## Age rating

Complete the questionnaire as a personal fitness / running aid (no social feed, no unrestricted web browsing in-app, no mature content, no medical claims).

Expected: **4+**

Coach lines and run history are private to the person using the app.

## Copyright

```
2026 Aagen Tech Private Limited
```

## What’s New (1.0)

```
First release.
```

## App Review notes

Paste into **App Review Information → Notes** (and into the Resolution Center reply if asked).

```
SCREEN RECORDING
Physical-device recording of a typical flow (launch → welcome/setup or skip → Run home → Let’s Rally → short run with earbuds → finish → Activity → Corner links → optional Profile sign-in → delete profile if signed in):
[PASTE UNLISTED YOUTUBE URL]

1) PURPOSE AND AUDIENCE
R·ALLY is a free running coach in your ear. While you run, it tracks pace, distance and cadence on iPhone and speaks short coach lines — pace updates, encouragement, and an extra push if you start slowing down. After the run you see route, time, calories and the moments you kept going; optional Apple Health save and Strava upload. Audience: everyday runners. Not a social network, not a training-plan app, not a medical product. Guest mode works with no account.

2) HOW TO ACCESS / DEMO
No demo account is required. Guest mode works immediately.
1. Launch the app. Finish or skip Welcome / short setup.
2. Run tab — pick a coach if needed, set distance, tap Let’s Rally.
3. Allow Location (and Motion if asked). Walk or run briefly outdoors so GPS/motion update; hear coach lines. Pause / Mute / hold End work on the live screen.
4. After finish — summary, then Activity for history.
5. Corner — Privacy Policy, website (runwithrally.app), Terms, Support.
6. Optional: Profile — Sign in with Apple or Google to sync profile and run history. Not required for core use.
7. Account deletion (only if signed in): Profile → delete profile / synced data. Guest users have no server account to delete; local data is removed by deleting the app. Export history is available on Profile.

3) EXTERNAL SERVICES (core)
- Apple: Sign in with Apple, HealthKit (optional), location/motion, App Store
- Google: Firebase Authentication, Cloud Firestore (sync when signed in), Google Sign-In
- Mixpanel: product analytics (usage events; always on when configured; not used for advertising tracking; no in-app off switch — see privacy policy)
- Voice TTS (e.g. Fish Audio / ElevenLabs) for spoken coach lines
- Anthropic for coach text / run report when that path is used
- Strava: optional connect + upload when the user chooses
Privacy policy: https://runwithrally.app/privacy
Support: debraj@theminarnet.com

4) REGIONAL DIFFERENCES
The app functions consistently across all regions where it is available. No region-specific features, content packs, or restricted modes.

5) REGULATED INDUSTRY / PROTECTED MATERIAL
Not applicable. R·ALLY is a personal running aid / motivation app. It does not operate in a highly regulated industry and does not redistribute protected third-party media libraries. Coach audio is generated or synthesized for the user, not a licensed music catalog.

6) OTHER
No in-app purchases in 1.0. No user-generated public content, feeds, or messaging — runs and coach history are private to the user. No content reporting/blocking UI is applicable. Free app. Release builds hide DEBUG-only “Show welcome again.”
```

## Screenshot captions (on the image) — when you shoot

1. **Pick your coach.** — Hear them before you choose.  
2. **Start your run.** — Pace, distance and cadence as you go.  
3. **Keep moving.** — If you slow down, you get an extra push.  
4. **Keep the proof.** — Route, time and the moments you kept going.  
5. **Run harder with a coach in your ear.** — *(Welcome / brand)*

## Screenshot files (1320 × 2868, iPhone 6.9") — TODO

| Order | Planned file | What’s on it |
|---|---|---|
| 1 | `screenshots/asc/store-01-home.png` | Run home + Let’s Rally |
| 2 | `screenshots/asc/store-02-live.png` | Live run + spoken coach line |
| 3 | `screenshots/asc/store-03-coaches.png` | Coach picker |
| 4 | `screenshots/asc/store-04-activity.png` | Summary or Activity proof |
| 5 | `screenshots/asc/store-05-welcome.png` | Welcome |

Upload to the **iPhone 6.9"** / Dynamic Island large slot. Preview video optional — skip for 1.0.

**Status: screenshots not started — required before submit.**

---

## Internal only (do not paste into ASC)

**Wedge vs competitors:** NRC = guided-run library + plans; Runna = race plans; Strava = social log. R·ALLY = live fade-aware coach in ear on phone. Do not claim Watch-native app, training plans, or social feed.

**Website source of truth:** hero lede + How it works + After the run on runwithrally.app. Listing copy should stay readable to someone who has never opened the app.
