% Intel Mac setup for two Keithley 2450 gates on one NI GPIB-USB-HS and a software count.
% Requires macOS 12 or later, an Intel-compatible MATLAB R2024a through R2025b,
% Parallel Computing Toolbox, Instrument Control Toolbox, and a macOS VISA runtime
% supporting HiSLIP (NI-VISA or R&S VISA).
% On each 2450 select native SCPI, source voltage, and measure current.

%% NI GPIB-USB-HS connections
% Connect both 2450s to the adapter. After using the Mac installer, double-click
% gpib/start_gpib_bridge.command and leave its Terminal window open.
% In a second Terminal, check each instrument's serial number against the wiring.
%   cd "$HOME/Desktop/sm-dev-mac-k2450-gates/gpib"
%   printf '*IDN?\n' | ./ugpibd-scpi --addr 17
%   printf '*IDN?\n' | ./ugpibd-scpi --addr 18
% For a manual Homebrew install, use "brew install berg/ugpibd/ugpibd", start
% "ugpibd --backend ni-usb-hs", and use "ugpibd-scpi" from your PATH.
% The number after "hislip" is the 2450's front-panel GPIB address.
bottomGateResource = "TCPIP0::127.0.0.1::hislip17::INSTR";
topGateResource = "TCPIP0::127.0.0.1::hislip18::INSTR";
enableOutputsOnSetup = false; % true enables both outputs at their existing setpoints

gateResources = strip([bottomGateResource, topGateResource]);
if any(gateResources == "") || strcmpi(gateResources(1), gateResources(2))
    error("macGates:GateResources", ...
        "Set bottomGateResource and topGateResource to the separate VISA resources for the two Keithleys.");
end

%% Initialize sm-dev
% If copying this script outside the checkout, set repoRoot to the sm-dev folder.
repoRoot = fileparts(fileparts(mfilename("fullpath")));
if ~isfile(fullfile(repoRoot, "code", "sminit.m"))
    error("macGates:RepoRoot", "Set repoRoot to the sm-dev folder containing code/sminit.m.");
end
addpath(fullfile(repoRoot, "code"));
sminit;
smpptUpdateGlobalState("setup", false); % PowerPoint export uses Windows ActiveX.

%% Counter and gates
recipe = instrumentRackRecipe();
recipe.addInstrument("handle_counter", "instrument_counter", "counter", "counter");
recipe.addStatement("counter", "handle_counter.requireSetCheck = false;");
recipe.addChannel("counter", "count", "count");

gateNames = ["bg", "tg"];
smuNames = ["K2450_A", "K2450_B"];
setupCommands = [
    ":SOURce:VOLTage:READ:BACK OFF"
    ":SENSe:CURRent:AZERo:STATe OFF"
    ":SENSe:CURRent:AVERage:STATe OFF"
    ":SOURce:DELay 0"
    ":SENSe:CURRent:RANGe 1e-7"
    ":SOURce:VOLTage:ILIMit 1e-7"
    ":SOURce:VOLTage:RANGe 20"
    ":SENSe:CURRent:NPLCycles 1"
];
for k = 1:numel(gateNames)
    gate = gateNames(k);
    smu = smuNames(k);
    handleVar = "handle_" + smu;
    recipe.addInstrument(handleVar, "instrument_K2450", smu, gateResources(k));
    recipe.addStatement(smu, handleVar + ".requireSetCheck = false;");
    recipe.addStatement(smu, "h = " + handleVar + ".communicationHandle;");
    for command = setupCommands.'
        recipe.addStatement(smu, "writeline(h, '" + command + "');");
    end
    recipe.addChannel(smu, "V_source", "V_" + gate + "_raw", 1, 0.5, -10, 10);
    recipe.addChannel(smu, "I_measure", "I_" + gate + "_raw");
    recipe.addChannel(smu, "VI", "VI_" + gate + "_raw");

    protection = "virtual_gate_" + gate;
    recipe.addVirtualInstrument("handle_" + protection, "virtualInstrument_gate", protection, protection, ...
        voltageChannelName = "V_" + gate + "_raw", currentChannelName = "I_" + gate + "_raw", ...
        viChannelName = "VI_" + gate + "_raw", currentMin = -1.5e-9, currentMax = 1.5e-9, occurrence = 3);
    recipe.addChannel(protection, "voltage", "V_" + gate);
    recipe.addChannel(protection, "current", "I_" + gate);
    recipe.addChannel(protection, "VI", "VI_" + gate);
end

%% Open the scan and queue GUIs
smready(recipe);
if enableOutputsOnSetup
    for smu = smuNames %#ok<UNRCH> Enabled by the setup option above.
        smeval("writeline(handle_" + smu + ".communicationHandle, ':OUTPut ON');");
    end
    pause(2);
end
% Sweep count for repeated readings. Read VI_bg and VI_tg for voltage/current
% pairs, or I_bg and I_tg for current only. Set gate voltages via V_bg and V_tg.
