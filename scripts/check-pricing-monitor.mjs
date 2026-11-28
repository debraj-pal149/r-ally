import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { OFFICIAL_PRICING, inspectOfficialPricing } = require("../functions/pricing-monitor.js");
const result = await inspectOfficialPricing();
console.log(JSON.stringify({ approvedCatalog: OFFICIAL_PRICING, monitorResult: result }, null, 2));
if (result.requiresApproval) process.exitCode = 2;
