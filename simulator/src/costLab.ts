import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import type { CostLabConfig, CostSummaryWire, TriggerMsg } from "./protocol.js";

export interface CostLabRun {
  id: string;
  createdAt: string;
  scenarioId: string;
  config: CostLabConfig;
  summary: CostSummaryWire;
  rallies: Pick<TriggerMsg, "t" | "kind" | "persona" | "text" | "sourceLLM">[];
}

export class CostLabStore {
  constructor(private readonly path: string) {}

  list(): CostLabRun[] {
    if (!existsSync(this.path)) return [];
    try {
      const value = JSON.parse(readFileSync(this.path, "utf8"));
      return Array.isArray(value) ? value : [];
    } catch {
      return [];
    }
  }

  save(run: CostLabRun): CostLabRun[] {
    const runs = this.list();
    const withoutDuplicate = runs.filter((item) => item.id !== run.id);
    const next = [run, ...withoutDuplicate].slice(0, 250);
    mkdirSync(dirname(this.path), { recursive: true });
    writeFileSync(this.path, `${JSON.stringify(next, null, 2)}\n`, "utf8");
    return next;
  }
}
