# Instrument dependencies

Audit: 2026-11-05, Windows x64, MATLAB R2025b Update 1.

Keep vendor application libraries beside their instrument class. Load .NET
assemblies and native libraries by absolute path; add the same local directory
to the **MATLAB process** PATH for native dependencies. This also runs inside the
measurement-engine worker. Do not copy libraries into `matlabroot` or change the
machine PATH. Restart the engine worker after replacing a loaded DLL bundle.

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
the selected compiler, .NET runtime, local SDK entry files and OptiCool COM
registration. It neither installs software nor connects to devices, starts a
parallel pool, or activates MultiVu.

`OK` confirms only the stated software check. `MISSING` blocks setup for a
selected instrument. `CHECK` is a manual prerequisite such as driver
configuration or a network service; it does not block setup. A successful
`license('test',...)` confirms a license exists, not that a floating seat can
be checked out. DLL presence is not a full native dependency/load test.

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

## Runtime inventory

| Instrument | Application dependencies | Remaining installed/service requirements |
| --- | --- | --- |
| AndorSpectrometer | `@instrument_AndorSpectrometer/dlls`: SDK2 .NET wrapper, camera native DLL, ATSpectrograph native DLL, libusb and FTDI transport DLLs; local spectrograph header | Andor/Kymera device drivers, .NET Framework, Visual C++ runtime, and a MATLAB-supported C compiler for `loadlibrary` |
| K10CR1 | `@instrument_K10CR1/dlls`: selected Kinesis 1.14.60 x64 managed/native runtime, FTDI DLL and default settings XML | FTDI USB driver, .NET Framework (including WPF), Visual C++ runtime |
| OptiCool | `@instrument_OptiCool/QDInstrument.dll` | Installed/registered OptiCool MultiVu OLE server (`QD.MULTIVU.OPTICOOL.1`) on the local PC, plus .NET Framework |
| MPMS3 | Existing `@instrument_MPMS3/QDInstrument.dll` | QD remote server / MultiVu on the controller; .NET Framework. The existing driver uses remote mode. |
| CS165MU / CS165CU | Existing shared `@instrument_CS165MU/dlls` acquisition bundle; CU inherits MU | Thorlabs camera USB driver and .NET / Visual C++ runtime. See the [bundle audit](../code/instruments/@instrument_CS165MU/dlls/README.md). |
| MFLI | Existing `@instrument_MFLI/private` MATLAB API and `ziDAQ.mexw64` | Compatible LabOne Data Server reachable over the network; MATLAB MEX runtime |
| attoDRY2100 | Existing class-local MATLAB RPC client | Device/controller network service |
| USB6001 | MATLAB Data Acquisition Toolbox API | NI-DAQmx support package and compatible NI-DAQmx device driver |
| Other VISA, GPIB, serial, TCP and UDP instruments | MATLAB code in `code/instruments`; no additional hardcoded vendor-DLL installation paths found | MATLAB/toolboxes and the applicable VISA/GPIB/USB drivers or device network service |

The application bundles are local; OS runtimes, kernel device drivers, and
instrument services still require normal installation. Copying their DLLs into
a class directory does not install a device driver or configure a controller.
Vendor libraries remain subject to their vendor licenses; this local packaging
does not establish permission to redistribute them publicly.

## OptiCool and cancomm.dll

OptiCool retains its existing local connection (`Remote=false`). The address
does not turn that factory call into a remote connection. Its managed assembly
was copied from the already bundled MPMS3 library (1.0.7.15004), which includes
the OptiCool type. Its constructor creates the `QD.MULTIVU.OPTICOOL.1` OLE
object; temperature, field and setpoint methods call that server.

The assembly also imports `cancomm.dll`, but those imports belong to separate
CAN functions and a timestamp function not used by this instrument class. The
earlier blanket requirement for that DLL was incorrect and has been removed.
There is no verified guarantee of a fixed `cancomm.dll` path across OptiCool /
MultiVu installations. Its absence in the class folder does not prevent this
temperature/field API from working with a correctly installed MultiVu server.
MultiVu's own hardware/driver installation remains Quantum Design's responsibility.

Quantum Design's [current .NET interface guide](https://qdusa.com/siteDocs/appNotes/1070-210.pdf)
describes the local OLE route and permits the QDInstrument client files to live
in any directory. Switching to a remote server would be a separate connection
configuration change; this audit did not change modes or install controller software.

## Verification

- On 2026-12-02, Windows MATLAB R2024a and R2025b completed the full dependency
  report with `-nojvm`. Both passed toy-instrument worker set/get tests and
  Slack recipient tests using simulated service responses. A local HTTP server
  received plus, percent, ampersand, and UTF-8 characters intact in the email
  query. All 14 Slack and queue regression tests passed on R2025b.
- Inspected MATLAB SDK-loading paths and native imports, managed references and
  P/Invoke dependencies. Kinesis includes its transitive application DLLs and
  dynamically named FTDI transport; optional UI applications and other motor
  families are excluded.
- Fresh MATLAB R2025b loaded the real local Andor camera and spectrograph APIs,
  Kinesis assemblies/native libraries, and OptiCool managed assembly together.
  Camera and K10CR1 enumeration each returned zero devices. Kinesis installation
  under Program Files was not required. No hardware was moved or cooled.
- A two-camera native SDK fixture passed direct-driver and separate-worker
  measurement-engine tests: serial selection, port selection, geometry and
  wavelength changes, camera-specific exposure/temperature, image return,
  invalid inputs and cleanup. No initialization or selection issued a cooling
  command. These tests simulate cameras; they do not validate physical optics,
  port assignments, cooling limits, or acquisition from the user's detectors.
- MATLAB Code Analyzer reported no messages for the three changed instrument
  classes and `demos/demo.m`.
- The setup checker passed core, toy, VISA, USB6001, Andor and OptiCool cases in
  MATLAB R2025b. Simulated missing licenses and SDK files produced actionable
  errors; missing OptiCool registration stopped `smready` before pool creation.
  `sminit` still completed without a VISA license. Code Analyzer found no new
  messages in the setup code.
- On this PC, all five listed toolboxes are installed and their license tests
  passed; a C compiler and the local SDK entry files are present. The NI-DAQmx
  support package and OptiCool OLE registration are missing. VISA/runtime and
  controller connectivity remain manual checks. With no registered OLE server,
  the actual OptiCool constructor failed at OLE connection, not `cancomm.dll`.

Local verification scripts and logs are under the git-ignored
`temp/instrument_dependency_audit/`. See the [Andor usage notes](../code/instruments/@instrument_AndorSpectrometer/README.md)
and the commented worker-process commands in [the demo](../demos/demo.m).

MATLAB references: [license tests](https://www.mathworks.com/help/matlab/ref/license.html),
[installed hardware support packages](https://www.mathworks.com/help/matlab/ref/matlabshared.supportpkg.getinstalled.html),
[dependency-analysis limits](https://www.mathworks.com/help/matlab/ref/matlab.codetools.requiredfilesandproducts.html),
[VISA setup](https://www.mathworks.com/help/instrument/troubleshooting-visa-interface.html),
[NI-DAQmx support](https://www.mathworks.com/hardware-support/nidaqmx.html),
[.NET environment](https://www.mathworks.com/help/matlab/ref/dotnetenv.html).
