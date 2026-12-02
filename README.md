# sm 1.5 - MATLAB Measurement Automation System

**Architecture rule: complex functionality beyond simple device get/set belongs in virtual instruments. Do not modify engine code unless absolutely necessary.** Keep device commands in physical drivers; implement sequencing, protection, synchronization between instruments, and derived controls in virtual instruments using the existing rack APIs. See [virtual instrument authoring](docs/VIRTUAL_INSTRUMENT_CREATION_GUIDE.txt).

## 🚀 QUICK START:
- SM setup, measurement workers, and Slack notifications run without Java. To open the scan and queue GUIs with `-nojvm`, use MATLAB R2025a or newer.
- Clone or download the latest `sm-dev` or `sm-main` repository to your desktop
- Copy the newest recipe demo (`demos/demo.m` or `demos/demo_nE.m`) and adapt it to your experiment
- `demos/demo_nE.m` is hardware-free (toy + virtual instruments) and is safe to play with on any machine
- For recipe-based local debugging (no engine worker), call `smready(recipe, singleThreaded=true)`
- Explicit-rack debug-only scripts belong in `tests/` (git-ignored), not `demos/`
- For rack-script migration to recipe, see `docs/INSTRUMENT_SETUP_GUIDE.txt` ("RACK SCRIPT -> RECIPE SCRIPT MIGRATION")
- Use `smgui_small` to edit and run one scan; use `sm` for the scans library and turbo queue
- Use `smget("channel")` and `smset("channel", value)` for quick channel access
- Run `smcheckdependencies` after `sminit` for the toolbox, support-package and runtime report. Setup automatically checks core requirements and the instruments selected in a recipe; see `docs/INSTRUMENT_DEPENDENCIES.md`.
- Use `smget("instrument", "property")` and `smset("instrument", "property", value)` for screened public-property access on the engine rack
- For the Montana strain setup, run `smstrainwarmup()` after stopping scans: it zeros the strain controls, starts warmup, waits up to 6 hours for `Ready`, then starts pump down with 3 nitrogen purges and no bakeout. It returns when pump down starts.
- Use `smplot('filename.mat')` to recreate plots
- Use `smplot('filename.mat', "figure", 2000)` to choose the replay figure; incomplete scans show the latest outer slice containing acquired data, with unacquired heatmap regions left blank.
- Use `smload('filename.mat')` to load saved data into a struct for analysis:
	- `payload.scan`: original scan struct
	- `payload.data`: original data cell array, including unacquired `NaN` values
	- `payload.channels`: struct mapping get-channel names → numeric arrays (fieldnames are sanitized via `matlab.lang.makeValidName`)
	- `payload.setchannels`: struct mapping set-channel names (with `_set` appended) → axis vectors
	- `payload.metadata`: filename/comments/consts
	- Optionally: `payload = smload(___, 'includeRaw', true)` adds `payload.raw`
- Both helpers accept `(folder, fileNum, nThMatch)`; numbered lookup counts data files and skips definition-only `_scan.mat` sidecars. `smload` reports ambiguous sanitized channel names instead of silently overwriting data.

