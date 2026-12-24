import type { CostSummaryWire } from "./protocol.js";

function anthropicCost(
  totalInput: number,
  cacheWrite: number,
  cacheRead: number,
  output: number,
  inputPrice: number,
  outputPrice: number,
) {
  const uncached = Math.max(0, totalInput - cacheWrite - cacheRead);
  const billedInput = uncached + cacheWrite * 1.25 + cacheRead * 0.1;
  return billedInput / 1_000_000 * inputPrice + output / 1_000_000 * outputPrice;
}

export function calculateCosts(summary: CostSummaryWire) {
  const live = anthropicCost(
    summary.liveInput,
    summary.liveCacheWrite ?? 0,
    summary.liveCacheRead ?? 0,
    summary.liveOutput,
    summary.pricing.anthropicInputPerMillion,
    summary.pricing.anthropicOutputPerMillion,
  );
  const report = anthropicCost(
    summary.reportInput,
    summary.reportCacheWrite ?? 0,
    summary.reportCacheRead ?? 0,
    summary.reportOutput,
    summary.pricing.anthropicInputPerMillion,
    summary.pricing.anthropicOutputPerMillion,
  );
  const fish = summary.fishBytes / 1_000_000 * summary.pricing.fishPerMillionUTF8Bytes;
  const eleven = summary.elevenCharacters / 1_000 * summary.pricing.elevenLabsPerThousandCharacters;
  return { live, report, fish, eleven, total: live + report + fish + eleven };
}
