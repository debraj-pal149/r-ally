/**
 * Strava OAuth token exchange / refresh.
 * Client never holds STRAVA_CLIENT_SECRET — only this function does.
 *
 * Runtime is Node 22. Node 20 was decommissioned on 2026-10-30.
 * Deploy (Blaze required):
 *   firebase functions:secrets:set STRAVA_CLIENT_SECRET --project r-ally-2e048
 *   firebase deploy --only functions:stravaOAuth --project r-ally-2e048
 *
 * Env (non-secret):
 *   firebase functions:config:set strava.client_id="YOUR_ID"
 *   or set STRAVA_CLIENT_ID in the function params below via defineString.
 */
const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret, defineString } = require("firebase-functions/params");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { FieldValue, Timestamp, getFirestore } = require("firebase-admin/firestore");
const {
  CURRENT_GRANT_VERSION,
  DEFAULT_FREE_RUN_LIMIT,
  RESERVATION_TTL_MS,
  authorizeDecision,
  clampFreeRunLimit,
  makeInitialAccess,
  publicAccessState,
  revenueCatEntitlement,
} = require("./freemium");

initializeApp();
const db = getFirestore();

const stravaClientId = defineString("STRAVA_CLIENT_ID", { default: "" });
const stravaClientSecret = defineSecret("STRAVA_CLIENT_SECRET");
const revenueCatWebhookAuth = defineSecret("REVENUECAT_WEBHOOK_AUTH");
const revenueCatSecretApiKey = defineSecret("REVENUECAT_SECRET_API_KEY");

const functionRegion = "asia-south1";
const evolveEntitlementId = "rally_evolve";

function requireUid(request) {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to continue.");
  return uid;
}

function validateId(value, field) {
  if (typeof value !== "string" || value.length < 8 || value.length > 128 || !/^[A-Za-z0-9._-]+$/.test(value)) {
    throw new HttpsError("invalid-argument", `${field} is invalid.`);
  }
  return value;
}

async function accessInputs(transaction, uid) {
  const accessRef = db.collection("access").doc(uid);
  const configRef = db.collection("appConfig").doc("freemium");
  const profileRef = db.collection("users").doc(uid).collection("profile").doc("main");
  const [accessSnap, configSnap, profileSnap] = await Promise.all([
    transaction.get(accessRef),
    transaction.get(configRef),
    transaction.get(profileRef),
  ]);
  const config = configSnap.exists ? configSnap.data() : {};
  const limit = clampFreeRunLimit(config.freeRunLimit ?? DEFAULT_FREE_RUN_LIMIT);
  const launchAtMs = config.launchAt && typeof config.launchAt.toMillis === "function"
    ? config.launchAt.toMillis()
    : 0;
  return { accessRef, accessSnap, profileSnap, limit, launchAtMs };
}

function normalizeAccess(accessSnap, profileSnap, legacySetupCompleted, now) {
  if (accessSnap.exists) return accessSnap.data();
  return makeInitialAccess({
    setupCompleted: legacySetupCompleted === true,
    now,
  });
}

async function initializeAccessForRequest(request) {
  const uid = requireUid(request);
  const localLegacySetupCompleted = request.data && request.data.legacySetupCompleted === true;
  const userRecord = await getAuth().getUser(uid);
  const accountCreatedAtMs = Date.parse(userRecord.metadata.creationTime || "");
  return db.runTransaction(async (transaction) => {
    const now = new Date();
    const inputs = await accessInputs(transaction, uid);
    const preFreemiumCloudProfile = inputs.profileSnap.exists &&
      inputs.launchAtMs > 0 &&
      Number.isFinite(accountCreatedAtMs) &&
      accountCreatedAtMs < inputs.launchAtMs;
    const access = normalizeAccess(
      inputs.accessSnap,
      inputs.profileSnap,
      localLegacySetupCompleted || preFreemiumCloudProfile,
      now
    );
    if (!inputs.accessSnap.exists) transaction.create(inputs.accessRef, access);
    return publicAccessState(access, inputs.limit, now.getTime());
  });
}

exports.initializeAccess = onCall({ region: functionRegion }, initializeAccessForRequest);
exports.getAccessState = onCall({ region: functionRegion }, initializeAccessForRequest);

