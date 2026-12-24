import { useEffect, useMemo, useRef, useState } from "react";
import type { CostLabConfig, CostSummaryWire } from "../../src/protocol";
import type { CostLabRun } from "../../src/costLab";
import { calculateCosts } from "../../src/costMath";
import { applyDashboardTheme, type DashboardTheme } from "./theme";

const API = "http://localhost:7777";
const WS = "ws://localhost:7777/dashboard";

const coaches = [
  ["sarge", "Sarge"], ["southpaw", "The Southpaw"], ["machine", "The Beast"],
  ["preacher", "The Drill Master"], ["steady", "The Gunny"], ["major", "Major"],
  ["whip", "The Whip"], ["hardline", "Hardline"],
];

const prompts = [
  ["", "Default coaching"],
  ["Don't let me negotiate with myself", "No negotiating"],
  ["Keep me locked on pace", "Hold pace"],
  ["Save the hardest call for the final push", "Final kick"],
];

function money(value: number) {
  return `$${value.toFixed(6)}`;
}

function clock(seconds: number) {
  const whole = Math.max(0, Math.floor(seconds));
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, "0")}`;
}

function emptySummary(): CostSummaryWire {
  return {
    runID: "", distanceM: 0, durationSeconds: 0,
    pricing: { version: "", effectiveAt: "", anthropicInputPerMillion: 0.1, anthropicOutputPerMillion: 0.5, fishPerMillionUTF8Bytes: 15, elevenLabsPerThousandCharacters: 0.04 },
    liveInput: 0, liveOutput: 0, liveRequests: 0, reportInput: 0, reportOutput: 0, reportRequests: 0,
    fishBytes: 0, fishRequests: 0, elevenCharacters: 0, elevenRequests: 0,
    memoryHits: 0, diskHits: 0, dedupJoins: 0, fallbacks: 0,
  };
}

export default function CostLabApp() {
  const [theme, setTheme] = useState<DashboardTheme>(() => document.documentElement.dataset.theme === "light" ? "light" : "dark");
  const [config, setConfig] = useState<CostLabConfig>({ label: "Baseline", persona: "sarge", coachingEnabled: true, prompt: null, goalMeters: 1000 });
  const [connected, setConnected] = useState(false);
  const [running, setRunning] = useState(false);
  const [settling, setSettling] = useState(false);
  const [distance, setDistance] = useState(0);
  const [elapsed, setElapsed] = useState(0);
  const [pace, setPace] = useState(0);
  const [hr, setHr] = useState(0);
  const [rallies, setRallies] = useState<string[]>([]);
  const [summary, setSummary] = useState<CostSummaryWire>(emptySummary);
  const [history, setHistory] = useState<CostLabRun[]>([]);
  const wsRef = useRef<WebSocket | null>(null);

  useEffect(() => {
    fetch(`${API}/api/cost-lab`).then((response) => response.json()).then((data) => {
      if (data.config) setConfig(data.config);
      if (data.latestCost) setSummary(data.latestCost);
      setHistory(data.history ?? []);
    }).catch(() => undefined);
  }, []);

  useEffect(() => {
    let retry: ReturnType<typeof setTimeout>;
    const connect = () => {
      const ws = new WebSocket(WS);
      wsRef.current = ws;
      ws.onmessage = (event) => {
        const message = JSON.parse(event.data);
        if (message.type === "controlState") {
          setConnected(Boolean(message.appConnected));
          setRunning(Boolean(message.running));
          setElapsed(message.t ?? 0);
        } else if (message.type === "metrics") {
          const value = (kind: string) => message.samples.find((sample: { k: string }) => sample.k === kind)?.x ?? 0;
          setElapsed(message.t ?? 0);
          setDistance(value("distanceM"));
          setPace(value("paceSecPerKm"));
          setHr(value("heartRateBpm"));
        } else if (message.type === "trigger") {
          setRallies((items) => [message.text, ...items].slice(0, 3));
        } else if (message.type === "costUpdate") {
          setSummary(message.summary);
        } else if (message.type === "scenarioEnded") {
          setRunning(false);
          setSettling(true);
        } else if (message.type === "costComplete") {
          setSummary(message.run.summary);
          setHistory(message.history ?? []);
          setSettling(false);
        }
      };
      ws.onclose = () => { retry = setTimeout(connect, 1000); };
    };
    connect();
    return () => { clearTimeout(retry); wsRef.current?.close(); };
  }, []);

  const costs = useMemo(() => calculateCosts(summary), [summary]);
  const inputTokens = summary.liveInput + summary.reportInput;
  const outputTokens = summary.liveOutput + summary.reportOutput;
  const progress = Math.min(100, distance / 10);

  async function start() {
    setDistance(0); setElapsed(0); setPace(0); setHr(0); setRallies([]); setSummary(emptySummary()); setSettling(false);
    await fetch(`${API}/api/control`, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ action: "start", scenarioId: "run-1k-cost", seed: 42, timeScale: 1, rescuable: true, costLabConfig: config }),
    });
  }

  return (
    <main className="cost-lab">
      <header className="lab-header">
        <div><p className="eyebrow">Local only · exact 1 km</p><h1>Rally Cost Lab</h1></div>
        <div className="header-actions">
          <span className={`status ${connected ? "ready" : ""}`}>{connected ? "App ready" : "Start Rally Cost Lab on iPhone Simulator"}</span>
          <button aria-label="Toggle color theme" onClick={() => { const next = theme === "dark" ? "light" : "dark"; setTheme(next); applyDashboardTheme(next); }}>{theme === "dark" ? "Light" : "Dark"}</button>
        </div>
      </header>

      <section className="lab-grid">
        <div className="lab-card setup-card">
          <h2>Run setup</h2>
          <label>Version note<input value={config.label} onChange={(event) => setConfig({ ...config, label: event.target.value })} placeholder="e.g. reduced prompt" /></label>
          <div className="two-up">
            <label>Coach<select value={config.persona} onChange={(event) => setConfig({ ...config, persona: event.target.value })}>{coaches.map(([id, name]) => <option value={id} key={id}>{name}</option>)}</select></label>
            <label>Rally calls<select value={config.coachingEnabled ? "on" : "off"} onChange={(event) => setConfig({ ...config, coachingEnabled: event.target.value === "on" })}><option value="on">Standard</option><option value="off">No rally calls</option></select></label>
          </div>
          <label>Call direction<select value={config.prompt ?? ""} disabled={!config.coachingEnabled} onChange={(event) => setConfig({ ...config, prompt: event.target.value || null })}>{prompts.map(([value, name]) => <option value={value} key={value}>{name}</option>)}</select></label>
          <button className="primary start-button" disabled={!connected || running || settling} onClick={start}>{running ? "Running…" : settling ? "Finishing report…" : "Run 1 km test"}</button>
          <p className="helper">Runs at 1× so real LLM and speech timing stays accurate.</p>
        </div>

        <div className="lab-card live-card">
          <div className="card-heading"><h2>Run</h2><span>{running ? "Live" : settling ? "Finalising" : distance >= 1000 ? "Complete" : "Waiting"}</span></div>
          <div className="progress"><i style={{ width: `${progress}%` }} /></div>
          <div className="metrics three"><div><strong>{Math.min(distance, 1000).toFixed(0)}</strong><span>metres</span></div><div><strong>{clock(elapsed)}</strong><span>time</span></div><div><strong>{pace ? clock(pace) : "—"}</strong><span>pace /km</span></div></div>
          <div className="run-foot"><span>{hr ? `${Math.round(hr)} bpm` : "HR —"}</span><span>{rallies.length} recent calls</span></div>
          {rallies.length > 0 && <p className="latest-call">“{rallies[0]}”</p>}
        </div>

        <div className="lab-card cost-card">
          <div className="card-heading"><h2>Cost</h2><span>{summary.pricing.version || "Live usage"}</span></div>
          <div className="metrics four"><div><strong>{inputTokens}</strong><span>input tokens</span></div><div><strong>{outputTokens}</strong><span>output tokens</span></div><div><strong>{money(costs.live + costs.report)}</strong><span>LLM</span></div><div className="total"><strong>{money(costs.total)}</strong><span>total / km</span></div></div>
          <div className="breakdown"><span>Live LLM {money(costs.live)}</span><span>Report {money(costs.report)}</span><span>TTS {money(costs.fish + costs.eleven)}</span><span>{summary.fishBytes} bytes · {summary.elevenCharacters} chars</span><span>{summary.memoryHits + summary.diskHits} cache hits</span><span>{summary.fallbacks} fallbacks</span></div>
        </div>
      </section>

      <section className="lab-card history-card">
        <div className="card-heading"><h2>Version history</h2><span>Saved locally</span></div>
        {history.length === 0 ? <p className="empty">Completed runs will appear here.</p> : <div className="history-scroll"><table><thead><tr><th>Date</th><th>Version</th><th>Coach</th><th>Calls</th><th>Tokens</th><th>Cost / km</th><th>Change</th></tr></thead><tbody>{history.slice(0, 12).map((run, index) => {
          const total = calculateCosts(run.summary).total;
          const previous = history[index + 1] ? calculateCosts(history[index + 1].summary).total : null;
          const delta = previous && previous > 0 ? (total - previous) / previous * 100 : null;
          return <tr key={run.id}><td>{new Date(run.createdAt).toLocaleString()}</td><td>{run.config.label || "Untitled"}</td><td>{coaches.find(([id]) => id === run.config.persona)?.[1] ?? run.config.persona}</td><td>{run.config.coachingEnabled ? "Standard" : "None"}</td><td>{run.summary.liveInput + run.summary.liveOutput + run.summary.reportInput + run.summary.reportOutput}</td><td>{money(total)}</td><td className={delta != null && delta < 0 ? "better" : ""}>{delta == null ? "—" : `${delta > 0 ? "+" : ""}${delta.toFixed(1)}%`}</td></tr>;
        })}</tbody></table></div>}
      </section>
    </main>
  );
}
