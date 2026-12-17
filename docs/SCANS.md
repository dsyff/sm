# Running scans and reading data

Start with the [five-point simulated scan](../README.md#run-a-first-scan-without-hardware). With that demo loaded and the rack idle, you can also set the simulated gate voltage and take one resistance reading from MATLAB.

```matlab
smset("V_bg", 0)
resistance = smget("Rxx")
```

The setup script defines these names. If a channel is missing, check the spelling, capitalization and instrument usage flag in your copy of the script.

## Choose what changes and what to record

In the scan editor (`smgui_small`), start with **File → Clear Scan** or reuse a definition with **File → Open Scan**.

- **Sweep.** Add a set channel to loop 1. With **Min** = `-1`, **Max** = `1` and **Points** = `5`, SM requests −1, −0.5, 0, 0.5 and 1. Channels in the same loop advance together. Equal endpoints hold a value fixed. For a custom sequence, use an [array sweep](ARBITRARY_ARRAY_SWEEPS.md).
- **Record.** Select the channels to read at each point. If an instrument supports a combined read such as `XTheta`, one request returns both values. SM plots and saves them separately as `XTheta_1` and `XTheta_2`.
- **Plot.** Select recorded channels for **1D Plots**. With two loops, loop 1 repeats for every value of loop 2. A line for the inner sweep starts over as the outer value changes. A 2D plot keeps the previous rows visible. Unmeasured points stay blank.
- **Finish.** In **When finished or canceled**, check the rows you want SM to set. Leave rows unchecked to read their final values. SM performs all sets before the reads and saves the updated rows in `scan.finish`.

**File → Save Scan** saves a reusable definition. The [n/E example](../demos/demo_nE_scan.mat) uses two loops with [demo_nE.m](../demos/demo_nE.m). Reduce **Points** in both loops for a quick trial.

## Run once or queue several scans

Enter a **Scan Name**. Under **Data File**, select a folder inside your experiment folder and supply a base filename. For the example, use `FirstSweep` in both name fields.

| To do this | Use |
| --- | --- |
| Watch one scan point by point | **RUN** in the scan editor (safe mode) |
| Keep a definition in the scan library | **TO SCANS** |
| Run a series | **TO QUEUE** for each scan, then **Start** in the queue (turbo mode) |
| Reopen the queue and its pending entries | `sm` in the MATLAB Command Window |
| Finish this scan and pause the queue | **Stop Queue** |
| Stop the current scan early | Confirm **Stop Now** in the queue, press **Escape** in the active plot, or confirm closing the plot |

A graceful stop runs the finish actions, saves the acquired data and stop reason, and leaves unstarted scans pending. Let saving finish before closing MATLAB. Queue runs can also send [Slack notifications](SLACK_NOTIFICATIONS.md).

## Find and reopen a measurement

SM uses the next available run number and the scan name. For example, `001_FirstSweep.mat` contains the readings and settings. Its companion `001_FirstSweep_scan.mat` holds the definition alone.

The run number advances even if the scan stops with an error. After `data/999_FirstSweep.mat`, SM starts at `001` in a new folder beside `data/`, normally `data_2/`. It skips existing folders and shows the new path in both GUIs. Edits to **Path** or **Run #** during a scan take precedence for the next run.

```matlab
file = "data/001_FirstSweep.mat";
smplot(file)
D = smload(file);
voltage = D.setchannels.V_bg_set;
resistance = D.channels.Rxx;
```

- `smplot(file, "figure", 2000)` chooses the replay figure. For an incomplete scan, SM shows the latest outer slice containing data.
- `smload("data", 1)` finds run 1. Both helpers accept `(folder, fileNum, nThMatch)` and skip definition-only files.
- `D.channels` contains the recorded arrays. In a two-loop scan, rows follow the outer loop and columns follow the inner loop. `D.setchannels` contains the requested axes, with `_set` appended to their names. SM converts names to valid MATLAB fields and reports naming collisions.
- `D.scan` holds the definition and run status. `D.data` contains the original cell array, including `NaN` for missing readings. `D.metadata` includes the filename, comments and constants. Use `smload(file, "includeRaw", true)` to include the entire saved payload in `D.raw`.

## If a scan ends early or the plot freezes

- **Instrument timeout during acquisition.** Open the usual data file with `smload`. SM saves the readings collected so far, leaves missing readings as `NaN`, and records the reason in `D.scan.stopMessage`. The queue stops with later scans still pending.
- **Live graphics warning.** If MATLAB loses a scene node, SM pauses the affected live plot. Acquisition and stop controls remain active. After saving, SM tries to rebuild the plot once. You can reopen the MAT file with `smplot`.
- **Finish action failed.** Check `D.scan.finishError`. SM saves the readings, marks the scan incomplete and skips image and PowerPoint export. Unverified final readings are `NaN`.
- **Recovery files.** For multi-loop scans, look in the experiment's `temp/` folder next to `data/`. For example, use `smload("temp/001_FirstSweep_partial.mat")`. SM updates the file at the selected **Save Loop**, subject to the [save interval](MEASUREMENT_ENGINE_ARCHITECTURE.md#temp-saves), and removes it after the final data file is saved. A recovery file may lack the latest points. One-loop scans have no intermediate save.

[All guides](README.md) · [Instrument setup](INSTRUMENT_SETUP_GUIDE.txt)
