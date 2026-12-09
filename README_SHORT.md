# README_SHORT

MATLAB R2024a+. Setup, measurement workers, and Slack notifications run without Java. For the GUIs with `-nojvm`, use R2025a or newer.

**Architecture rule: use virtual instruments for complex functionality beyond simple device get/set operations. Do not modify engine code unless absolutely necessary; first compose the existing instrument and rack APIs.**

Quick start:
1. Run install script, or download repo to `C:\Users\<you>\Desktop\sm-dev` (or `sm-main` if on main branch).
2. Copy example main script `demos/demo.m` to outside this repo. Edit:
- instrument addresses
- `_Use` flags
- `requireSetCheck` flags (`false` = no settle wait)
- repository-root `secrets.env` with `slack_notification_api_token`; see **Slack API Setup** in `README.md`
- `recipe.slack_notification_account_email` for private queue notifications: one email or a string array of emails for separate DMs (a channel ID is needed only when this is empty)
- channels and instrument settings as needed
- use `instrument_K2450` for Keithley 2450 instruments; do not run a 2450 in 2400 emulation mode
3. Run.

Setup checks MATLAB/engine requirements in `sminit` and selected instrument
dependencies in `smready(recipe)`. Run `smcheckdependencies` after `sminit` for
the full toolbox, support-package and SDK report, including installation guidance.

Key concepts:
- Arbitrary setpoint lists: use the write-only `index` of `virtualInstrument_array`; scan 1..N with N points. See [array sweeps](docs/ARBITRARY_ARRAY_SWEEPS.md).
- Vector channels are faster than separate scalar reads: `XTheta` is faster than `X` + `Theta`. Saved/plotted as scalars: `XTheta_1` = `X`, `XTheta_2` = `Theta`.
- The measurement engine runs in a separate process.
- Scan GUI `Run` = safe mode. Point-by-point updates. Slower, safer. Use for gate-range tests.
- Queue GUI `Start` = turbo mode. Asynchronous, fast.
- "When finished or canceled" is Set After: checked rows set channels, then unchecked rows record final values before the final save.
- Protected `V_bg`/`V_tg` channels can immediately zero a gate and gracefully stop after 3 out-of-limit current reads at strictly increasing absolute SET voltage (configurable, minimum 2); use the protected current/VI channels, not `_raw`, for this check.
- Press `Escape` or confirm closing the plot window to stop gracefully. Finish actions and final saving still run, and queued entries that have not started remain pending.
- Numeric range edits in the scan GUI preserve textbox focus; repeated Run clicks during an active scan are ignored.
- The programmatic queue GUI keeps its library/queue state when closed; call `sm` to reopen the singleton. Stop Queue finishes the current item, while confirmed Stop Now requests a graceful stop.
- Save and load scan definitions to reuse common scans and avoid rebuilding them each session.
