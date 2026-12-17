# Measurement Engine Architecture (SM 1.5 / sm2)

## Overview

**Extension rule: complex functionality beyond simple device get/set belongs in virtual instruments. Do not modify engine code unless absolutely necessary.** Use the existing instrument/rack APIs for coordinated updates, protection, synchronization between devices, and derived controls. An unavoidable core change must address a documented API limitation or core bug and remain generic. See [virtual instrument authoring](VIRTUAL_INSTRUMENT_CREATION_GUIDE.txt).

`measurementEngine` is the client-side orchestrator that runs scans against an `instrumentRack`.
It supports:

- **Rack mode (single-threaded)**: the rack is constructed on the client and the measurement loop runs on the client.
- **Recipe mode (worker engine)**: the rack is constructed on an engine worker from an `instrumentRackRecipe`, and the measurement loop runs on that worker.
- **Recipe mode (single-threaded debug)**: the recipe is materialized on the client (`singleThreaded=true`) and the measurement loop runs on the client.

The legacy GUIs (`smgui_small`, `sm`) are supported through `smbridge` (`smready` + `smguiBridge`).

## Construction modes

### Rack mode (client rack)

- Create and populate an `instrumentRack` on the client.
- Construct the engine with:

```matlab
engine = measurementEngine.fromRack(rack);
```

### Recipe mode (worker engine)

- Build an `instrumentRackRecipe` (serializable construction steps).
- Construct the engine with:

```matlab
engine = measurementEngine(recipe);
```

For local debugging with the same recipe (no engine worker):

```matlab
engine = measurementEngine(recipe, singleThreaded = true);
```

In recipe mode, the engine:

- creates a process pool sized to \(1 + \sum \texttt{numWorkersRequested}\)
- starts the engine worker via `parfeval`
- builds the rack on the engine worker
- publishes channel metadata back to the client (friendly names + sizes)

## Scan execution modes (safe vs turbo)

`measurementEngine.run(scan, filename, mode)` supports two update strategies when running on a worker engine:

- **safe**: the worker sends a `safePoint` after each datapoint; the client updates plots for each point and acks each update.
- **turbo**: the worker accumulates dirty data/plot updates and sends one compact `turboDirty` batch only after the client has processed the previous batch; the client owns plotting, temp saves, and final save assembly.

In the legacy GUIs:

- Scan GUI "Run" uses **safe** mode.
- Queue GUI "Run" uses **turbo** mode.

### Worker-side scan functions

Each mode has a dedicated static method with a self-contained measurement loop (no shared callbacks or function-handle indirection):

- `runTurboScanCore_(rack, scanObj, scanControlToEngine, engineToClient, requestId, snapshotInterval, logFcn)` — turbo loop.
- `runSafeScanCore_(rack, scanObj, scanControlToEngine, engineToClient, requestId, logFcn)` — safe loop.

Both functions precompute channel and display indices, wait times, dimensions
and strides per loop. Only the client holds the full scan arrays. The worker
previously allocated and filled a second full copy that the caller discarded.

A third function, `runScanCore_`, handles **single-threaded** (rack mode) scans. It uses the live figure handle for stop detection instead of a PDQ.

Recipe-built racks make two immediate attempts for channel get/set operations
in worker mode. If an acquisition-loop error still escapes that retry boundary,
the scan core converts it into a run-scoped stop request. Turbo mode flushes its pending
dirty data before `runDone`; the client then applies finish actions and writes
the normal partial final save with `stopRequested` and `stopMessage` metadata.

## instrumentRack hot-path notes (2026-02)

Recent rack-side changes that affect scan/runtime behavior:

- Channel friendly-name lookup now uses a `dictionary` cache (instead of repeated linear `find(...)` scans).
- `rackGet` now caches a compiled plan keyed by the ordered channel list:
  - pre-resolved instrument handles
  - pre-resolved instrument-local channel indices
  - precomputed physical batch groups (one channel per instrument per batch)
  - virtual-channel positions
