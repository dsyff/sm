function report = smcheckdependencies(instrumentClasses, options)
%SMCHECKDEPENDENCIES Check software prerequisites without connecting hardware.
%   smcheckdependencies                         % all supplied instruments
%   report = smcheckdependencies("core");        % MATLAB + engine only
%   report = smcheckdependencies(["instrument_SR860", "instrument_USB6001"]);
%   smcheckdependencies(classes, throwOnMissing=true, verbose=false);
% OK confirms the stated check, not hardware connectivity or a license seat.
% CHECK requires manual verification; MISSING blocks throwOnMissing mode.
arguments
    instrumentClasses string = "all"
    options.throwOnMissing (1, 1) logical = false
    options.verbose (1, 1) logical = true
end

codeDir = fileparts(mfilename("fullpath"));
if isequal(instrumentClasses, "all")
    entries = dir(fullfile(codeDir, "instruments", "**", "*.m"));
    names = erase(string({entries.name}), ".m");
    instrumentClasses = unique(names(startsWith(names, ["instrument_", "virtualInstrument_"])));
elseif isequal(instrumentClasses, "core")
    instrumentClasses = strings(0, 1);
end
instrumentClasses = unique(instrumentClasses(:));
report = table(Size=[0 4], VariableTypes=repmat("string", 1, 4), ...
    VariableNames=["Dependency", "Status", "UsedBy", "Details"]);
states = ["MISSING", "OK"];
releaseOK = ~isMATLABReleaseOlderThan("R2024a");
addCheck("MATLAB R2024a or newer", states(1 + releaseOK), "core", "Current release: " + version("-release"));

% Read source, not constructors. Include the CU camera's shared MU implementation.
sourceClasses = instrumentClasses;
if any(sourceClasses == "instrument_CS165CU")
    sourceClasses = unique([sourceClasses; "instrument_CS165MU"]);
end
sourceText = strings(size(sourceClasses));
classPaths = strings(size(sourceClasses));
for k = 1:numel(sourceClasses)
    classPaths(k) = string(which(sourceClasses(k)));
    if strlength(classPaths(k)) == 0
        addCheck(sourceClasses(k), "MISSING", sourceClasses(k), "Add the instrument class folder's parent to the MATLAB path.");
    elseif endsWith(classPaths(k), ".m")
        sourceText(k) = regexprep(string(fileread(classPaths(k))), '(?m)%[^\r\n]*', '');
    else
        addCheck(sourceClasses(k) + " source", "CHECK", sourceClasses(k), "Source unavailable; additional toolbox requirements cannot be inspected.");
    end
end
visaUsers = sourceClasses(contains(sourceText, "visadev("));
daqUsers = sourceClasses == "instrument_USB6001";
autofocusUsers = sourceClasses == "virtualInstrument_attodryAutofocus";
dotnetUsers = sourceClasses(contains(sourceText, "NET.addAssembly("));

products = ver;
productNames = string({products.Name});
toolboxes = ["Parallel Computing Toolbox", "Distrib_Computing_Toolbox", "parpool"; ...
    "Instrument Control Toolbox", "Instr_Control_Toolbox", "visadev"; ...
    "Data Acquisition Toolbox", "Data_Acq_Toolbox", "daq"; ...
    "Curve Fitting Toolbox", "Curve_Fitting_Toolbox", "fit"; ...
    "Image Processing Toolbox", "Image_Toolbox", "drawrectangle"];
users = {"core", visaUsers, sourceClasses(daqUsers), sourceClasses(autofocusUsers), sourceClasses(autofocusUsers)};
for k = 1:size(toolboxes, 1)
    if isempty(users{k}), continue; end
    installed = any(productNames == toolboxes(k, 1)) && ~isempty(which(toolboxes(k, 3)));
    licensed = logical(license('test', toolboxes(k, 2)));
    detail = "Installed=" + string(installed) + "; license exists=" + string(licensed) + ".";
    if ~installed || ~licensed
        detail = detail + " Install/enable " + toolboxes(k, 1) + " using the MATLAB installer/Add-Ons and your MathWorks license.";
    end
    addCheck(toolboxes(k, 1), states(1 + (installed && licensed)), join(users{k}, ", "), detail);
