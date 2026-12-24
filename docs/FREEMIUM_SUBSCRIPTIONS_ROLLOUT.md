# RALLY Evolve subscription rollout

## Confirmed product decisions

- Plan name: **RALLY Evolve**
- Free allowance: **10 fresh free runs per account** when freemium launches
- Historic runs completed before the freemium launch do not consume the allowance
- Monthly subscription: **US$7.99 per month**
- Annual subscription: **US$80.99 per year**
- Annual equivalent: approximately **US$6.75 per month**
- Annual saving compared with 12 monthly payments: **US$14.89 (approximately 15.5%)**
- Current Evolve feature: **Unlimited runs**
- Warning: shown only after the ninth free run
- Paywall: shown after the tenth run's summary and before any later run
- Account creation or sign-in is required before the first run
- The account screen explains that the first 10 runs are free and that an account keeps the allowance and run history associated with the user across devices

The app must display prices returned by Apple StoreKit so that customers see the correct localized price and currency. The US prices above are the intended App Store Connect prices, subject to confirming that Apple offers those exact price points.

## Evolve paywall content

### Title

**Evolve with RALLY**

### Benefit

- **Unlimited runs**

Do not claim additional paid features until they exist. New Evolve benefits can be added to this list later.

### Purchase choices

- **Monthly — US$7.99/month**
- **Annual — US$80.99/year**
  - Approximately US$6.75/month
  - Save approximately 15% compared with monthly

The paywall must also contain:

- A clear statement that subscriptions renew automatically unless cancelled
- The billing period and total price for each option
- Subscribe button
- Restore Purchases button
- Manage Subscription link for existing subscribers
- Privacy Policy link
- Terms of Use link

## Apple billing behavior

Both products will be configured as Apple auto-renewable subscriptions.

- Apple asks the customer to confirm the purchase using the App Store purchase sheet.
- Apple charges the customer's App Store payment method.
- A monthly subscription renews and is charged automatically each month until the customer cancels it.
- An annual subscription renews and is charged automatically each year until the customer cancels it.
- Apple handles payment collection, renewal attempts, refunds, supported currencies and customer receipts.
- RALLY unlocks Evolve only while Apple/RevenueCat reports an active entitlement, including any deliberately supported billing grace period.
- Cancelling stops the next renewal; it does not normally remove access before the already-paid period ends.
- If payment fails, Apple may retry collection. RALLY must follow the verified subscription state instead of assuming payment succeeded.

## Implementation and release checklist

### 1. Implement locally

- [x] Add the mandatory account flow and free-runs explanation to onboarding
- [x] Preserve completed setup for returning accounts
- [x] Grant every eligible existing account 10 fresh free runs exactly once
- [x] Add the protected Firebase free-run configuration and account access state
- [x] Add secure run authorization, completion and expired-reservation functions
- [x] Add RevenueCat and associate its app-user ID with the Firebase UID
- [x] Add RALLY Evolve monthly and annual product identifiers
- [x] Build the Evolve paywall and subscription-state handling
- [x] Add run-nine warning and post-run-ten paywall behavior
- [ ] Use centralized semantic colors from `Theme.swift` and verify light and dark modes

### 2. Validate locally

- [x] Add unit tests for run limits, existing-user grants and returning-user routing
- [x] Add Firebase emulator tests for protected counters and Firestore rules
- [ ] Test purchase states with an Xcode StoreKit configuration
- [ ] Test successful purchase, cancellation, expiration, refund, billing failure and restore states
- [ ] Test reinstall and multi-device account behavior
- [x] Confirm that changing an app-local value cannot change the server-authoritative allowance

The protected `appConfig/freemium` document must contain both `freeRunLimit` and the production `launchAt` timestamp. The launch timestamp lets the backend recognize a returning pre-freemium account on a newly installed device without mistaking a newly created account for someone who already completed setup.

### 3. Configure Apple and RevenueCat

- [ ] Confirm the Paid Applications Agreement is active
- [ ] Confirm banking and tax information is complete
- [ ] Create one RALLY Evolve subscription group in App Store Connect
- [ ] Create the monthly product at the intended US$7.99 price point
- [ ] Create the annual product at the intended US$80.99 price point
- [ ] Add subscription names, descriptions, territories and review screenshots
- [ ] Connect App Store Connect to RevenueCat
- [ ] Create the `rally_evolve` entitlement and attach both products
- [ ] Configure production and sandbox server notifications

### 4. Test Apple Sandbox on a real device

- [ ] Create at least one Sandbox Apple Account in App Store Connect
- [ ] Install a development-signed RALLY build from Xcode on a real iPhone
- [ ] Sign in to the Sandbox Apple Account under iPhone Developer settings
- [ ] Purchase the monthly plan without a real charge
- [ ] Purchase the annual plan without a real charge
- [ ] Verify accelerated renewal and expiration events reach RevenueCat and Firebase
- [ ] Verify cancellation, billing failure, refund and Restore Purchases
- [ ] Clear sandbox purchase history and repeat the critical path

TestFlight is optional for this rollout, not a required phase. It remains useful for testing the exact uploaded build or involving another tester, but thorough real-device sandbox testing from Xcode can be completed before submission without it.

### 5. Finalize legal and App Store information

- [ ] Update the Privacy Policy for mandatory accounts, Firebase access records, RevenueCat and subscription-event processing
- [ ] Update the Terms for 10 free runs, Evolve, automatic renewal, cancellation, refunds and paid access
- [ ] Update App Store privacy disclosures
- [ ] Update App Store listing text and screenshots where paid access is shown
- [ ] Add subscription terms, Privacy Policy and Terms links to the paywall
- [ ] Add App Review notes explaining login, the free-run allowance and how to reach/test the paywall
- [ ] Provide App Review with a working review account or clear account-creation instructions

### 6. Submit for App Review

- [ ] Upload the release build
- [ ] Attach the monthly and annual subscriptions to the submission
- [ ] Confirm both subscription products are Ready for Review
- [ ] Submit the app version and subscriptions together
- [ ] Monitor App Store Connect and answer reviewer questions

### 7. Approve release and monitor production

- [ ] Release only after the app and both subscriptions are approved
- [ ] Perform one production smoke test without making repeated real purchases
- [ ] Monitor Firebase Functions, Firestore, RevenueCat and purchase-error analytics
- [ ] Confirm Apple server notifications update entitlement state correctly
- [ ] Confirm existing users receive exactly one fresh 10-run grant
- [ ] Watch support messages and paywall conversion/errors during the first release period
- [ ] Keep Firebase billing alerts and the Cloud Functions spend cap enabled

## Current infrastructure status

- [x] Firebase Authentication and Firestore already exist in RALLY
- [x] Firebase Cloud Functions source already exists
- [x] The RALLY Firebase project is configured on the Blaze plan
- [x] Freemium and subscription implementation has been added locally

## Local verification completed

- The full iOS unit-test suite builds and passes with RevenueCat 5.99.2 linked.
- The backend free-run logic tests pass.
- The Firebase emulator rules tests pass and confirm that clients cannot alter counters, completed-run records or the allowance configuration.
- The Xcode StoreKit configuration is connected to the RAlly run scheme. Interactive purchase-state checks remain intentionally manual because Apple purchase sheets, cancellation, refund and billing-retry controls must be driven in Xcode's StoreKit transaction manager.