## 🔑 KEY CONCEPTS:
- **Batch Optimization (Pipeline Design)**: A major source of scan speed is coordinated design across `measurementEngine`, `instrumentRack`, and instrument classes. The engine precomputes scan metadata, `instrumentRack` caches/compiles channel plans and batches physical access by instrument, and instrument classes split `getWriteChannelHelper`/`getReadChannelHelper` so query writes are dispatched first and reads are collected after parallel settle time. Most users can rely on normal scan definitions without manual batching logic.
- **Vector Channels**: Rack batching can issue at most one physical channel per instrument in each batch step, so multiple scalar channels from the same instrument still require multiple instrument transactions. When an instrument supports vector reads (e.g., `XY`, `XTheta`, `YTheta`, `RTheta`), one request returns multiple values, which can cut communication overhead by large factors. They are plotted/saved as scalar channels with `_#` appended (e.g., `XY_1`, `XY_2`). The scan GUI uses scalar set channels; `smset` also accepts vector writes when the instrument supports them, such as `smset("M", [1 6 2 5])` for the breakout box.
- **Worker Engine (safe/turbo)**: Turbo mode uses a multi-process pipeline (client GUI + worker engine process) and asynchronous snapshot updates to achieve extremely fast scan speed. When constructed from an `instrumentRackRecipe`, measurements run on a worker engine by default; use `singleThreaded=true` to materialize the recipe on the client for local debugging. The scan GUI "Run" uses safe mode, while the queue GUI "Start" uses turbo mode.
- **Class-First Design**: The new codebase uses classes extensively for cleaner structure. Instrument classes inherit `instrumentInterface`, so most plumbing is already handled; simple instruments should require minimal code (typically just constructor/channel definitions plus small get/set helper methods).
- **Slack Notifications**: Completed and stop-requested queue scans can send their saved image/data and status to Slack; stop notifications include the stop reason. Set `recipe.slack_notification_account_email` to one email or a string array of emails to send a separate private DM to each account; leave it empty to send to the configured group channel. Slack connection/API failures are non-fatal and are reported through `experimentContext`; failure for one recipient does not prevent attempts for the others.
- **Finish Actions ("Set After")**: The scan GUI's **When finished or canceled** panel uses checked rows to set scalar channels and unchecked rows to record their final values. All sets run before the reads, and the actions run before final saving after normal completion, cancellation, or a handled acquisition error. Refreshed rows are saved in `scan.finish` and included in MAT/PPT output.
- **Protected Gates**: Enable `virtual_gate_bg_Use` or `virtual_gate_tg_Use` in `demos/demo.m`, then use the protected `V_bg`/`V_tg` and `I_bg`/`VI_bg` channels rather than their `_raw` counterparts. After `occurrence` out-of-range current reads (default 3, minimum 2) at strictly increasing absolute protected SET voltages, the gate is zeroed immediately without a ramp and the active scan stops gracefully, preserving its reason and partial final data. Change live limits with `smset("virtual_gate_bg", "currentMin", ...)`, `currentMax`, or `occurrence`.
- **GUI Updates**: `smgui_small` has scrollable Constants, loop, and finish-action sections, and numeric range edits update in place so the active textbox keeps focus. The programmatic `sm` queue GUI keeps library, pending-queue, draft, and runner state outside its disposable singleton view; closing it does not stop or clear anything, and `sm` reopens it. Queue controls stay usable during turbo scans and fully lock during an external safe-mode scan. Repeated Run/Start clicks during an active scan are ignored.
- **Loading Data**: `smload` returns a `payload` struct with named channel arrays in `.channels` and set axes in `.setchannels`.
- **Scan Ranges**: Use `loops(i).setchanranges = {[start end], ...}`, one numeric endpoint pair per set channel. Endpoints and `npoints` remain editable in the GUI; `[value value]` holds a channel constant. Use virtual instruments for nonlinear transformations. GUI, execution, and saves share this endpoint-only format. See `docs/SMBRIDGE_GUI_ARCHITECTURE.txt`.
- **Scan Files**: Loading requires the current format. Older `rng` fields, missing range entries, point-list structs, and scalar/oversized endpoint definitions are rejected, without automatic conversion.
- **Virtual Instruments**: The default home for functionality beyond simple device get/set: coordinated updates, protection sequences, synchronization, complex scans, and parameter conversions (e.g., gate voltages to n/E). Compose physical channels through `instrumentRackProxy`; keep experiment-specific logic out of the engine.
	- Base class `virtualInstrumentInterface` lives in `code/sm2`; concrete helpers in `code/instruments` should follow the layout shown in `instrument_demo.m`.
- **Scan Stop**: Escape, a confirmed plot-window close, and instrument-requested safety stops follow the same graceful-stop path: finish actions and final saving still run, the stop reason is recorded, and a queue leaves its remaining entries pending.
- **Close Button (X)**: Clicking the plot-window close “X” during a scan asks for confirmation before stopping and closing it.
- **Avoid Nested `rackGet`**: The rack rejects nested batch gets while physical channels are active. Virtual channels run after that lock is released, so derived reads belong in a virtual instrument's `getReadChannelHelper` and must use its `instrumentRackProxy`.
- **Worker-Safe Logging (Required)**: In `code/sm2` and `code/instruments`, always use `experimentContext.print(...)` for terminal/status output. Do not use base MATLAB `fprintf(...)`/`disp(...)` there for status logging; worker-to-client log routing depends on `experimentContext.print(...)`. (Demo/utility scripts can use local printing when worker routing is irrelevant.)