end

if ~isempty(visaUsers) || any(daqUsers)
    packages = matlabshared.supportpkg.getInstalled();
    packageNames = strings(numel(packages), 1);
    packageProducts = strings(numel(packages), 1);
    for k = 1:numel(packages)
        packageNames(k) = packages(k).Name;
        packageProducts(k) = packages(k).BaseProduct;
    end
    if ~isempty(visaUsers)
        visaPackages = packageNames(contains(packageNames, "VISA", IgnoreCase=true));
        detail = "Installed VISA support packages: " + join(visaPackages, ", ") + ". ";
        if isempty(visaPackages), detail = "No VISA support package registered. "; end
        detail = detail + "A supported vendor VISA runtime may also be installed directly. Verify the preferred implementation in NI MAX/Keysight Connection Expert/R&S VISA; hardware was not queried.";
        addCheck("VISA vendor runtime", "CHECK", join(visaUsers, ", "), detail);
        addCheck("GPIB adapter driver", "CHECK", "VISA-GPIB connections", ...
            "For an NI GPIB adapter, install compatible NI-488.2 separately; it is not supplied as a MATLAB support package. Other adapters need their vendor driver.");
    end
    if any(daqUsers)
        niPackage = contains(packageNames, "NI-DAQmx", IgnoreCase=true) & ...
            contains(packageProducts + " " + packageNames, "Data Acquisition Toolbox", IgnoreCase=true);
        detail = "Install Data Acquisition Toolbox Support Package for National Instruments NI-DAQmx Devices in Add-Ons > Get Hardware Support Packages.";
        if any(niPackage), detail = join(packageNames(niPackage), ", "); end
        addCheck("NI-DAQmx support package", states(1 + any(niPackage)), "instrument_USB6001", detail);
        addCheck("NI-DAQmx driver", "CHECK", "instrument_USB6001", ...
            "Verify the installed NI-DAQmx driver is compatible with this MATLAB release and USB6001; no DAQ session was opened.");
    end
end

nativeUsers = unique([dotnetUsers; sourceClasses(sourceClasses == "instrument_MFLI" | daqUsers)]);
windowsOK = ispc && string(computer("arch")) == "win64";
if ~isempty(nativeUsers)
    addCheck("Windows x64", states(1 + windowsOK), join(nativeUsers, ", "), ...
        "The supplied SDK/DAQ/MEX runtimes target Windows x64. Current platform: " + computer("arch"));
end
netOK = false;
if ~isempty(dotnetUsers)
    if windowsOK
        netEnvironment = dotnetenv;
        netOK = NET.isNETSupported && string(netEnvironment.Runtime) == "framework";
    end
    addCheck(".NET Framework", states(1 + netOK), join(dotnetUsers, ", "), ...
        "Requires the Windows .NET Framework runtime. If MATLAB is set to core, restart MATLAB and select dotnetenv('framework') before loading SDKs.");
end
if any(sourceClasses == "instrument_AndorSpectrometer")
    compiler = mex.getCompilerConfigurations('C', 'Selected');
    detail = "Configure a supported C compiler with mex -setup C (e.g. the MATLAB MinGW-w64 support package).";
    if ~isempty(compiler), detail = join(string({compiler.Name}), ", "); end
    addCheck("Selected C compiler", states(1 + ~isempty(compiler)), "instrument_AndorSpectrometer", detail);
end

