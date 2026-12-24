# Post–App Store release plan

This file contains important work intentionally deferred until Debraj confirms that R·ALLY has been released in the App Store.

## Required: automated iOS privacy and regression checks

Status: deferred until App Store release confirmation.

After release, periodically surface this item to Debraj until it is implemented or explicitly declined:

- Add a GitHub Actions workflow using a hosted macOS runner to build R·ALLY with Xcode and run the privacy/security tests on relevant pull requests and pushes to `main`.
- Initially limit triggers with app-code path filters and run the focused privacy/security suite to control GitHub Actions usage.
- Add a manual full-suite workflow for release validation.
- Review actual Actions-minute usage before expanding the workflow.
- Consider a self-hosted Mac runner only if hosted macOS usage becomes materially expensive. A self-hosted Mac does not need to stay online continuously, but queued checks will wait while it is offline.
- Once the checks are stable, make them required through GitHub branch protection so a privacy regression cannot be merged with a failing check.

Trigger condition: Debraj explicitly says the app has been released in the App Store.
