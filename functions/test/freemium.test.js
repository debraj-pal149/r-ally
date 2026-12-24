"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const {
  authorizeDecision,
  clampFreeRunLimit,
  makeInitialAccess,
  publicAccessState,
  revenueCatEntitlement,
  subscriptionIsActive,
} = require("../freemium");

test("defaults the free-run limit to ten and clamps invalid values", () => {
  assert.equal(clampFreeRunLimit(undefined), 10);
  assert.equal(clampFreeRunLimit("20"), 20);
  assert.equal(clampFreeRunLimit(-2), 0);
});

test("new accounts receive a fresh grant independent of historic workouts", () => {
  const access = makeInitialAccess({ setupCompleted: true });
  const state = publicAccessState(access, 10);
  assert.equal(state.freeRunsCompleted, 0);
  assert.equal(state.freeRunsRemaining, 10);
  assert.equal(state.canStartRun, true);
  assert.equal(state.setupCompleted, true);
});

test("run ten is authorized and run eleven is denied", () => {
  const beforeTen = makeInitialAccess();
  beforeTen.freeRunsCompleted = 9;
  assert.deepEqual(
    authorizeDecision(beforeTen, 10, "run-number-ten"),
    { allowed: true, accessKind: "free", reservationRequired: true, reused: false }
  );

  const exhausted = makeInitialAccess();
  exhausted.freeRunsCompleted = 10;
  assert.deepEqual(
    authorizeDecision(exhausted, 10, "run-number-eleven"),
    { allowed: false, reason: "free_runs_exhausted", reservationRequired: false }
  );
  assert.equal(publicAccessState(exhausted, 10).requiresPaywall, true);
});

test("an active reservation is idempotent but blocks a second device", () => {
  const now = Date.now();
  const access = makeInitialAccess();
  access.activeReservation = {
    runId: "same-run-id",
    expiresAt: new Date(now + 60_000),
  };
  assert.equal(authorizeDecision(access, 10, "same-run-id", now).allowed, true);
  assert.equal(authorizeDecision(access, 10, "different-run-id", now).reason, "another_run_active");
});

test("an expired reservation no longer blocks a run", () => {
  const now = Date.now();
  const access = makeInitialAccess();
  access.activeReservation = {
    runId: "old-run-id",
    expiresAt: new Date(now - 1),
  };
  const decision = authorizeDecision(access, 10, "new-run-id", now);
  assert.equal(decision.allowed, true);
  assert.equal(decision.reservationRequired, true);
});

test("an active Evolve subscription bypasses the free-run limit", () => {
  const now = Date.now();
  const access = makeInitialAccess();
  access.freeRunsCompleted = 10;
  access.subscription = {
    active: true,
    productId: "com.rally.RAlly.evolve.monthly",
    expiresAt: new Date(now + 60_000),
  };
  assert.equal(subscriptionIsActive(access, now), true);
  assert.equal(authorizeDecision(access, 10, "paid-run-id", now).accessKind, "evolve");
  assert.equal(publicAccessState(access, 10, now).requiresPaywall, false);
});

test("RevenueCat entitlement parsing rejects expired subscriptions", () => {
  const now = Date.now();
  const active = revenueCatEntitlement({ entitlements: { rally_evolve: {
    product_identifier: "monthly",
    expires_date: new Date(now + 60_000).toISOString(),
  } } }, "rally_evolve", now);
  const expired = revenueCatEntitlement({ entitlements: { rally_evolve: {
    product_identifier: "monthly",
    expires_date: new Date(now - 60_000).toISOString(),
  } } }, "rally_evolve", now);
  assert.equal(active.active, true);
  assert.equal(expired.active, false);
});
