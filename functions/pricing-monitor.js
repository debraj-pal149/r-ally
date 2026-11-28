const OFFICIAL_PRICING = Object.freeze({
  version: "2026-11-27-v1",
  effectiveAt: "2026-11-27T00:00:00Z",
  currency: "USD",
  anthropic: {
    model: "claude-haiku-5-5",
    inputPerMillionTokens: 0.10,
    outputPerMillionTokens: 0.50,
    source: "https://www.anthropic.com/claude-haiku-5-5",
  },
  fish: {
    model: "s2-pro",
    perMillionUTF8Bytes: 15,
    source: "https://docs.fish.audio/developer-guide/models-pricing/pricing-and-rate-limits",
  },
  elevenlabs: {
    model: "eleven_turbo_v2_5",
    perThousandCharacters: 0.04,
    source: "https://elevenlabs.io/pricing/api",
  },
});

const PROVIDER_MARKERS = {
  anthropic: [/Haiku 5\.5/i, /\$0\.10/, /\$0\.50/],
  fish: [/s2-pro/i, /\$15(?:\.00)?/],
  elevenlabs: [/Turbo/i, /\$0\.04/],
};

async function inspectOfficialPricing(fetchImpl = fetch) {
  const results = {};
  for (const provider of ["anthropic", "fish", "elevenlabs"]) {
    const definition = OFFICIAL_PRICING[provider];
    try {
      const response = await fetchImpl(definition.source, {
        headers: { "User-Agent": "R-ALLY-pricing-monitor/1.0" },
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const text = await response.text();
      const missingMarkers = PROVIDER_MARKERS[provider]
        .filter((marker) => !marker.test(text))
        .map(String);
      results[provider] = {
        status: missingMarkers.length ? "review_required" : "verified",
        missingMarkers,
        source: definition.source,
      };
    } catch (error) {
      results[provider] = {
        status: "monitor_error",
        error: String(error && error.message ? error.message : error),
        source: definition.source,
      };
    }
  }
  return {
    checkedAt: new Date().toISOString(),
    approvedVersion: OFFICIAL_PRICING.version,
    requiresApproval: Object.values(results).some((result) => result.status !== "verified"),
    providers: results,
  };
}

module.exports = { OFFICIAL_PRICING, inspectOfficialPricing };