exports.completeSetup = onCall({ region: functionRegion }, async (request) => {
  const uid = requireUid(request);
  return db.runTransaction(async (transaction) => {
    const now = new Date();
    const inputs = await accessInputs(transaction, uid);
    const access = normalizeAccess(inputs.accessSnap, inputs.profileSnap, true, now);
    access.setupCompleted = true;
    access.updatedAt = now;
    transaction.set(inputs.accessRef, access, { merge: true });
    return publicAccessState(access, inputs.limit, now.getTime());
  });
});

exports.authorizeRun = onCall({ region: functionRegion }, async (request) => {
  const uid = requireUid(request);
  const runId = validateId(request.data && request.data.runId, "runId");
  return db.runTransaction(async (transaction) => {
    const now = new Date();
    const inputs = await accessInputs(transaction, uid);
    const access = normalizeAccess(inputs.accessSnap, inputs.profileSnap, false, now);
    const decision = authorizeDecision(access, inputs.limit, runId, now.getTime());
    if (!decision.allowed) {
      if (!inputs.accessSnap.exists) transaction.create(inputs.accessRef, access);
      return { ...decision, state: publicAccessState(access, inputs.limit, now.getTime()) };
    }

    if (decision.reservationRequired) {
      access.activeReservation = {
        runId,
        createdAt: Timestamp.fromDate(now),
        expiresAt: Timestamp.fromMillis(now.getTime() + RESERVATION_TTL_MS),
      };
      access.updatedAt = now;
      transaction.set(inputs.accessRef, access, { merge: true });
    } else if (!inputs.accessSnap.exists) {
      transaction.create(inputs.accessRef, access);
    }

    return { ...decision, runId, state: publicAccessState(access, inputs.limit, now.getTime()) };
  });
});

exports.completeRun = onCall({ region: functionRegion }, async (request) => {
  const uid = requireUid(request);
  const runId = validateId(request.data && request.data.runId, "runId");
  const workoutId = validateId(request.data && request.data.workoutId, "workoutId");
  return db.runTransaction(async (transaction) => {
    const now = new Date();
    const inputs = await accessInputs(transaction, uid);
    const completedRef = inputs.accessRef.collection("completedRuns").doc(workoutId);
    const completedSnap = await transaction.get(completedRef);
    const access = normalizeAccess(inputs.accessSnap, inputs.profileSnap, false, now);

    if (completedSnap.exists) {
      return { duplicate: true, state: publicAccessState(access, inputs.limit, now.getTime()) };
    }

    const subscribed = publicAccessState(access, inputs.limit, now.getTime()).subscriptionActive;
    if (!subscribed && (!access.activeReservation || access.activeReservation.runId !== runId)) {
      throw new HttpsError("failed-precondition", "The run reservation is missing or does not match.");
    }

    const accessKind = subscribed ? "evolve" : "free";
    if (!subscribed) access.freeRunsCompleted = Math.max(0, Number(access.freeRunsCompleted) || 0) + 1;
    access.activeReservation = FieldValue.delete();
    access.updatedAt = now;
    transaction.set(inputs.accessRef, access, { merge: true });
    transaction.create(completedRef, {
      runId,
      workoutId,
      accessKind,
      completedAt: Timestamp.fromDate(now),
      grantVersion: CURRENT_GRANT_VERSION,
    });
    return { duplicate: false, accessKind, state: publicAccessState(access, inputs.limit, now.getTime()) };
  });
});

exports.releaseRunReservation = onCall({ region: functionRegion }, async (request) => {
  const uid = requireUid(request);
  const runId = validateId(request.data && request.data.runId, "runId");
  const ref = db.collection("access").doc(uid);
  await db.runTransaction(async (transaction) => {
    const snap = await transaction.get(ref);
    if (snap.exists && snap.data().activeReservation && snap.data().activeReservation.runId === runId) {
      transaction.update(ref, { activeReservation: FieldValue.delete(), updatedAt: new Date() });
    }
  });
  return { released: true };
});

exports.cleanupExpiredRunReservations = onSchedule(
  { region: functionRegion, schedule: "every 6 hours", timeZone: "Asia/Kolkata" },
  async () => {
    const now = Timestamp.now();
    const snapshot = await db.collection("access")
      .where("activeReservation.expiresAt", "<=", now)
      .limit(500)
      .get();
    if (snapshot.empty) return;
    const batch = db.batch();
    snapshot.docs.forEach((doc) => batch.update(doc.ref, {
      activeReservation: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    }));
    await batch.commit();
  }
);

