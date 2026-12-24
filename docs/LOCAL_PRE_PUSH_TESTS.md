# Local pre-push tests

This repository uses `.githooks/pre-push` on Debraj's Mac. Every ordinary `git push` runs the complete R·ALLY iOS test suite first. A build or test failure cancels the push.

## Local setup

Run once per clone:

```bash
git config --local core.hooksPath .githooks
chmod +x .githooks/pre-push
```

The hook selects an installed iPhone 16 Pro, falling back to iPhone 17 Pro. To select another installed simulator for one push:

```bash
RALLY_TEST_SIMULATOR_ID=<simulator-udid> git push
```

Emergency bypass:

```bash
git push --no-verify
```

Use the bypass only when the test infrastructure itself is unavailable and run the full suite manually before release.
