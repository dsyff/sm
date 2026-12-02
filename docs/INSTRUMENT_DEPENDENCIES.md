# Instrument dependencies

## MATLAB and Java

SM setup, measurement workers, and Slack notifications run with the JVM disabled.
Private Slack notifications pass the email address to `webread` as a query
parameter, including addresses with a literal plus sign. MATLAB supports
desktop tools and graphics with `-nojvm` starting in R2025a. [MATLAB startup options](https://www.mathworks.com/help/matlab/ref/matlabwindows.html)

## Setup checks

Run `smcheckdependencies` after adding the `code` folders to the MATLAB path
(normally done by `sminit`). It returns a table and prints one report:

```matlab
report = smcheckdependencies();                 % all supplied instrument classes
report(report.Status ~= "OK", :)               % missing items and manual checks
smcheckdependencies("core");                   % MATLAB and engine only
smcheckdependencies(["instrument_AndorSpectrometer", "instrument_SR860"]);
```

`sminit` automatically checks MATLAB R2024a+ and Parallel Computing Toolbox.
The current engine uses Parallel Computing Toolbox types even in its local
debug mode. VISA cleanup is skipped when Instrument Control Toolbox is not
available, so hardware-free setups do not acquire that dependency.

`smready(recipe)` checks the selected physical and virtual instrument classes
before starting the engine. A missing prerequisite produces one error with the
required installation actions. Unused instrument dependencies do not block a
recipe. `smready(rack)` checks core requirements; that rack's instruments have
already been constructed. Direct calls to `measurementEngine` or instrument
constructors bypass this setup check.

| MATLAB product/package | Required by |
| --- | --- |
| Parallel Computing Toolbox | Measurement engine, workers and queues |
| Instrument Control Toolbox | Drivers that call `visadev`, including SR830/SR860, Keithley, Keysight, Siglent, LS336 and 4GMPS |
| Data Acquisition Toolbox + NI-DAQmx hardware support package | USB6001 |
| Curve Fitting Toolbox | attoDRY autofocus/displacement fitting |
| Image Processing Toolbox | attoDRY autofocus interactive ROI selection (`drawrectangle`) |
| Selected supported C compiler, e.g. MinGW-w64 support package | Andor spectrograph `loadlibrary` |

Serial port, raw TCP/IP and HTTP clients use base MATLAB for the APIs used here.
The Thorlabs cameras use their .NET SDK, not Image Acquisition Toolbox. The
checker inspects installed products, license features, registered hardware support packages,
the selected compiler, .NET runtime and OptiCool COM registration. It neither installs software nor connects to devices, starts a
parallel pool, or activates MultiVu.

`OK` confirms only the stated software check. `MISSING` blocks setup for a
selected instrument. `CHECK` is a manual prerequisite such as driver
configuration or a network service; it does not block setup. A successful
`license('test',...)` confirms a license exists, not that a floating seat can
be checked out.

For VISA and the NI USB-6001, the checker reads MATLAB's hardware support-package
inventory with `matlabshared.supportpkg.getInstalled`. A missing NI-DAQmx
support package is reported as `MISSING` for the USB-6001. VISA instruments
use Instrument Control Toolbox and a vendor VISA runtime. A directly installed
runtime can work without a MATLAB package entry, so this check is manual.
Set the preferred implementation in the vendor utility. NI GPIB adapters
also require NI-488.2. Use `visadevlist` separately when ready to query devices.

The toolbox list was checked against the current instrument source and
`matlab.codetools.requiredFilesAndProducts`. That analyzer only reports products
installed on the auditing machine, so it is not used as the sole runtime
missing-toolbox detector. Update this checker when adding new API/toolbox calls.

## Verification

- On 2026-12-02, Windows MATLAB R2024a and R2025b completed the full dependency
  report with `-nojvm`. Both passed toy-instrument worker set/get tests and
  Slack recipient tests using simulated service responses. A local HTTP server
  received plus, percent, ampersand, and UTF-8 characters intact in the email
  query. All 14 Slack and queue regression tests passed on R2025b.

MATLAB references: [license tests](https://www.mathworks.com/help/matlab/ref/license.html),
[installed hardware support packages](https://www.mathworks.com/help/matlab/ref/matlabshared.supportpkg.getinstalled.html),
[dependency-analysis limits](https://www.mathworks.com/help/matlab/ref/matlab.codetools.requiredfilesandproducts.html),
[VISA setup](https://www.mathworks.com/help/instrument/troubleshooting-visa-interface.html),
[NI-DAQmx support](https://www.mathworks.com/hardware-support/nidaqmx.html),
[.NET environment](https://www.mathworks.com/help/matlab/ref/dotnetenv.html).
