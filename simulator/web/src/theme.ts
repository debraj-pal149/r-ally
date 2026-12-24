export type DashboardTheme = "dark" | "light";

const themes: Record<DashboardTheme, Record<string, string>> = {
  dark: {
    bg: "#07080a",
    surface: "#12151a",
    "surface-raised": "#1a1f26",
    "surface-hover": "#232a33",
    hairline: "rgba(255, 255, 255, 0.09)",
    ember: "#ff5a1f",
    "ember-soft": "#ff8a50",
    "ember-deep": "#c43a12",
    pulse: "#3ee08a",
    warn: "#f5b942",
    danger: "#ff4d4d",
    text: "#f4f1ec",
    "text-secondary": "#9aa39d",
    "on-accent": "#ffffff",
    "dot-off": "#3a414a",
    "chart-grid": "#1f252c",
    "warn-fill": "rgba(245, 185, 66, 0.18)",
    "ember-shadow": "rgba(255, 90, 31, 0.28)",
    "glow-primary": "rgba(255, 90, 31, 0.18)",
    "glow-secondary": "rgba(28, 20, 12, 0.9)",
    "surface-glass": "rgba(18, 21, 26, 0.82)",
    "header-glass": "rgba(12, 14, 18, 0.78)",
  },
  light: {
    bg: "#f5f2ed",
    surface: "#ffffff",
    "surface-raised": "#ebe7e1",
    "surface-hover": "#ddd7cf",
    hairline: "rgba(31, 27, 23, 0.13)",
    ember: "#d94410",
    "ember-soft": "#f0642f",
    "ember-deep": "#a8300d",
    pulse: "#147a4b",
    warn: "#9a6500",
    danger: "#c92f2f",
    text: "#1f1b17",
    "text-secondary": "#6f6a63",
    "on-accent": "#ffffff",
    "dot-off": "#aaa39a",
    "chart-grid": "#ded8d0",
    "warn-fill": "rgba(154, 101, 0, 0.12)",
    "ember-shadow": "rgba(217, 68, 16, 0.18)",
    "glow-primary": "rgba(217, 68, 16, 0.10)",
    "glow-secondary": "rgba(226, 213, 197, 0.75)",
    "surface-glass": "rgba(255, 255, 255, 0.88)",
    "header-glass": "rgba(245, 242, 237, 0.88)",
  },
};

export function applyDashboardTheme(theme: DashboardTheme) {
  const root = document.documentElement;
  for (const [name, value] of Object.entries(themes[theme])) {
    root.style.setProperty(`--${name}`, value);
  }
  root.dataset.theme = theme;
  localStorage.setItem("rally-dashboard-theme", theme);
}

export function initialDashboardTheme(): DashboardTheme {
  const saved = localStorage.getItem("rally-dashboard-theme");
  if (saved === "dark" || saved === "light") return saved;
  return window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
}

export function themeColor(name: string): string {
  return getComputedStyle(document.documentElement).getPropertyValue(`--${name}`).trim();
}
