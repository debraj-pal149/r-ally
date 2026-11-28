# App Store Connect — App Privacy answers for R·ALLY

Fill **App Store Connect → Your App → App Privacy** to match the live app and `website/privacy.html`.  
Privacy Manifest in the binary: `app/RAlly/RAlly/PrivacyInfo.xcprivacy` (`NSPrivacyTracking` = false).

**Do not** claim an in-app analytics off switch. Mixpanel is always on when a token is configured.

---

## Do you collect data?

**Yes.**

---

## Data types (declare these)

| Type | Linked to identity? | Used for tracking? | Purposes |
|---|---|---|---|
| **Precise Location** | Yes | No | App Functionality — GPS pace, distance, on-device route. Precise track is **not** sent to Mixpanel or cloud sync. |
| **Health & Fitness** | Yes | No | App Functionality — motion/cadence; optional heart rate / energy (Health or Bluetooth); optional write to Apple Health; optional Strava upload. |
| **User ID** (Firebase uid) | Yes | No | App Functionality (sync), Analytics (Mixpanel when signed in) |
| **Email address** | Yes | No | App Functionality (from Apple/Google if provided) |
| **Name** | Yes | No | App Functionality (athlete / Profile display) |
| **Other user content** | Yes | No | App Functionality — coach choice, rally-call text, settings, synced run summaries (stats, not precise GPS); coach lines may go to TTS; basic run facts may go to a run-report provider |
| **Product interaction** | Yes (signed in) / install id when guest | No | Analytics (Mixpanel), App Functionality |
| **Device ID** | Yes | No | Analytics only (Mixpanel anonymous install id; not IDFA) |

Do **not** declare unless you add them later: Contacts, Photos, Financial, Advertising Data, Sensitive Info.

---

## Tracking

**No** — R·ALLY does not use data to track users across other companies’ apps/websites for ads.  
`NSPrivacyTracking` in the privacy manifest is `false`. Do not enable App Tracking Transparency unless that changes.

---

## Third-party partners (nutrition label partners)

- **Apple** — Sign in with Apple, HealthKit (optional), App Store, on-device sensors  
- **Google** — Firebase Auth, Firestore (sign-in + sync), Google Sign-In  
- **Mixpanel** — product analytics (always on; not advertising tracking)  
- **Voice / LLM providers** (when used) — e.g. Fish Audio, ElevenLabs, Anthropic for coach audio / report text  
- **Strava** — only if the user connects and uploads  

Partners are declared via the data-type answers above, not a free-text vendor essay.

---

## Privacy Policy URL

`https://runwithrally.app/privacy`

---

## Notes for reviewers

- Guest mode works with no account.  
- Delete profile is under Profile when signed in.  
- Export history is on Profile.  
- Precise GPS stays on device for maps/export; synced history is stats, not the full track.  
- Privacy policy, terms, and support are linked from Corner.  
- Product analytics: Mixpanel always on when configured; deletion requests for analytics tied to a signed-in account via email (see privacy policy).  

---

## Portal checklist

1. [ ] Publish App Privacy from this table  
2. [ ] Privacy Policy URL = `https://runwithrally.app/privacy`  
3. [ ] Live policy has **no** “turn off analytics in Settings/Corner”  
4. [ ] Uploaded binary’s `PrivacyInfo.xcprivacy` still matches  
5. [ ] Listing / Review Notes do not contradict this pack (`docs/ASC_LISTING.md`)  
