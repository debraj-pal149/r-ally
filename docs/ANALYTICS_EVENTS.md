# R·ALLY analytics event catalog

Every event includes `event_source` (`ios_app` or `website`) and `environment` (`development` or `production`). Mixpanel verifier events also include `diagnostic_event=true`; exclude that property from product dashboards and funnels.

## Lifecycle

| Event | Source | Trigger | Key properties |
|---|---|---|---|
| `app_cold_launch` | iOS | Analytics initializes on a fresh process launch | common properties |
| `app_foreground_return` | iOS | App becomes active after the initial active scene | common properties |
| `app_backgrounded` | iOS | App enters background; queue is flushed immediately | common properties |
| `website_page_view` | Website | Each document load | `page_path`, `page_title` |
| `website_foreground_return` | Website | Tab returns after at least five seconds hidden | `hidden_ms` |

## Acquisition and engagement

| Event | Source | Trigger | Key properties |
|---|---|---|---|
| `website_app_store_cta_clicked` | Website | App Store/download CTA clicked | `cta_label` |
| `website_coach_selected` | Website | Coach tab selected | `coach` |
| `website_coach_sample_played` | Website | Coach sample control clicked | `coach` |
| `website_run_state_selected` | Website | Interactive run state selected | `run_state` |
| `onboarding_completed` | iOS | Athlete completes onboarding | `persona`, `has_name`, `has_weight` |
| `activated` | iOS | Activation requirements become true | `days_since_install` |
| `workout_started` | iOS | Workout starts | `persona`, `goal_m`, `runner_level`, `unit` |
| `workout_finished` | iOS | Workout finishes | duration, distance, pace, calories, rallies, PBs |
| `run_cost_summary` | iOS | Post-run report completes, once per completed run | raw tokens/bytes/characters, provider/function costs, cache/fallback counts, pricing version, `$insert_id` |

## Product actions

The iOS app also emits `workout_pause_changed`, `coach_mute_changed`, `persona_changed`, `share_card_ready`, `coach_report_ready`, `health_saved`, `health_permission_result`, `strava_connect_result`, `strava_disconnected`, and `strava_upload_result`. Their property definitions live beside their call sites in `RallyAnalytics.swift`.

## Diagnostics

Verifier event names begin with `rally_verifier_` and carry `diagnostic_event=true`. The Debug simulator cost verifier uses `run_cost_summary` with `diagnostic_name=ios_simulator_completed_run_cost_v1` and the same diagnostic flag. They prove delivery only and must not be included in product reporting.