- `instrumentRack.channelTable` now stores instrument-local `channelIndices` so repeated get/set paths avoid channel-name resolution.
- Read-delay ordering is precomputed and cached at channel-registration time (no per-call re-sort for hot paths).
- Set/ramp helpers operate on row-index vectors + cell arrays instead of table copy/filter loops.
- Ramping caches rack-level command and verification state separately:
  - `lastCommandedValues` updates after successful write dispatch.
  - `lastVerifiedValues` updates only after `setCheck` passes.
  - ramp start-value decisions prefer `lastCommandedValues` and only fall back to live `get(...)` when no command has been dispatched yet.
- The fixed ramp-loop `pause(0.75)` was removed. Write pacing is now an instrument-level concern via:
  - `instrumentInterface.writeCommandInterval`
  - `instrumentInterface.writeCommandIntervalMinWrites` (interval starts only after this many writes since last successful read)
  - internal set-write/set-check interval hooks, which state-only helpers can override so they do not consume the physical-I/O pacing budget
  - successful `getRead` resets the write-backlog counter.

### Stop signal (worker modes)

The public read-only observable properties `activeRunMode` (`""`, `"safe"`, or
`"turbo"`) and `activeRunPhase` (`"idle"`, `"startup"`, `"acquiring"`, or
`"finalizing"`) expose the complete run lifecycle to GUI clients. Every success
and error cleanup path returns them to empty mode and idle phase.

GUI clients request a run-scoped graceful stop through
`engine.requestScanStop(message)`. The method accepts only startup/acquisition,
latches the first reason, routes through the same local or run-ID-scoped worker
stop path described below, and is a no-op while idle or finalizing.

Confirming **Stop Now** sends the stop to the active worker from the GUI callback.
The client still accepts the final data and records the stop even if the worker
has already queued its completion. Use **Stop Now** or **Escape** for finish
actions and a partial final save. A MATLAB Ctrl+C can interrupt either step.
Unwinding the client releases the worker's outstanding acknowledgement wait.

The client sends a stop signal by placing `struct("type", "stop", "requestId", runId)` on the dedicated `scanControlToEngine` PDQ. The worker scan functions check for it at multiple points in the measurement loop:

1. Check `scanControlToEngine.QueueLength > 0` (cheap, no blocking).
2. If > 0, `poll` the message.
3. Verify `type == "stop"` before stopping. Non-stop messages are discarded.

Safe and turbo scan cores also require `requestId` to match the active run, so
late control messages from an earlier scan cannot affect the next scan.

Interruptible waits (`startwait`, `waittime`) use the same inline pattern: poll the PDQ between short `pause` steps.

Instrument callbacks executing on the engine worker can request a graceful stop through
`experimentContext.requestScanStop(message)`. The hook is active only for the
current run, so calls outside a scan are no-ops. The first request is latched,
printed through the worker relay, and sent to the client as a run-ID-scoped
`scanStopRequested` message. The worker scan core stops normally, the client
prints the message, finish actions still run, and `saveFinal_` writes the MAT
files and attempts PNG, PowerPoint, and FIG export before `engine.run` returns.
Run metadata records `stopRequested` plus `stopMessage`. Queue mode then breaks
without removing or starting the next queued entry.

Secondary instrument workers spawned through `instrumentWorker` receive both
the `experimentContext.print` relay and a structured scan-stop event relay.
The client discards secondary-worker stop requests when no scan is active.
During a scan it deduplicates the first request, attaches the active run ID, and
forwards the message through the engine scan-control queue. The engine then
invokes its normal `experimentContext.requestScanStop(...)` handler, so logging,
metadata, final saving, and queue behavior match an engine-worker instrument
request. The same event invokes the local handler in single-threaded mode.

### Stop signal (single-threaded)

