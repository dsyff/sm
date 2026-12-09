# Andor Windows x64 application runtime

| File | Source on this PC |
| --- | --- |
| `ATMCD64CS.dll` | MATLAB R2024a root; SDK2 .NET wrapper, 2.104.30065.0 |
| `atmcd64d.dll` | MATLAB R2024a root; SDK2 native camera library, 2.104.30065.0 |
| `atspectrograph.dll` | MATLAB R2024a `ATSpectrograph/x64`; 2.104.30065.0 |
| `libusb0.dll` | MATLAB R2024a `Device Driver/USB/amd64` |
| `ftd2xx.dll` | Windows System32; x64 FTDI runtime 3.02.14 |

Copied without modifying the source installation. The loader uses this folder
and its process-local PATH; it does not rely on the MATLAB release directory.
Keep the SDK wrapper and native libraries at matching versions. Native library
names are retained because the managed wrapper imports them by name.

This bundle targets the USB SDK2 cameras and Kymera used by this class. Legacy
PCI/GPIB interfaces, other transport DLLs, export codecs and model-specific
firmware/configuration were not bundled. If the actual camera initialization
requires additional vendor files, obtain its matching SDK/driver package.
Windows/.NET/Visual C++ runtimes and installed USB drivers remain prerequisites.
Restart MATLAB's engine worker after replacing a loaded runtime.

Real-library loading/enumeration passed under MATLAB R2025b Update 1; zero
cameras were connected. See the [dependency audit](../../../../docs/INSTRUMENT_DEPENDENCIES.md)
for the physical-hardware validation boundary.
