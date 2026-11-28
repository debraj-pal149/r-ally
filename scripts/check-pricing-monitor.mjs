import { createRequire } from "node:module";
import { writeFile } from "node:fs/promises";

const require = createRequire(import.meta.url);
const { OFFICIAL_PRICING, inspectOfficialPricing } = require("../functions/pricing-monitor.js");
const outputArg = process.argv.indexOf("--output");
const summaryArg = process.argv.indexOf("--summary");
const outputPath = outputArg >= 0 ? process.argv[outputArg + 1] : null;
const summaryPath = summaryArg >= 0 ? process.argv[summaryArg + 1] : null;
const result = await inspectOfficialPricing();
const report = { approvedCatalog: OFFICIAL_PRICING, monitorResult: result };
const rows = Object.entries(result.providers).map(([provider, check]) => {
  const observed = check.observed ? JSON.stringify(check.observed) : check.error;
  return `| ${provider} | ${check.status} | \`${observed}\` | [official page](${check.source}) |`;
});
const summary = [
  "# R·ALLY ML pricing monitor",
  "",
  `Checked: ${result.checkedAt}`,
  `Approved catalogue: \`${result.approvedVersion}\``,
  `Manual approval required: **${result.requiresApproval ? "yes" : "no"}**`,
  "",
  "| Provider | Result | Independently extracted values | Source |",
  "| --- | --- | --- | --- |",
  ...rows,
  "",
  "The monitor never changes the approved catalogue. Any difference or parser failure requires human review.",
].join("\n");

if (outputPath) await writeFile(outputPath, `${JSON.stringify(report, null, 2)}\n`, { mode: 0o600 });
if (summaryPath) await writeFile(summaryPath, `${summary}\n`, { mode: 0o600 });
if (process.env.GITHUB_STEP_SUMMARY) await writeFile(process.env.GITHUB_STEP_SUMMARY, `${summary}\n`, { flag: "a" });
console.log(JSON.stringify(report, null, 2));
if (result.requiresApproval) process.exitCode = 2;
