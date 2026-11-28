const crypto = require("node:crypto");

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

const PARSER_VERSION = "2";
const ALLOWED_SOURCE_HOSTS = Object.freeze({
  anthropic: new Set(["anthropic.com", "www.anthropic.com"]),
  fish: new Set(["docs.fish.audio"]),
  elevenlabs: new Set(["elevenlabs.io", "www.elevenlabs.io"]),
});

function pageText(html) {
  return html
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, " ")
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;|&#160;|&#xa0;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&quot;|&#34;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function number(value) {
  const parsed = Number.parseFloat(value);
  if (!Number.isFinite(parsed) || parsed < 0) throw new Error(`Invalid extracted price: ${value}`);
  return parsed;
}

function extractAnthropic(text) {
  const pricing = text.match(/Price per 1\s*million tokens([\s\S]{0,2500})/i)?.[1] ?? text;
  const input = pricing.match(/Input tokens\s+\$([0-9]+(?:\.[0-9]+)?)\s*\/\s*\$([0-9]+(?:\.[0-9]+)?)/i);
  const output = pricing.match(/Output tokens\s+\$([0-9]+(?:\.[0-9]+)?)\s*\/\s*\$([0-9]+(?:\.[0-9]+)?)/i);
  if (!input || !output) throw new Error("Could not extract Haiku 5.5 input/output rows");
  return {
    inputPerMillionTokens: number(input[1]),
    outputPerMillionTokens: number(output[1]),
    over100KInputPerMillionTokens: number(input[2]),
    over100KOutputPerMillionTokens: number(output[2]),
  };
}

function extractFish(text) {
  const match = text.match(/(?:`)?s2-pro(?:`)?\s*(?:\||-|:)?\s*\$([0-9]+(?:\.[0-9]+)?)\s*\/\s*M(?:illion)?\s*UTF-8 bytes/i);
  if (!match) throw new Error("Could not extract the s2-pro TTS row");
  return { perMillionUTF8Bytes: number(match[1]) };
}

function extractElevenLabs(text) {
  const match = text.match(/(?:Flash\s*\/\s*Turbo|Flash and Turbo)([\s\S]{0,180}?)\$([0-9]+(?:\.[0-9]+)?)\s*(?:Price per 1K characters|per 1,000 characters)/i);
  if (!match) throw new Error("Could not extract the Flash/Turbo TTS price");
  return { perThousandCharacters: number(match[2]) };
}

const EXTRACTORS = Object.freeze({ anthropic: extractAnthropic, fish: extractFish, elevenlabs: extractElevenLabs });
const COMPARED_FIELDS = Object.freeze({
  anthropic: ["inputPerMillionTokens", "outputPerMillionTokens"],
  fish: ["perMillionUTF8Bytes"],
  elevenlabs: ["perThousandCharacters"],
});

function compareObserved(provider, approved, observed) {
  return COMPARED_FIELDS[provider]
    .filter((field) => observed[field] !== approved[field])
    .map((field) => ({ field, approved: approved[field], observed: observed[field] }));
}

async function inspectOfficialPricing(fetchImpl = fetch, now = () => new Date()) {
  const results = {};
  for (const provider of ["anthropic", "fish", "elevenlabs"]) {
    const definition = OFFICIAL_PRICING[provider];
    try {
      const response = await fetchImpl(definition.source, {
        redirect: "follow",
        signal: AbortSignal.timeout(20_000),
        headers: {
          Accept: "text/html,application/xhtml+xml,text/plain;q=0.9",
          "Cache-Control": "no-cache",
          "User-Agent": "R-ALLY-pricing-monitor/2.0 (+https://github.com/debraj-pal149/r-ally)",
        },
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const finalURL = new URL(response.url || definition.source);
      if (!ALLOWED_SOURCE_HOSTS[provider].has(finalURL.hostname)) throw new Error(`Unexpected redirect host: ${finalURL.hostname}`);
      const html = await response.text();
      const observed = EXTRACTORS[provider](pageText(html));
      const differences = compareObserved(provider, definition, observed);
      results[provider] = {
        status: differences.length ? "change_detected" : "verified",
        model: definition.model,
        approved: Object.fromEntries(COMPARED_FIELDS[provider].map((field) => [field, definition[field]])),
        observed,
        differences,
        source: definition.source,
        finalURL: finalURL.toString(),
        fetchedContentSHA256: crypto.createHash("sha256").update(html).digest("hex"),
        etag: response.headers?.get?.("etag") || null,
        lastModified: response.headers?.get?.("last-modified") || null,
      };
    } catch (error) {
      results[provider] = { status: "monitor_error", error: String(error?.message || error), source: definition.source };
    }
  }
  return {
    checkedAt: now().toISOString(),
    parserVersion: PARSER_VERSION,
    approvedVersion: OFFICIAL_PRICING.version,
    requiresApproval: Object.values(results).some((result) => result.status !== "verified"),
    providers: results,
  };
}

module.exports = {
  OFFICIAL_PRICING,
  PARSER_VERSION,
  pageText,
  extractAnthropic,
  extractFish,
  extractElevenLabs,
  compareObserved,
  inspectOfficialPricing,
};
