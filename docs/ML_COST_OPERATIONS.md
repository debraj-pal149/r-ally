# ML cost operations

`run_cost_summary` is the sole completed-run cost event. It is sent after the
post-run report and uses `run_cost_<run_id>` as Mixpanel `$insert_id`.

Recommended Mixpanel board cards:

- Total cost: sum `cost_total_usd`, grouped by day/week/month.
- Provider: sums of `anthropic_live_cost_usd`, `anthropic_report_cost_usd`,
  `fish_tts_cost_usd`, and `elevenlabs_tts_cost_usd`.
- Function: live coach LLM, live coach TTS, post-run report LLM.
- Unit economics: average `cost_per_km_usd`, segmented by environment.
- Reliability: sums of `tts_fallback_count`, `tts_dedup_joins`, cache hits, and Claude failure counts (`anthropic_live_timeout_count`, `anthropic_live_http_error_count`, `anthropic_live_max_tokens_count`, `anthropic_live_parse_failure_count`, and the matching report fields).

Exclude events with `diagnostic_event=true` from product reporting.

GitHub Actions runs `.github/workflows/ml-pricing-monitor.yml` every Monday at
09:00 Asia/Kolkata. Each provider-specific parser extracts the currently
published numeric rate from its official page, then compares that observed value
with the approved catalogue. The job records the final URL, response metadata,
and a SHA-256 digest of the fetched body. It never edits the catalogue. A change,
parse failure, unexpected redirect, or network error fails the job and opens or
updates the `ML pricing review required` issue.

The extractor tests deliberately use prices that differ from the approved
catalogue and include unrelated decoy prices. This guards against a monitor that
only searches for today's expected values. Run the same production path locally:

```sh
node scripts/test-pricing-monitor.mjs
node scripts/check-pricing-monitor.mjs --output /tmp/rally-pricing.json --summary /tmp/rally-pricing.md
```

On the second day of each month,
`.github/workflows/monthly-ml-cost-reconciliation.yml` generates a JSON ledger
and Markdown review sheet for the prior month, retains them as a one-year Actions
artifact, and opens an invoice-review issue. Enter provider invoice totals and
the equivalent Mixpanel sums, review variances, then record approval. Raw
token/byte/character usage remains in Mixpanel, so historical spend can be
recalculated safely.

These workflows require no provider or Mixpanel secrets. They use only public
official pricing pages and GitHub's short-lived repository token for artifacts
and issues. Invoice values are entered during human reconciliation; provider
invoices remain the financial source of truth.