In rack mode, `runScanCore_` receives the live figure handle. At each check point
it reads `get(figHandle, "CurrentCharacter")` for ESC and checks the engine's
run-scoped stop-request flag. The engine remains marked active through finish
actions and final saving. During acquisition, the live figure is hidden from
handle searches so `close all` cannot accidentally stop a scan; explicitly
closing that figure still requests confirmation and follows the graceful-stop
path.

### Safe mode protocol

For each data point read:

1. Worker sends `safePoint` to `engineToClient`: `struct("type", "safePoint", "requestId", ..., "loopIdx", ..., "count", ..., "plotValues", ...)`.
   - `plotValues` is a column vector (length = number of display channels).
2. Worker waits for a response on `scanControlToEngine`:
   - Records `QueueLength`, polls that many messages, handles each one at a time.
   - `"ack"` — proceed to the next point.
   - `"stop"` — set stopped flag and break.
3. The client applies the point and sends `ack`. A confirmed stop is sent independently, including while the worker is waiting for an acknowledgment.

Before settling at a new outer-loop value, the worker sends a `sweepReset` for
displays whose line or image belongs to the previous sweep. The local rack
performs the same reset directly.

### Turbo mode protocol

1. The client preallocates flat data arrays for the measured channels.
2. At each read the worker appends dirty entries (`channelIdx`, `flatIdx`, `values`) and the display updates (`plotDispIdx`, `plotX`, `plotY`, `plotValues`) as blocks to a pending batch.
3. Periodically (default 0.2 s, controlled by the `turboSnapshotInterval` property), the worker sends `turboDirty` only if the previous `turboDirty` has been acknowledged by the client with `turboReady`. This check also runs between the short pause steps in `startwait` and `waittime`, so pending data can reach the GUI during settling without taking new measurements or blocking on an acknowledgment.
4. If the client is behind, the worker keeps acquiring and coalesces more dirty entries into the pending batch instead of enqueueing more GUI data.
5. Client applies every `turboDirty` batch to its local flat data mirror and live plots, then sends `turboReady`.
6. Worker flushes any final pending dirty batch before `runDone`; `runDone` is control-only (`ok/completed/error`) and does not carry the full data cell.

Live lines append each batch at its sweep coordinates. A reread replaces the
value at that sweep index. When any enclosing loop advances, the next display
batch clears the affected lines and images before applying the new slice.
This includes changes beyond a one-point loop. A batch spanning several sweeps
keeps every data update for saving and displays only the current sweep.
After acquisition the figure exposes ordinary MATLAB lines with the full
sweep axis and NaNs at unmeasured points. Stopping during settling leaves
the new sweep empty. Reopening an incomplete file with `smplot` shows the
latest slice with data. Heatmaps hide NaNs, update even when a row ends
in NaN, and include a partially acquired row before export.

If client-side plot or GUI processing fails, the client sends an aborting `stop`
control. This releases any outstanding final `turboDirty` acknowledgement wait
before the error is rethrown on the client.

### Temp saves

Single-loop scans have no intermediate save. For multi-loop scans, the client
writes `<experimentRootPath>/temp/<run stem>_partial.mat` on the first eligible
read and then at most once per `saveMinInterval` (10 minutes by default).
Changing the data path does not move the experiment's recovery folder.

Only the engine knows which loops a point reaches and which readings the
client has received. A set-only `saveloop` sends no readings of its own.
The engine marks the last read up to that loop, or the first available read
after it, when the point reaches the selected loop. Local acquisition,
`safePoint` and `turboDirty` use the same rule.

The client writes `scan` and `data` to a staging file before replacing the
checkpoint. If a previous run left a file with the same name, SM adds a
numbered suffix. It reports a checkpoint write failure once per run and keeps
acquiring. A successful final data save removes only this run's checkpoint.
If the final save fails, the last successful checkpoint remains available.

## Core data structures

### `measurementScan`

`measurementScan` is a self-contained, serializable scan description. It records:

