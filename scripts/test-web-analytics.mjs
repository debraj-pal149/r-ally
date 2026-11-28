import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../website/analytics.js", import.meta.url), "utf8");

class FakeElement {
  constructor(dataset = {}, textContent = "") {
    this.dataset = dataset;
    this.textContent = textContent;
    this.listeners = new Map();
  }
  addEventListener(name, handler) {
    const handlers = this.listeners.get(name) ?? [];
    handlers.push(handler);
    this.listeners.set(name, handlers);
  }
  dispatch(name) {
    for (const handler of this.listeners.get(name) ?? []) handler({ preventDefault() {} });
  }
}

function run({ hostname, environment }) {
  const coach = new FakeElement({ coach: "whip" });
  const player = new FakeElement({ audio: "whip" });
  const state = new FakeElement({ state: "fading" });
  const cta = new FakeElement({}, "Get the app");
  const documentListeners = new Map();
  const calls = { init: [], register: [], track: [] };

  const document = {
    title: "R·ALLY test",
    visibilityState: "visible",
    querySelector(selector) {
      if (selector === ".coach-play") return player;
      return null;
    },
    querySelectorAll(selector) {
      if (selector === "[data-coach]") return [coach];
      if (selector === "[data-state]") return [state];
      if (selector.includes("#download")) return [cta];
      return [];
    },
    addEventListener(name, handler) {
      documentListeners.set(name, handler);
    }
  };
  const mixpanel = {
    init(...args) { calls.init.push(args); },
    register(properties) { calls.register.push(properties); },
    track(event, properties) { calls.track.push({ event, properties }); }
  };
  const context = {
    window: null,
    document,
    location: { hostname, pathname: "/index.html" },
    mixpanel,
    RALLY_ANALYTICS_CONFIG: {
      token: "test-token-not-a-real-project-token",
      apiHost: "https://api-eu.mixpanel.com",
      environment
    },
    Date,
    Object,
    Set
  };
  context.window = context;
  vm.runInNewContext(source, context);
  return { calls, coach, player, state, cta };
}

const development = run({ hostname: "localhost", environment: "development" });
assert.equal(development.calls.init.length, 1);
assert.equal(development.calls.init[0][1].api_host, "https://api-eu.mixpanel.com");
assert.deepEqual(
  JSON.parse(JSON.stringify(development.calls.register[0])),
  { event_source: "website", environment: "development" }
);
assert.equal(development.calls.track[0].event, "website_page_view");
development.coach.dispatch("click");
development.player.dispatch("click");
development.state.dispatch("click");
development.cta.dispatch("click");
assert.deepEqual(
  development.calls.track.slice(1).map(({ event }) => event),
  [
    "website_coach_selected",
    "website_coach_sample_played",
    "website_run_state_selected",
    "website_app_store_cta_clicked"
  ]
);

const production = run({ hostname: "runwithrally.app", environment: "production" });
assert.equal(production.calls.init.length, 1);
assert.equal(production.calls.register[0].environment, "production");

const blockedMismatch = run({ hostname: "localhost", environment: "production" });
assert.equal(blockedMismatch.calls.init.length, 0);
assert.equal(blockedMismatch.calls.track.length, 0);

console.log("Website analytics environment and interaction tests passed.");