exports.deleteAccessState = onCall({ region: functionRegion }, async (request) => {
  const uid = requireUid(request);
  await db.recursiveDelete(db.collection("access").doc(uid));
  return { deleted: true };
});

async function fetchRevenueCatEntitlement(uid) {
  const response = await fetch(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(uid)}`, {
    headers: {
      Authorization: `Bearer ${revenueCatSecretApiKey.value()}`,
      Accept: "application/json",
    },
  });
  if (!response.ok) throw new Error(`RevenueCat subscriber lookup failed (${response.status})`);
  const payload = await response.json();
  return revenueCatEntitlement(payload.subscriber, evolveEntitlementId);
}

async function syncRevenueCatSubscriber(uid, environment) {
  const entitlement = await fetchRevenueCatEntitlement(uid);
  await db.collection("access").doc(uid).set({
    schemaVersion: 1,
    grantVersion: CURRENT_GRANT_VERSION,
    freeRunsCompleted: FieldValue.increment(0),
    subscription: {
      active: entitlement.active,
      productId: entitlement.productId,
      expiresAt: entitlement.expiresAt ? Timestamp.fromDate(entitlement.expiresAt) : null,
      environment: environment || null,
      updatedAt: FieldValue.serverTimestamp(),
    },
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

exports.refreshSubscription = onCall(
  { region: functionRegion, secrets: [revenueCatSecretApiKey] },
  async (request) => {
    const uid = requireUid(request);
    await syncRevenueCatSubscriber(uid, "APP_REFRESH");
    return initializeAccessForRequest(request);
  }
);

exports.revenueCatWebhook = onRequest(
  {
    region: functionRegion,
    secrets: [revenueCatWebhookAuth, revenueCatSecretApiKey],
  },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "method_not_allowed" });
      return;
    }
    if (req.get("Authorization") !== revenueCatWebhookAuth.value()) {
      res.status(401).json({ error: "unauthorized" });
      return;
    }
    const event = req.body && req.body.event;
    const ids = Array.from(new Set([
      event && event.app_user_id,
      ...((event && Array.isArray(event.aliases)) ? event.aliases : []),
    ].filter((value) => typeof value === "string" && !value.startsWith("$RCAnonymousID:"))));
    if (ids.length === 0) {
      res.status(400).json({ error: "missing_app_user_id" });
      return;
    }
    try {
      await Promise.all(ids.map((uid) => syncRevenueCatSubscriber(uid, event.environment)));
      res.status(200).json({ ok: true });
    } catch (error) {
      console.error("RevenueCat webhook sync failed", error);
      res.status(502).json({ error: "subscriber_sync_failed" });
    }
  }
);

exports.stravaOAuth = onRequest(
  {
    region: "asia-south1",
    cors: true,
    secrets: [stravaClientSecret],
  },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "method_not_allowed" });
      return;
    }

    const clientId = stravaClientId.value() || process.env.STRAVA_CLIENT_ID || "";
    const clientSecret = stravaClientSecret.value();
    if (!clientId || !clientSecret) {
      res.status(500).json({ error: "strava_not_configured" });
      return;
    }

    const body = typeof req.body === "string" ? JSON.parse(req.body || "{}") : req.body || {};
    const grantType = body.grant_type;
    const payload = {
      client_id: clientId,
      client_secret: clientSecret,
      grant_type: grantType,
    };

    if (grantType === "authorization_code") {
      if (!body.code) {
        res.status(400).json({ error: "missing_code" });
        return;
      }
      payload.code = body.code;
    } else if (grantType === "refresh_token") {
      if (!body.refresh_token) {
        res.status(400).json({ error: "missing_refresh_token" });
        return;
      }
      payload.refresh_token = body.refresh_token;
    } else {
      res.status(400).json({ error: "unsupported_grant_type" });
      return;
    }

    try {
      const upstream = await fetch("https://www.strava.com/oauth/token", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      const text = await upstream.text();
      res.status(upstream.status).type("application/json").send(text);
    } catch (err) {
      res.status(502).json({ error: "upstream_failed", detail: String(err && err.message ? err.message : err) });
    }
  }
);