- constants (`consts`)
- finish actions (`finish`; the scan GUI's "Set After" controls)
- loop definitions (`loops`, including `startwait`/`waittime` as `duration`)
- save-loop metadata (`saveloop`)
- plot selections (`disp`)
- mode flag (`"safe"`/`"turbo"`)
- timing fields (`startTime`, `endTime`, `duration`) filled by `measurementEngine`

Current scan structs are validated via `measurementScan.fromStruct(...)`.
Each loop requires `npoints`, `setchan`, and one numeric `[start end]` entry in
`setchanranges` per set channel. Get-only loops use an empty range cell array.
Older range formats and point lists are rejected; there is no automatic conversion.

The scan GUI, bridge and engine resolve display selections with
`measurementScan.displayChannel`. Removing a record channel shifts later
scalar indices. A unique name identifies the new index. When a name occurs
more than once, the acquisition loop distinguishes the traces and a matching
index distinguishes repeats within that loop. For heatmaps the acquisition
loop is one below the display's outer loop. The GUI drops unavailable
selections and direct runs reject unresolved references.

If a scan includes any legacy "get constants" entries (`consts(k).set == 0`),
`measurementEngine.run(...)` refreshes them once at run start (after applying
any checked set constants) so the saved MAT/PPT metadata reflects run-start
constant values.

`scan.finish` uses the same row contract as `scan.consts`. Nonzero `set` rows
set scalar channels first; zero `set` rows then read and store the final values:

```matlab
scan.finish = [ ...
    struct("setchan", "V_bg", "val", 0, "set", 1), ...
    struct("setchan", "I_bg", "val", NaN, "set", 0)];
```

Startup constants, acquisition, finish actions, and final saving all execute
while the scan is marked active. Once a stop is observed, SM skips pending
startup actions and discards unsent sweep setpoints. An instrument call
already in progress can still finish. Unread startup values remain NaN.
Finish actions run after normal completion, cancellation or an acquisition
error. Acquisition errors follow the graceful-stop path. Setup and finish
errors propagate to the caller after cleanup.

### `instrumentRackRecipe`

`instrumentRackRecipe` is a serializable "build plan" for constructing a rack on a worker:

- `addInstrument(...)` / `addVirtualInstrument(...)`
- `addChannel(...)`
- `addStatement(instrumentFriendlyName, ...)` for additional worker-side code
  - Statements are evaluated sequentially in insertion order immediately after the named instrument is set up.
  - Prefer one executable line per `addStatement(...)` call so individual setup lines are easy to comment out in demos/scripts.

#### Worker pool sizing (recipe mode)

Recipe mode cannot inspect instrument objects on the client, so **pool sizing is explicit**:

- Pass `numWorkersRequested = N` (reserved name-value) to `addInstrument(...)` / `addVirtualInstrument(...)`.
- Default is `0`.

Example:

```matlab
recipe.addInstrument("h", "instrument_myInst", "myInst", ..., numWorkersRequested = 2);
```

## Worker communication

All inter-process links use `parallel.pool.PollableDataQueue` (PDQ) and explicit polling loops:

- Check `QueueLength > 0` before nonblocking polls. During a worker scan the
  client uses a timed receive ending at the next 50 ms GUI update. Messages
  wake it immediately. The former microsecond `pause` repeatedly serviced
  MATLAB graphics even while there was no new scan data.
- No `Destination` option.
- Avoid listener-based `afterEach` for latency stability.

### PDQ channels

Three PDQ channels connect the client and engine worker:

- `engineToClient`: worker → client, created by the client and passed to `parfeval`. Messages: `engineReady`, `rackReady`, `safePoint`, `sweepReset`, `turboDirty`, `scanStopRequested`, `runDone`, `evalDone`, `rackGetDone`, `rackSetDone`, `instrumentPropertyGetDone`, `instrumentPropertySetDone`, `rackDispDone`, `parfeval`.
- `clientToEngine`: service/RPC client → worker queue, created by the worker and sent back via `engineReady`. Messages: `run`, `shutdown`, `eval`, `rackGet`, `rackSetWrite`, `rackSetCheck`, `rackSet`, `instrumentPropertyGet`, `instrumentPropertySet`, `rackDisp`, `rackEditInfo`, `rackEditPatch`, `parfevalDone`.
- `scanControlToEngine`: scan-control client → worker queue, created by the worker and sent back via `engineReady`. Messages: `stop`, `ack`, `turboReady`.

### Message flow during a scan

```text
clientToEngine PDQ: client enqueues service/RPC messages, worker polls outside scan cores
scanControlToEngine PDQ: client enqueues scan-control messages, worker scan cores poll

Client                            clientToEngine PDQ                 Worker
  |                                      |                              |
  |-- run ----------------------------->|                              |
  |                                      |-- poll run before scan ----->|
  |                                      |                              |

Client                       scanControlToEngine PDQ                 Worker
  |                                      |                              |
  |-- ack or stop (safe mode) --------->|                              |
  |                                      |-- poll ack/stop ----------->|
  |                                      |                              |
  |-- turboReady or stop (turbo mode) ->|                              |
  |                                      |-- poll turboReady/stop ---->|

engineToClient PDQ: worker enqueues, client polls

Client                            engineToClient PDQ                 Worker
  |                                      |                              |
  |<-- poll safePoint ------------------|                              |
  |                                      |<-- safePoint ----------------|
  |                                      |                              |
  |<-- poll turboDirty -----------------|                              |
  |                                      |<-- turboDirty ---------------|
  |                                      |                              |
  |<-- poll runDone --------------------|                              |
  |                                      |<-- runDone ------------------|
```

## experimentContext (shared context + printing)

`experimentContext` provides process-local context and a worker-safe printing API:

- `getExperimentRootPath()` returns the current experiment root path. In normal flows this path is set by `measurementEngine` via `setExperimentRootPath(...)`.
- `print(...)` is the required status-print API:
  - `print(message)`
  - `print(format, ...)`
  - `print(fileId, format, ...)`
- On the client (or single-threaded runs), `print(...)` emits text locally.
- On an engine worker, `print(...)` relays stdout/stderr-style messages through the configured `parallel.pool.DataQueue` (`relayWorkerFprintf`) so logs appear on the client.
- Worker calls with non-stdout/stderr file IDs still pass through to MATLAB `fprintf(...)` for that file handle.

Rule for core runtime code: in `code/sm2` and `code/instruments`, use `experimentContext.print(...)` for terminal/status output; do not use direct `fprintf(...)`/`disp(...)` for status logging.

## Client vs worker execution helpers

- **Client eval (Queue GUI statements)**: Queue statements are evaluated on the client via `evalin("base", ...)` (not via `smeval`).
- **Worker eval (optional output)**: `smeval(codeString)` calls `measurementEngine.evalOnEngine(...)` in recipe mode and can return a single output when called with an output argument.
- **Instrument properties**: `smget("instrument", "property")` permits public
  or read-only properties; `smset("instrument", "property", value)` additionally
  requires public set access. Instrument lookup, property lookup, access, and
  the actual read/write are screened separately on the rack. Worker operations
  are caught and returned as step-specific messages printed via
  `experimentContext`.

## Instrument workers (generic spawning)

Workers cannot spawn workers. If an instrument needs additional background worker(s) (monitor loops, streaming acquisition, etc.), worker-side code must request the client to start them.

Request IDs use a process-local MATLAB counter and are matched by message type
within the engine's queues. Client RPCs and instrument-worker spawn requests do
not require Java to be loaded.

### Recommended instrument-worker API

In recipe mode, the engine worker installs a client-spawn hook in `experimentContext`.

Normal instrument code should call:

- `instrumentWorker(...)` (public session constructor)

`instrumentWorker(...)`:

- creates the worker↔instrument PDQ pair
- requests the client-side pool spawn
- waits for the initial handshake
- returns an `instrumentWorker` object with:
  - `instQueryInstWorker(command, timeout)`
  - `instSendToInstWorker(command)`
  - `instFlushFromInstWorker()`
  - queue handles and `workerFuture`

Recommended constructor pattern:

```matlab
obj.numWorkersRequired = 1;
obj.handle_worker = instrumentWorker("myInst_worker", @myWorkerMain, requiredArg1, requiredArg2);
obj.communicationHandle = obj.handle_worker;
```

Worker entry-point contract:

```matlab
function myWorkerMain(instWorker, requiredArg1)
    % instWorker is an instrumentWorkerRuntime created by the generic
    % worker bootstrap wrapper.
    command = instWorker.instWorkerPollFromInst();
    instWorker.instWorkerSendToInst(command.rawCommand);
end
```

Only pass required, instrument-specific inputs directly. Generic runtime context should come from `experimentContext` on the worker when available.

### Low-level spawn primitive

`requestWorkerSpawn(...)` remains the lower-level worker→client spawn helper used internally by the `instrumentWorker` constructor.

Use it only when you deliberately need a custom spawn pattern that is not the normal instrument-owned request/reply worker model.

If the request is **queued** (pool too small), the engine throws a clear error instructing you to increase `numWorkersRequested` and restart the engine.

## Data saving

The engine assigns automatic filenames at launch and advances the shared
run number once on exit, including acquisition, finish and save errors.
An intervening manual edit takes precedence. Explicit filenames leave the
counter unchanged. A run number can therefore be used even when startup
or a failed write leaves no final MAT file.

The engine checks occupied MAT prefixes from the requested number through
`999` with one directory listing. After run `999`, or if every remaining
number is taken at launch, SM creates a new sibling directory and starts at
`001`. The default sequence is `data/`, `data_2/`, `data_3/`. Existing files
and folders are skipped. The shared path and number update both GUIs.

On R2025a and newer, MATLAB can report a missing scene node asynchronously on
a figure's web canvas. SM reports this once per affected canvas and pauses its
live plot updates. Acquisition, the stop controls and MAT saving continue.
After saving the MAT file, SM rebuilds an affected plot once from that file
for display and export. If the new canvas also fails, the MAT file can be
reopened with `smplot`. Other MATLAB warnings use their original handlers.

At the end of a run:

- Checked/unchecked `scan.finish` rows are set/read before final image and PPT
  work. The refreshed rows are stored in the final MAT and PPT text.
- If a finish action fails after acquisition, SM still saves the readings,
  marks `scan.isComplete` false and records the error identifier and message
  in `scan.finishError`. Unverified finish readbacks are NaN. SM skips image
  and PPT exports and rethrows the original error so the queue stops. This
  protects one-loop scans, which have no temporary save.
- The final MAT file contains `scan` and `data`.
- The scan timing fields (start/end/duration) are saved and included in PPT header text (when PPT is enabled).
- The scan object is also saved to a separate `*_scan.mat`.

## Where to look in code

- `code/sm2/@measurementEngine/measurementEngine.m`: orchestration, worker protocol entry points, and method declarations.
- `code/sm2/@measurementEngine/runWorkerCore_.m`, `runScanCore_.m`, `runTurboScanCore_.m`, `runSafeScanCore_.m`, `saveFinal_.m`, `engineWorkerMain_.m`: large engine methods split into separate class-folder files.
- `code/sm2/measurementScan.m`: scan abstraction + current-format validation.
- `code/sm2/instrumentRackRecipe.m`: worker rack construction recipe.
- `code/sm2/instrumentWorker.m`: shared request/reply session object for instrument-owned workers.
- `code/sm2/requestWorkerSpawn.m`: lower-level worker→client spawn helper.
- `code/smbridge/*`: legacy GUI integration layer.