## 🔔 SLACK API SETUP

Create `secrets.env` in the repository root, next to `README.md`. The file is already git-ignored; never commit Slack tokens or copy them into a demo/recipe.

Private DMs use MATLAB's web client to look up email addresses. The only required secret is the Slack API token:

```dotenv
slack_notification_api_token=xoxb-your-bot-token
```

Set one or more recipients in the copied recipe (accounts in the bot's Slack workspace):

```matlab
recipe.slack_notification_account_email = "you@example.com";
% Or notify multiple accounts separately:
recipe.slack_notification_account_email = ["you@example.com", "colleague@example.com"];
```

- To send to the configured group channel instead, leave `recipe.slack_notification_account_email` empty and add `slack_notification_channel_id=C0123456789` to `secrets.env`.
- `slack_notification_account_email` is also accepted in `secrets.env` as a comma-separated list, for example `slack_notification_account_email=you@example.com,colleague@example.com`. Normally omit it so each copied recipe controls its DM recipients. If set there, it takes precedence over the recipe value and over the channel ID.
- Email lists are trimmed, blank entries ignored, and duplicates removed case-insensitively. Each recipient receives the PNG, MAT file, and status; successfully resolved user IDs are cached per account. The queue displays the email list with the full list in its tooltip.
- Queue notifications also include the PC's Windows username, the main setup script filename (captured when the engine is created), and the cryostat inferred from instrument classes in the rack/recipe. This applies to both private DMs and the group channel, including stopped scans. No hardware queries are made for identification.
- Recognized setups are Montana 1, Montana 2, attoDRY, OptiCool, Cmag (`instrument_4GMPS`, the Cryomagnetics 4G magnet controller), Strain controller, MPMS3, and FourNine. Multiple matches are listed together; racks with no recognized instruments show `Unknown`. Initialization from the Command Window is labeled `Command Window` instead of guessing a script from the editor.
- Run or rerun `sminit` after creating or changing `secrets.env`, then call `smready(...)` so the loaded settings reach the measurement engine.
- `slack_notification_webhook` is still loaded for compatibility, but webhook-only setup is not sufficient for the current image/data upload path.

## 📘 CANONICAL GUIDES
- `docs/BREAKOUT_BOX.md` (4×8 relay-matrix firmware, USB driver and eight-contact anisotropy scan)
- `docs/INSTRUMENT_SETUP_GUIDE.txt` (setup workflow, rack usage)
- `docs/INSTRUMENT_DEPENDENCIES.md` (MATLAB requirements, hardware support packages and vendor runtimes)
- `docs/INSTRUMENT_CREATION_GUIDE.txt` (instrument authoring best practices)
- `docs/SDG2042X_WAVEFORM_GENERATORS.md` (72-tone DDS, native pure sine, protected master resync, CSV loading, and unchanged TrueARB)
- `docs/ARBITRARY_ARRAY_SWEEPS.md` (write-only index mapped to configurable arbitrary values and destination channel)
- `docs/ANC300_CAPACITANCE_DIAGNOSTICS.md` (stick-slip capacitance diagnostics, safety, commands, and current API gap)
- `docs/VIRTUAL_INSTRUMENT_CREATION_GUIDE.txt` (virtual instrument authoring)
- `docs/MEASUREMENT_ENGINE_ARCHITECTURE.md` (engine/recipe/safe/turbo architecture + worker protocol)
- `docs/general_coding_guidelines.md` (repo-wide coding guidelines; includes git guidelines)
- `docs/SMBRIDGE_GUI_ARCHITECTURE.txt` (smbridge GUI structure and scan flow)
- `docs/QUEUE_GUI_DESIGN.md` (programmatic queue-GUI behavior and regression contract)
- `docs/ATTODRY_AUTOFOCUS_AUTOSHIFT_DESIGN.md` (XY autoshift control design, stepper physics, tolerance rationale)

## 🔧 TROUBLESHOOTING:
- Check instrument addresses and VISA connections (especially adaptor index for GPIB)
- Verify channel names match exactly (case-sensitive)
- When all else fails, try restarting everything

---

📅 **Last Updated**: 20261202
