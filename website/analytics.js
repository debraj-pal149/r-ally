(function () {
  "use strict";

  const config = window.RALLY_ANALYTICS_CONFIG;
  const localHostnames = new Set(["localhost", "127.0.0.1", "::1"]);
  const isLocal = localHostnames.has(location.hostname);
  const expectedEnvironment = isLocal ? "development" : "production";
  const allowedHosts = new Set(["https://api.mixpanel.com", "https://api-eu.mixpanel.com"]);

  if (!config || !config.token || config.environment !== expectedEnvironment || !allowedHosts.has(config.apiHost)) {
    return;
  }
  if (!window.mixpanel || typeof window.mixpanel.init !== "function") return;

  window.mixpanel.init(config.token, {
    api_host: config.apiHost,
    track_pageview: false,
    persistence: "localStorage",
    ignore_dnt: false
  });
  window.mixpanel.register({
    event_source: "website",
    environment: config.environment
  });

  const track = (event, properties = {}) => window.mixpanel.track(event, properties);
  window.rallyAnalytics = Object.freeze({ track });

  track("website_page_view", {
    page_path: location.pathname,
    page_title: document.title
  });

  document.querySelectorAll("[data-coach]").forEach((button) => {
    button.addEventListener("click", () => track("website_coach_selected", {
      coach: button.dataset.coach || "unknown"
    }));
  });
  document.querySelector(".coach-play")?.addEventListener("click", () => track("website_coach_sample_played", {
    coach: document.querySelector(".coach-play")?.dataset.audio || "unknown"
  }));
  document.querySelectorAll("[data-state]").forEach((button) => {
    button.addEventListener("click", () => track("website_run_state_selected", {
      run_state: button.dataset.state || "unknown"
    }));
  });
  document.querySelectorAll('a[href="#download"], .app-store').forEach((link) => {
    link.addEventListener("click", () => track("website_app_store_cta_clicked", {
      cta_label: link.textContent.trim().replace(/\s+/g, " ")
    }));
  });

  let hiddenAt = null;
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") {
      hiddenAt = Date.now();
      return;
    }
    if (hiddenAt && Date.now() - hiddenAt >= 5000) {
      track("website_foreground_return", { hidden_ms: Date.now() - hiddenAt });
    }
    hiddenAt = null;
  });
})();
