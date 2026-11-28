# ML cost operations

`run_cost_summary` is the sole completed-run cost event. It is sent after the
post-run report and uses `run_cost_<run_id>` as Mixpanel `$insert_id`.

Recommended Mixpanel board cards:

- Total cost: sum `cost_total_usd`, grouped by day/week/month.
- Provider: sums of `anthropic_live_cost_usd`, `anthropic_report_cost_usd`,
  `fish_tts_cost_usd`, and `elevenlabs_tts_cost_usd`.
- Function: live coach LLM, live coach TTS, post-run report LLM.
- Unit economics: average `cost_per_km_usd`, segmented by environment.
- Reliability: sums of `tts_fallback_count`, `tts_dedup_joins`, and cache hits.

Exclude events with `diagnostic_event=true` from product reporting.

The weekly Firebase scheduler checks all three official pricing pages. It writes
an alert with `pending_review` and never edits the approved catalogue. Approve a
new version only after manually confirming the provider page and updating both
the app catalogue and `functions/pricing-monitor.js`.

On the second day of each month, Firebase creates a reconciliation record for
the prior month. Enter provider invoice totals and the equivalent Mixpanel sums,
review variances, then set the record to approved. Raw token/byte/character usage
is retained in Mixpanel, so historical spend can be recalculated safely.
