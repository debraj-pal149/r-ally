"use strict";

const DEFAULT_FREE_RUN_LIMIT = 10;
const CURRENT_GRANT_VERSION = 1;
const RESERVATION_TTL_MS = 24 * 60 * 60 * 1000;

function clampFreeRunLimit(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return DEFAULT_FREE_RUN_LIMIT;
  return Math.min(10_000, Math.max(0, Math.trunc(parsed)));
}

function completedRuns(access) {
  const value = Number(access && access.freeRunsCompleted);
  return Number.isFinite(value) ? Math.max(0, Math.trunc(value)) : 0;
}

function timestampMillis(value) {
  if (!value) return null;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (value instanceof Date) return value.getTime();
  const parsed = Date.parse(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function subscriptionIsActive(access, nowMs = Date.now()) {
  const subscription = access && access.subscription;
  if (!subscription || subscription.active !== true) return false;
  const expiresAtMs = timestampMillis(subscription.expiresAt);
  return expiresAtMs === null || expiresAtMs > nowMs;
}

function reservationIsActive(access, nowMs = Date.now()) {
  const reservation = access && access.activeReservation;
  if (!reservation || typeof reservation.runId !== "string") return false;
  const expiresAtMs = timestampMillis(reservation.expiresAt);
  return expiresAtMs !== null && expiresAtMs > nowMs;
}

function makeInitialAccess({ setupCompleted = false, now = new Date() } = {}) {
  return {
    schemaVersion: 1,
    grantVersion: CURRENT_GRANT_VERSION,
    freeRunsCompleted: 0,
    setupCompleted: setupCompleted === true,
    subscription: {
      active: false,
      productId: null,
      expiresAt: null,
      environment: null,
      updatedAt: now,
    },
    createdAt: now,
    updatedAt: now,
  };
}

function publicAccessState(access, freeRunLimit, nowMs = Date.now()) {
  const limit = clampFreeRunLimit(freeRunLimit);
  const completed = completedRuns(access);
  const subscribed = subscriptionIsActive(access, nowMs);
  const reservation = reservationIsActive(access, nowMs) ? access.activeReservation : null;
  return {
    setupCompleted: access && access.setupCompleted === true,
    grantVersion: Number(access && access.grantVersion) || CURRENT_GRANT_VERSION,
    freeRunLimit: limit,
    freeRunsCompleted: completed,
    freeRunsRemaining: Math.max(0, limit - completed),
    subscriptionActive: subscribed,
    subscriptionProductId: subscribed ? access.subscription.productId || null : null,
    subscriptionExpiresAt: subscribed && access.subscription.expiresAt
      ? new Date(timestampMillis(access.subscription.expiresAt)).toISOString()
      : null,
    activeReservationId: reservation ? reservation.runId : null,
    canStartRun: subscribed || completed < limit,
    requiresPaywall: !subscribed && completed >= limit,
  };
}

function authorizeDecision(access, freeRunLimit, runId, nowMs = Date.now()) {
  if (subscriptionIsActive(access, nowMs)) {
    return { allowed: true, accessKind: "evolve", reservationRequired: false };
  }

  const limit = clampFreeRunLimit(freeRunLimit);
  const completed = completedRuns(access);
  if (completed >= limit) {
    return { allowed: false, reason: "free_runs_exhausted", reservationRequired: false };
  }

  if (reservationIsActive(access, nowMs)) {
    if (access.activeReservation.runId === runId) {
      return { allowed: true, accessKind: "free", reservationRequired: false, reused: true };
    }
    return { allowed: false, reason: "another_run_active", reservationRequired: false };
  }

  return { allowed: true, accessKind: "free", reservationRequired: true, reused: false };
}

function revenueCatEntitlement(subscriber, entitlementId, nowMs = Date.now()) {
  const entitlement = subscriber && subscriber.entitlements && subscriber.entitlements[entitlementId];
  if (!entitlement) return { active: false, productId: null, expiresAt: null };
  const expiresAtMs = entitlement.expires_date ? Date.parse(entitlement.expires_date) : null;
  const active = expiresAtMs === null || (Number.isFinite(expiresAtMs) && expiresAtMs > nowMs);
  return {
    active,
    productId: entitlement.product_identifier || null,
    expiresAt: Number.isFinite(expiresAtMs) ? new Date(expiresAtMs) : null,
  };
}

module.exports = {
  CURRENT_GRANT_VERSION,
  DEFAULT_FREE_RUN_LIMIT,
  RESERVATION_TTL_MS,
  authorizeDecision,
  clampFreeRunLimit,
  completedRuns,
  makeInitialAccess,
  publicAccessState,
  reservationIsActive,
  revenueCatEntitlement,
  subscriptionIsActive,
  timestampMillis,
};
