# Coding Guidelines

- **Use virtual instruments for complex functionality beyond simple device get/set.** Physical drivers own device commands and verification; virtual instruments own coordinated updates, protection, synchronization between devices, and derived controls through `instrumentRackProxy`.
- **Do not modify engine code unless absolutely necessary.** First use the existing instrument/rack APIs. If a core change is unavoidable, document the concrete limitation or core bug and keep the change minimal and generic; do not add experiment-specific engine branches.
- Keep implementations **concise**—avoid redundant fallbacks, superfluous assertions, or blunt `warning` spam. If unsure about instrument behavior, pick one option and throw a clear error if expectations are not met. This narrows down the exact behavior needed in a final version.
- Do not add helper methods unless they will be reused and reduce overall line count.
- The main measurement loop (now in `measurementEngine`) must be fast. Pre-emptively do any computation or initialization that can be done before the loop.
- Avoid fixed pacing pauses in rack/engine hot paths; prefer per-instrument pacing via `instrumentInterface.writeCommandInterval`.
- In MATLAB, always prefer double quotes and strings unless a function explicitly requires char arrays.
- Prefer `Name = value` format over `"Name", value` pairs.
- For instrument SDK/API dependencies, prefer copying the required files into the instrument class folder whenever practical instead of relying on external machine-specific paths.
- Remember to set `_Use` flags to 0 in the main demo `demo.m` before staging new changes.
- In demos and personal main scripts, keep instrument addresses, individual `_Use` flags and guarded setup blocks in the same order. See the [main script conventions](INSTRUMENT_SETUP_GUIDE.txt).
- Keep rack channel friendly names as short as convenient: users type them by hand in `smget` and `smset`. Choose names that are clear and unique within the rack, such as `M1` or `nPins`.
- Remember to set email address to "" in all demo files before staging changes for security.
- Prefer datetime/duration classes over `now`/datenum/tic/toc.
- In `code/sm2` and `code/instruments`, always use `experimentContext.print(...)` for terminal/status output instead of base MATLAB `fprintf(...)`/`disp(...)` (except inside `experimentContext` internals). This keeps logs worker-safe via the engine DataQueue. Utility/demo scripts may use local `fprintf(...)`/`disp(...)` when worker routing is not required.
