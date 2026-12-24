# Rally Cost Lab

The Cost Lab is a local-only experiment flow. It activates only when all three
conditions are true: a Debug build, an iPhone Simulator destination, and the
`--cost-lab` launch argument supplied by the `RAlly Cost Lab` Xcode scheme.
Release, TestFlight, App Store, physical-device, and ordinary `RAlly` scheme
runs cannot activate it.

## Run it

1. In Terminal, run `cd simulator && pnpm dev`, then open
   `http://localhost:5173/cost-lab`.
2. In Xcode, select the **RAlly Cost Lab** scheme and an iPhone Simulator. Run
   the app and tap **Let's Rally** once so the dashboard shows **App ready**.
3. Choose a version note, coach, and Rally-call setting in the dashboard, then
   click **Run 1 km test**. The result and comparison history save locally when
   the post-run report finishes.

The test runs at real time. This is intentional: accelerating simulated time
changes the number of LLM/TTS requests that can complete while the run is in
progress, which makes cost comparisons misleading.