% Required entry files and the selected local runtime bundles, not OS drivers.
for k = 1:numel(sourceClasses)
    if strlength(classPaths(k)) == 0, continue; end
    instDir = fileparts(classPaths(k));
    files = strings(0, 1);
    switch sourceClasses(k)
        case "instrument_AndorSpectrometer"
            files = ["atspectrograph.h", "dlls/ATMCD64CS.dll", "dlls/atmcd64d.dll", ...
                "dlls/atspectrograph.dll", "dlls/libusb0.dll", "dlls/ftd2xx.dll"];
        case {"instrument_OptiCool", "instrument_MPMS3"}
            files = "QDInstrument.dll";
        case "instrument_K10CR1"
            files = "dlls/" + ["Thorlabs.MotionControl.DeviceManagerCLI.dll", ...
                "Thorlabs.MotionControl.IntegratedStepperMotorsCLI.dll", "Thorlabs.MotionControl.GenericMotorCLI.dll", ...
                "Thorlabs.MotionControl.DeviceManager.dll", "Thorlabs.MotionControl.IntegratedStepperMotors.dll", ...
                "Thorlabs.MotionControl.PrivateInternal.dll", "Thorlabs.MotionControl.Tools.Common.dll", ...
                "Thorlabs.MotionControl.Tools.Logging.dll", "Thorlabs.MotionControl.Tools.WPF.dll", ...
                "ftd2xx.dll", "ThorlabsDefaultSettings.xml"];
        case "instrument_CS165MU"
            files = "dlls/" + ["Thorlabs.TSI.TLCamera.dll", "Thorlabs.TSI.TLCameraInterfaces.dll", ...
                "Thorlabs.TSI.ImageDataInterfaces.dll", "Thorlabs.TSI.ColorInterfaces.dll", ...
                "Thorlabs.TSI.PolarizationInterfaces.dll", "thorlabs_tsi_camera_sdk.dll", ...
                "thorlabs_tsi_camera_sdk1_cli.dll", "thorlabs_tsi_core_cli.dll", "thorlabs_tsi_zelux_camera_device.dll"];
        case "instrument_MFLI"
            files = ["private/ziDAQ.mexw64", "private/ziCreateAPISession.m"];
    end
    if ~isempty(files)
        missingFiles = files(~isfile(fullfile(instDir, files)));
        detail = "Entry files present in " + instDir + "; binary loading and device connectivity are not tested.";
        if ~isempty(missingFiles), detail = "Restore matching vendor files in " + instDir + ": " + join(missingFiles, ", "); end
        addCheck(sourceClasses(k) + " SDK files", states(1 + isempty(missingFiles)), sourceClasses(k), detail);
    end
end

if any(sourceClasses == "instrument_OptiCool")
    comRegistered = netOK && ~isempty(System.Type.GetTypeFromProgID("QD.MULTIVU.OPTICOOL.1", false));
    detail = "QD.MULTIVU.OPTICOOL.1 is registered; the server was not launched or contacted. Run OptiCool MultiVu before connecting.";
    if ~comRegistered
        detail = "Install/register OptiCool MultiVu on this PC and use .NET Framework. The current local temperature/field API uses OLE, not cancomm.dll.";
    end
    addCheck("OptiCool MultiVu OLE server", states(1 + comRegistered), "instrument_OptiCool", detail);
end
for serviceClass = ["instrument_MPMS3", "instrument_MFLI", "instrument_attoDRY2100", "instrument_Montana1", "instrument_Montana2", "instrument_fournine"]
    if any(sourceClasses == serviceClass)
        addCheck(serviceClass + " service", "CHECK", serviceClass, ...
            "Verify the instrument/controller service is running and reachable at the configured address. This check does not contact it.");
    end
end
usbUsers = intersect(sourceClasses, ["instrument_AndorSpectrometer", "instrument_CS165MU", "instrument_K10CR1"]);
if ~isempty(usbUsers)
    addCheck("Vendor USB and Visual C++ runtimes", "CHECK", join(usbUsers, ", "), ...
        "Use the matching vendor driver installer and Visual C++ redistributable; copied SDK DLLs do not install kernel USB drivers.");
end

missing = report.Status == "MISSING";
if options.verbose
    fprintf("SM software dependencies: %d OK, %d missing, %d manual checks.\n", ...
        nnz(report.Status == "OK"), nnz(missing), nnz(report.Status == "CHECK"));
    for k = 1:height(report)
        fprintf("[%s] %s: %s\n", report.Status(k), report.Dependency(k), report.Details(k));
    end
end
if options.throwOnMissing && any(missing)
    error("smcheckdependencies:MissingDependencies", "Missing software prerequisites:\n%s\nRun smcheckdependencies for the full report.", ...
        join(report.Dependency(missing) + ": " + report.Details(missing), newline));
end

    function addCheck(dependency, status, usedBy, details)
        report(end + 1, :) = {dependency, status, usedBy, details};
    end
end
