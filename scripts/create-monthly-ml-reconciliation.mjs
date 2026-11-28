import { createRequire } from "node:module";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";

const require = createRequire(import.meta.url);
const { OFFICIAL_PRICING } = require("../functions/pricing-monitor.js");
const monthArg = process.argv.indexOf("--month");
const outputArg = process.argv.indexOf("--output-dir");
const now = new Date();
const priorMonth = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1));
const month = monthArg >= 0 ? process.argv[monthArg + 1] : priorMonth.toISOString().slice(0, 7);
if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month)) throw new Error(`Invalid reconciliation month: ${month}`);
const outputDir = outputArg >= 0 ? process.argv[outputArg + 1] : "ml-cost-reconciliation";
await mkdir(outputDir, { recursive: true });

const record = {
  month,
  createdAt: now.toISOString(),
  status: "pending_invoice_review",
  pricingVersion: OFFICIAL_PRICING.version,
  mixpanel: {
    event: "run_cost_summary",
    exclude: { diagnostic_event: true },
    totalsUSD: { anthropicLive: null, anthropicReport: null, fishTTS: null, elevenLabsTTS: null, total: null },
  },
  invoiceTotalsUSD: { anthropic: null, fish: null, elevenlabs: null },
  variancesUSD: { anthropic: null, fish: null, elevenlabs: null, total: null },
  approval: { approvedAt: null, approvedBy: null, notes: null },
};
const markdown = `# R·ALLY ML cost reconciliation — ${month}

Status: **pending invoice review**  
Pricing catalogue: \`${OFFICIAL_PRICING.version}\`

## Required checks

- Export Mixpanel \`run_cost_summary\` totals for ${month}, excluding \`diagnostic_event=true\`.
- Record Anthropic, Fish Audio, and ElevenLabs invoice totals.
- Compare provider totals with Mixpanel's raw usage estimates.
- Explain material variance before approval.
- Enter the reviewer and approval date; do not treat this generated record as approval.

| Provider/function | Mixpanel estimate | Invoice total | Variance |
| --- | ---: | ---: | ---: |
| Anthropic — live coach | Pending | — | — |
| Anthropic — post-run report | Pending | Pending | Pending |
| Fish Audio — TTS | Pending | Pending | Pending |
| ElevenLabs — fallback TTS | Pending | Pending | Pending |
| **Total** | **Pending** | **Pending** | **Pending** |

The provider invoices are the financial source of truth. This workflow intentionally does not approve or alter pricing automatically.
`;
await writeFile(path.join(outputDir, `${month}.json`), `${JSON.stringify(record, null, 2)}\n`, { mode: 0o600 });
await writeFile(path.join(outputDir, `${month}.md`), markdown, { mode: 0o600 });
if (process.env.GITHUB_STEP_SUMMARY) await writeFile(process.env.GITHUB_STEP_SUMMARY, markdown, { flag: "a" });
console.log(`Created monthly reconciliation package for ${month}`);
