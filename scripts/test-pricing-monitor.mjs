import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { OFFICIAL_PRICING, extractAnthropic, extractFish, extractElevenLabs, inspectOfficialPricing } = require("../functions/pricing-monitor.js");

assert.deepEqual(extractAnthropic("Price per 1 million tokens Haiku 5.5 Input tokens $1.23 / $2.34 Haiku 4.5 $9.99 Output tokens $4.56 / $7.89"), {
  inputPerMillionTokens: 1.23,
  outputPerMillionTokens: 4.56,
  over100KInputPerMillionTokens: 2.34,
  over100KOutputPerMillionTokens: 7.89,
});
assert.deepEqual(extractFish("drama-3 $99 / M UTF-8 bytes `s2-pro` | $17.25 / M UTF-8 bytes"), { perMillionUTF8Bytes: 17.25 });
assert.deepEqual(extractElevenLabs("v4 $0.99 Price per 1K characters Flash / Turbo Text to Speech $0.07 Price per 1K characters"), { perThousandCharacters: 0.07 });

const pages = {
  anthropic: "Price per 1 million tokens Haiku 5.5 Input tokens $0.10 / $0.50 Output tokens $0.50 / $2.50",
  fish: "Text-to-Speech Models `s2-pro` | $15.00 / M UTF-8 bytes",
  elevenlabs: "Flash / Turbo Text to Speech $0.04 Price per 1K characters",
};
const fakeFetch = async (url) => {
  const provider = url.includes("anthropic") ? "anthropic" : url.includes("fish") ? "fish" : "elevenlabs";
  return { ok: true, status: 200, url, headers: { get: () => null }, text: async () => pages[provider] };
};
const verified = await inspectOfficialPricing(fakeFetch, () => new Date("2026-01-02T03:04:05Z"));
assert.equal(verified.requiresApproval, false);
assert.equal(verified.providers.anthropic.status, "verified");

pages.fish = "Text-to-Speech Models `s2-pro` | $16.00 / M UTF-8 bytes";
const changed = await inspectOfficialPricing(fakeFetch, () => new Date("2026-01-02T03:04:05Z"));
assert.equal(changed.requiresApproval, true);
assert.deepEqual(changed.providers.fish.differences, [
  { field: "perMillionUTF8Bytes", approved: OFFICIAL_PRICING.fish.perMillionUTF8Bytes, observed: 16 },
]);

console.log("Pricing monitor extraction and change-detection tests passed.");
