# K10CR1 Windows x64 runtime

Selected from the official **Thorlabs Kinesis 1.14.60 x64** package on
2026-11-05. The installer was extracted as an administrative image; Kinesis
and its device drivers were not installed on this PC.

The bundle contains DeviceManagerCLI, IntegratedStepperMotorsCLI, GenericMotorCLI,
their native DeviceManager/IntegratedStepperMotors libraries, PrivateInternal,
Tools.Common, Tools.Logging, Tools.WPF, `ftd2xx.dll` and
`ThorlabsDefaultSettings.xml`. These cover the inspected native/managed
dependency graph and the dynamically loaded FTDI transport. Keep these files
together and at matching versions.

The class loads from this folder and prepends it to the MATLAB process PATH.
Windows, .NET Framework/WPF, Visual C++ runtime and an installed FTDI USB driver
remain prerequisites. User/device-specific configuration is not fabricated.

Fresh MATLAB R2025b loaded the runtime, enumerated zero K10CR1 devices and
reached the class's expected `NoDevices` error without a Program Files Kinesis
installation. Connection, homing and movement require hardware validation.

Source: [Thorlabs Motion Control software](https://www.thorlabs.com/software-pages/Motion_Control).
Installer: `thorlabs_kinesis_setup_27990_x64.exe`.
SHA-256: `298c4cc03a6c3b4d5c174964ae9193d13baca63dab10c1595b4e9ad5d914ff05`.
Thorlabs' license applies to these files; their presence here is a local runtime
copy, not a grant of public redistribution rights.
