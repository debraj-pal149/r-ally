import React from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import CostLabApp from "./CostLabApp";
import "./theme.css";
import "./cost-lab.css";
import { applyDashboardTheme, initialDashboardTheme } from "./theme";

applyDashboardTheme(initialDashboardTheme());

const Root = window.location.pathname.startsWith("/cost-lab") ? CostLabApp : App;

createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <Root />
  </React.StrictMode>,
);
