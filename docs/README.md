# SM guides

New to SM? [Run a five-point scan without hardware](../README.md#run-a-first-scan-without-hardware), then [open the saved data](SCANS.md#find-and-reopen-a-measurement).

## Set up and run an experiment

| Task | Guide |
| --- | --- |
| Connect a rack, name channels or update an older script | [Instrument setup](INSTRUMENT_SETUP_GUIDE.txt) |
| Check MATLAB, toolboxes and drivers | [Dependencies](INSTRUMENT_DEPENDENCIES.md#setup-checks) |
| Choose channels, run the queue, stop a scan or load results | [Scans and saved data](SCANS.md) |
| Sweep a custom list of values | [Array sweeps](ARBITRARY_ARRAY_SWEEPS.md) |
| Send results from the queue | [Slack notifications](SLACK_NOTIFICATIONS.md) |

## Find your instrument

- [Lake Shore 336 and the C-Mag He-3 insert](LS336_CMAG_HE3.md)
- [Keithley gates on an Intel Mac](../demos/demo_mac_k2450_gates.m)
- [Electronic breakout box and eight-contact scans](BREAKOUT_BOX.md)
- [Montana strain controller and warmup](STRAIN_CONTROLLER_CONTROL_FLOW.md)
- [SDG2042X waveform generators](SDG2042X_WAVEFORM_GENERATORS.md)
- [Andor spectrometers and cameras](../code/instruments/@instrument_AndorSpectrometer/README.md)
- [ANC300 capacitance diagnostics](ANC300_CAPACITANCE_DIAGNOSTICS.md)
- [attoDRY autofocus and autoshift](ATTODRY_AUTOFOCUS_AUTOSHIFT_DESIGN.md)

## Work on SM

Keep device commands and verification in [physical drivers](INSTRUMENT_CREATION_GUIDE.txt). Use [virtual instruments](VIRTUAL_INSTRUMENT_CREATION_GUIDE.txt) for coordinated actions, protection and derived controls. See the [coding guidelines](general_coding_guidelines.md) and [instrument review checklist](INSTRUMENT_CODE_REVIEW_CHECKLIST.md).

For implementation details, see the [measurement engine](MEASUREMENT_ENGINE_ARCHITECTURE.md), [scan editor and file format](SMBRIDGE_GUI_ARCHITECTURE.txt) and [queue design](QUEUE_GUI_DESIGN.md).
