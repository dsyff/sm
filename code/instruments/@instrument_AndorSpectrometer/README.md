# Andor camera and Kymera spectrograph

This class uses **SDK2** for cameras and **ATSpectrograph** for the Kymera. The
camera API is a .NET wrapper over a native DLL; the spectrograph API uses MATLAB
`loadlibrary`. Both application runtimes are in [dlls](dlls/README.md).

## Selecting cameras and output ports

The constructor enumerates and initializes connected SDK2 cameras. With one
camera it selects that camera; with multiple cameras supply an SDK serial:

```matlab
recipe.addInstrument("handle_AndorSpectrometer", "instrument_AndorSpectrometer", ...
    "AndorSpectrometer", "AndorSpectrometer", cameraSerialNumber=32294);
recipe.addChannel("AndorSpectrometer", "camera_serial", "CCD_camera_serial");
recipe.addChannel("AndorSpectrometer", "camera_output_port", "CCD_output_port");
```

The user's labels are InGaAs CCD-32294 and Newton CCD-29398. Verify that the
enumerated SDK serials match those labels. `availableCameras` lists the SDK
serial numbers and head-model names. Use one AndorSpectrometer instance for
the shared spectrograph and its cameras. Rebuild the instrument after plugging
or unplugging a camera; enumeration occurs at construction.

| Channel | Demo name | Meaning |
| --- | --- | --- |
| `camera_serial` | `CCD_camera_serial` | Read/select SDK camera by serial number |
| `camera_output_port` | `CCD_output_port` | Kymera output mirror: 0 = direct, 1 = side |
| `temperature_C` | `CCD_T_C` | Set selected camera target and enable cooling; read measured temperature |
| `exposure_time` | `exposure` | Selected camera exposure, seconds |

Camera and port selectors are independent. Set both according to the physical
connections before acquiring. The Kymera does not identify which camera is
mounted on each output. Changing camera refreshes dimensions, pixel pitch, ADC
depth and wavelength calibration, clears cached spectra, and resets
`pixel_index` to 1. Exposure and the commanded temperature remain specific to
each camera. Camera selection is rejected while an acquisition is running.

## Properties and function calls in multi-process mode

Dimensions and identity are read-only public **properties**, not extra scan
channels. For example, after `smready(recipe)`:

```matlab
smget("AndorSpectrometer", "xPixels")
smget("AndorSpectrometer", "cameraName")
smget("AndorSpectrometer", "cameraSerialNumber")
smget("AndorSpectrometer", "availableCameras")
smeval("handle_AndorSpectrometer.cameraInfo();") % one printed report
global engine
info = engine.evalOnEngine("handle_AndorSpectrometer.cameraInfo()"); % MATLAB struct
```

`cameraInfo()` is a **method**. It combines identity, available cameras,
dimensions, pixel size, bit depth, exposure, measured temperature, last commanded
target, cooler status, SDK temperature range, output port and applied readout
settings. Readout indices/modes describe settings applied by this driver;
unrelated direct SDK changes are not tracked. Unsupported speed/gain settings
are NaN. `smeval` with an output returns display text; use `evalOnEngine` when
you need a struct. [demos/demo.m](../../../demos/demo.m) contains the full list
of commented commands, including grating information and full-image capture.

## Cooling

Construction and selection do not set temperature or enable/disable cooling.
Choose the target explicitly through `temperature_C`; setpoints are rounded to
integer degrees and checked against `GetTemperatureRange`. A NaN commanded
target means this object has not commanded a target for that camera. The usual
channel set-check waits for measured temperature when `requireSetCheck=true`.
For long cooldowns, increase the public `setTimeout` property before setting
the temperature; the inherited default is one minute.

There is no common air-cooled "base temperature" for these cameras. Current
Andor family specifications list approximately **-70 C for iDus InGaAs** and
**-80 C for Newton CCD** under their specified conditions; detector variant,
ambient temperature and cooling setup matter. These are achievable limits,
not automatic default targets. SDK limits can include liquid-cooled operation
and must not be treated as achievable air-cooled temperatures. Confirm the
individual camera's performance sheet before selecting its target.

Sources: [iDus InGaAs specifications](https://andor.oxinst.com/assets/uploads/products/andor/documents/andor-idus-ingaas-1.7-specifications.pdf),
[Newton CCD specifications](https://andor.oxinst.com/downloads/uploads/Andor_Newton_CCD_Specifications.pdf),
[SDK2 manual](https://andor.oxinst.com/downloads/uploads/Andor_Software_Development_Kit_2.pdf).
