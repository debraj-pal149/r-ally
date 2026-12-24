# AI provider privacy operations

Last reviewed: 28 November 2026

This internal record complements the provider-neutral public privacy policy. Recheck it when an account plan, provider, model, API endpoint or retention setting changes.

## Data minimisation enforced in the app

- The AI text-generation payload does not include athlete name, email, account/UID, precise coordinates, raw heart rate, Apple Health records, age or weight.
- Custom rally-call text is normalized, redacted and limited to 160 characters before it is stored or used.
- The voice payload contains the final spoken line and voice configuration only. R·ALLY does not insert the athlete name into generated or fallback speech.
- A final outbound guard runs immediately before every AI text or cloud voice request. It locally redacts protected fragments, verifies the result, and continues the cloud request with `privacy_payload_sanitized`. If verification still fails, it prevents transmission and emits `privacy_payload_blocked`. Both events contain safe structural metadata only.

## Provider retention status

| Provider | Current operational status | Action |
|---|---|---|
| Anthropic API | Standard commercial/API retention can keep inputs and outputs for up to 30 days, subject to provider exceptions. | Keep public wording provider-neutral; minimize payloads and review account controls quarterly. |
| ElevenLabs | Zero Retention Mode is not assumed enabled. The API's `enable_logging=false` option is restricted to eligible accounts and is commonly associated with Enterprise eligibility. Enabling it without confirming eligibility could break Fish-to-ElevenLabs fallback. | Confirm eligibility in the account or in writing. Enable only after a no-cost entitlement is verified and test fallback before release. |
| Fish Audio | Public enterprise terms describe deletion after request processing for covered enterprise services, but the repository does not prove this app's account is covered by those terms or a no-training commitment. | Confirm the actual account plan, retention and training settings in the Fish dashboard or a signed DPA before making a stronger claim. |

## Official references

- Anthropic commercial data retention: <https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data>
- ElevenLabs Zero Retention Mode: <https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode>
- Fish Audio enterprise terms: <https://fish.audio/enterprise-terms/>

## Release check

1. Run `OutboundPrivacyGuardTests` and the full R·ALLY test suite.
2. Confirm both development and production Mixpanel schemas accept `privacy_payload_blocked`; never intentionally send a real private value to test production.
3. Test Fish success, Fish failure to ElevenLabs, and Apple fallback. If ElevenLabs Zero Retention Mode is later enabled, repeat the fallback test with the exact production entitlement.
4. Update this review date and the public privacy-policy date after a material processing change.
