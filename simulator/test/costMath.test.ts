import { describe, expect, it } from "vitest";
import { calculateCosts } from "../src/costMath";
import type { CostSummaryWire } from "../src/protocol";

describe("cost calculation", () => {
  it("combines live LLM, report LLM and both TTS providers", () => {
    const summary: CostSummaryWire = {
      runID: "run", distanceM: 1000, durationSeconds: 360,
      pricing: { version: "test", effectiveAt: "2026-01-01", anthropicInputPerMillion: 1, anthropicOutputPerMillion: 5, fishPerMillionUTF8Bytes: 10, elevenLabsPerThousandCharacters: 0.04 },
      liveInput: 1_000_000, liveOutput: 100_000, liveRequests: 1,
      reportInput: 500_000, reportOutput: 20_000, reportRequests: 1,
      fishBytes: 100_000, fishRequests: 1, elevenCharacters: 1_000, elevenRequests: 1,
      memoryHits: 0, diskHits: 0, dedupJoins: 0, fallbacks: 0,
    };
    const costs = calculateCosts(summary);
    expect(costs.live).toBe(1.5);
    expect(costs.report).toBe(0.6);
    expect(costs.fish).toBe(1);
    expect(costs.eleven).toBe(0.04);
    expect(costs.total).toBeCloseTo(3.14);
  });
});
