"use strict";

const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc } = require("firebase/firestore");

let environment;

test.before(async () => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST, "Run this test through npm run test:emulator");
  environment = await initializeTestEnvironment({
    projectId: "demo-rally",
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, "../../firestore.rules"), "utf8"),
    },
  });
});

test.after(async () => {
  if (environment) await environment.cleanup();
});

test("a user can read but cannot modify their access state", async () => {
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "access/user-a"), {
      freeRunsCompleted: 3,
      setupCompleted: true,
    });
  });
  const user = environment.authenticatedContext("user-a").firestore();
  await assertSucceeds(getDoc(doc(user, "access/user-a")));
  await assertFails(setDoc(doc(user, "access/user-a"), { freeRunsCompleted: 0 }, { merge: true }));
});

test("one user cannot read another user's access state", async () => {
  const user = environment.authenticatedContext("user-b").firestore();
  await assertFails(getDoc(doc(user, "access/user-a")));
});

test("clients cannot read or write completed-run idempotency records", async () => {
  const user = environment.authenticatedContext("user-a").firestore();
  await assertFails(getDoc(doc(user, "access/user-a/completedRuns/run-1")));
  await assertFails(setDoc(doc(user, "access/user-a/completedRuns/run-1"), { accessKind: "free" }));
});

test("signed-in users can read but cannot change freemium configuration", async () => {
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "appConfig/freemium"), { freeRunLimit: 10 });
  });
  const user = environment.authenticatedContext("user-a").firestore();
  await assertSucceeds(getDoc(doc(user, "appConfig/freemium")));
  await assertFails(setDoc(doc(user, "appConfig/freemium"), { freeRunLimit: 999 }));
});
