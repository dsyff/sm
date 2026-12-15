global smscan smaux smdata bridge; %#ok<NUSED>
%#ok<*GVMIS,*UNRCH>


%% initialize
path(pathdef);
username = string(getenv("USERNAME"));
sm_main_path = fullfile("C:\Users", username, "Desktop", "sm-main");
sm_dev_path = fullfile("C:\Users", username, "Desktop", "sm-dev");

if exist(sm_dev_path, "dir")
    codePath = fullfile(sm_dev_path, "code");
    addpath(codePath);
    fprintf("Added sm-dev code folder to path: %s\n", codePath);
elseif exist(sm_main_path, "dir")
    codePath = fullfile(sm_main_path, "code");
    addpath(codePath);
    fprintf("Added sm-main code folder to path: %s\n", codePath);
else
    error("demo:MissingCodePath", "Neither sm-dev nor sm-main directories were found on the Desktop.");
end
sminit; % shared setup script keeps demo logic concise


%% instrument addresses
Montana1_IP = "136.167.55.127";
Montana2_IP = "136.167.55.165";
OptiCool_IP = "127.0.0.1";
FourNine_Host = "127.0.0.1";
FourNine_Port = 5050;
MPMS3_IP = "136.167.49.54";
MPMS3_Port = uint16(11000);
LS336_GPIB = 27;
GMPS4_GPIB = 15;
TM620_COM = "COM3";
BreakoutBox4x8_COM = "COM3";

K33512B_GPIB = 29;

SR860_1_GPIB = 7; % use same GPIB as SR830_1
SR830_1_GPIB = SR860_1_GPIB; %sd
SR860_2_GPIB = 8; % use same GPIB as SR830_2
SR830_2_GPIB = SR860_2_GPIB; %vxx1
SR860_3_GPIB = 9; % use same GPIB as SR830_3
SR830_3_GPIB = SR860_3_GPIB; %vxx2
SR860_4_GPIB = 10; % use same GPIB as SR830_4
SR830_4_GPIB = SR860_4_GPIB; %vxx3
SR860_5_GPIB = 11; % use same GPIB as SR830_5
SR830_5_GPIB = SR860_5_GPIB; %vxx4
SR860_6_GPIB = 12; % use same GPIB as SR830_6
SR830_6_GPIB = SR860_6_GPIB; %vxx5

K2450_A_GPIB = 17; %vbg/strain cell outer
K2450_B_GPIB = 18; %vtg/strain cell inner
K2450_C_GPIB = 19; %vtg

% Do not use a Keithley 2450 in 2400 emulation mode. The emulation is bugged
K2400_A_GPIB = 23; %vbg
K2400_B_GPIB = 24; %vtg
K2400_C_GPIB = 25; %vtg

K6220_GPIB = 13;  % example bus address (factory 12)
K2182A_GPIB = 14; % example bus address (factory 7)

HP34401A_A_GPIB = 20; %dmm A
HP34401A_B_GPIB = 21; %dmm B

K10CR1_Serial = ""; % Leave blank to use the first detected device

% Thorlabs CS165 cameras (TLCamera SDK)
CS165MU_Serial = ""; % Leave blank to use the first detected camera
CS165CU_Serial = ""; % Leave blank to use the first detected camera

attoDRY2100_Address = "192.168.1.1";
ANC300_Serial = "COM6";

% ST3215-HS bus servos via Waveshare Bus Servo Adapter (A)
% ids = instrument_ST3215HS.pingAllServoIds("COM4");
ST3215HS_Serial = "COM4";
% Attodry autofocus optics: 3 sets (camera BS + LED BS; red block + red ND; green block + green ND)
ST3215HS_BS_Serial = "COM4";       % camera BS (servo 1), LED BS (servo 2)
ST3215HS_red_Serial = "COM4";     % red block (servo 1), red ND (servo 2)
ST3215HS_green_Serial = "COM4";   % green block (servo 1), green ND (servo 2)

% WS2811 color LED controller (Pico 2 USB CDC)
colorLED_Serial = "COM5";
USB6001_Device = "dev1";
USB6001_numAIChannels = 1;
USB6001_accumulations = 1;
USB6001_samplingRate_Hz = 2E4;

E4980AL_GPIB = 6; %E4980AL LCR meter for strain controller
BK889B_Serial = "COM3";

MFLI_Address = "dev30037";
servoPot1k_1_Serial = "COM3";
servoPot1k_1_BridgeId = ""; % ESP32 board ID when using the USB servo bridge.
servoPot1k_2_Serial = "COM6";
servoPot1k_2_BridgeId = "";
SDG2042X_mixed_Address = "USB0::0xF4EC::0xEE38::0123456789::0::INSTR";
SDG2042X_pure_Address = "USB0::0xF4EC::0x1102::SDG2XCAD4R3406::0::INSTR";
SDG2042X_mixed_TARB_Address = SDG2042X_mixed_Address;


%% GPIB Adaptor Indices - change these to match your setup
% use visadevlist() to find out gpib addresses
adaptorIndex = 0;        % Standard instruments
adaptorIndex_strain = 2; % Strain controller instruments
adaptorIndex_FG = 1;     % Keysight waveform generator


%% instrument usage flags
counter_Use = 0;
clock_Use = 0;

strainController_Use = 0;
strain_cryostat = "Montana2"; % Montana2, OptiCool, FourNine
strain_cellNumbers = struct("Montana2", 3, "OptiCool", 1, "FourNine", 3); % Cell 3 is Razorbill CS130 #0509.
%strain_outerCurrentLimit = 1.6e-7; % A, K2450_A :SOURce:VOLTage:ILIMit
strain_outerCurrentLimit = 3.2e-7; % A, K2450_A :SOURce:VOLTage:ILIMit
%strain_innerCurrentLimit = 1e-7; % A, K2450_B :SOURce:VOLTage:ILIMit
strain_innerCurrentLimit = 2e-7; % A, K2450_B :SOURce:VOLTage:ILIMit
strain_useConservativeVoltageBounds = true; % true: existing 90% bounds; false: full 100% bounds

Montana1_Use = 0;
Montana2_Use = 0;
OptiCool_Use = 0;
FourNine_Use = 0;
MPMS3_Use = 0;
LS336_Use = 0;
LS336_CMagHe3 = false; % Only for the insert with sample A and sorption D sharing Output 1
virtual_LS336He3_Use = LS336_CMagHe3;
GMPS4_Use = 0;
TM620_Use = 0;
BreakoutBox4x8_Use = 0;
attoDRY2100_Use = 0;
ANC300_Use = 0; % nano positioner for attoDRY2100

K33512B_Use = 0;
K33512B_keyword = "FG";

SR860_1_Use = 0;
SR860_1_keyword = "Ixx";
SR830_1_Use = 0;
SR830_1_keyword = "Ixx";

SR860_2_Use = 0;
SR860_2_keyword = "Vxx1";
SR830_2_Use = 0;
SR830_2_keyword = "Vxx1";

SR860_3_Use = 0;
SR860_3_keyword = "Vxx2";
SR830_3_Use = 0;
SR830_3_keyword = "Vxx2";

SR860_4_Use = 0;
SR860_4_keyword = "Vxx3";
SR830_4_Use = 0;
SR830_4_keyword = "Vxx3";

SR860_5_Use = 0;
SR860_5_keyword = "Vxx4";
SR830_5_Use = 0;
SR830_5_keyword = "Vxx4";

SR860_6_Use = 0;
SR860_6_keyword = "Vxx5";
SR830_6_Use = 0;
SR830_6_keyword = "Vxx5";

K2450_A_Use = 0;
K2450_A_keyword = "bg";
K2450_B_Use = 0;
K2450_B_keyword = "tg";
K2450_C_Use = 0;
K2450_C_keyword = "tg";

K2400_A_Use = 0;
K2400_A_keyword = "bg";
K2400_B_Use = 0;
K2400_B_keyword = "tg";
K2400_C_Use = 0;
K2400_C_keyword = "tg";

K6220_Use = 0;
K2182A_Use = 0;

HP34401A_A_Use = 0;
HP34401A_B_Use = 0;

K10CR1_Use = 0;
CS165MU_Use = 0;
CS165CU_Use = 0;
Andor_Use = 0;
ST3215HS_Use = 0;
ST3215HS_BS_Use = 0;
ST3215HS_red_Use = 0;
ST3215HS_green_Use = 0;
colorLED_Use = 0;
USB6001_Use = 0;
virtual_attodryAutofocus_Use = 0;

E4980AL_Use = 0;
BK889B_Use = 0;

MFLI_Use = 0;
servoPot1k_1_Use = 0;
servoPot1k_2_Use = 0;
SDG2042X_mixed_Use = 0;
SDG2042X_pure_Use = 0;
SDG2042X_mixed_TARB_Use = 0;
groundDuringMixedUpload = true; % Protects mixed AND pure updates; requires both pots.
mixedUploadSettleSeconds = 5;
mixedFundamentalHz = 1;
mixedCSVFile = ""; % Optional CSV path; loaded on the client after setup.
n_tones = 10; % Scalar tone slots: 1-72 for DDS, 1-25 for TARB.
if ~isnumeric(n_tones) || ~isscalar(n_tones) || ~isfinite(n_tones) || n_tones ~= fix(n_tones) || n_tones < 1 || n_tones > 72
    error("n_tones must be an integer from 1 to 72.");
end
if SDG2042X_mixed_TARB_Use && n_tones > 25
    error("The TARB driver supports at most 25 tones.");
end

virtual_del_V_Use = 0;

virtual_nonlinear_T_Use = 0;

virtual_array_Use = 0;
virtual_array_channel = "V_bg"; % Any registered scalar set channel, including pure_f_2.
virtual_array_values = [0, 0.1, 0.3, 0.2]; % Arbitrary order; sweep array_index = 1:4.

virtual_nE_Use = 0;
virtual_nE_V_bg_limits = [-6, 6];
virtual_nE_V_tg_limits = [-6, 6];

% Protected gate current limits can be set here before smready, or changed later with:
% smset("virtual_gate_bg", "currentMin", -1.5E-9); smset("virtual_gate_bg", "currentMax", 1.5E-9);
% smset("virtual_gate_bg", "occurrence", 3); % integer >= 2; default 3; requires increasing |SET voltage|
% Use "virtual_gate_tg" in the same commands for the top gate.
virtual_gate_bg_Use = 0;
virtual_gate_bg_currentMin = -1.5E-9;
virtual_gate_bg_currentMax = 1.5E-9;
virtual_gate_bg_occurrence = 3;
virtual_gate_tg_Use = 0;
virtual_gate_tg_currentMin = -1.5E-9;
virtual_gate_tg_currentMax = 1.5E-9;
virtual_gate_tg_occurrence = 3;

virtual_hysteresis_V_bg_Use = 0;
virtual_hysteresis_V_bg_points = [-5, 5];
virtual_hysteresis_V_tg_Use = 0;
virtual_hysteresis_V_tg_points = [-5, 5];

virtual_hysteresis_n_Use = 0;
virtual_hysteresis_E_Use = 0;

virtual_hysteresis_B_Use = 0;
virtual_hysteresis_B_points = [-1, 1];

%% Create instrumentRackRecipe
recipe = instrumentRackRecipe();
recipe.slack_notification_account_email = ""; % One email or a string array of emails; empty uses the group channel.

% Recipe calling syntax (quick reference):
% recipe.addInstrument("handleVar", "instrument_ClassName", "friendlyName", constructorArgs..., nameValueArgs...);
% recipe.addVirtualInstrument("handleVar", "virtualInstrument_ClassName", "friendlyName", constructorArgs..., nameValueArgs...);
% recipe.addStatement("instrumentFriendlyName", "worker-side MATLAB code string");
% recipe.addChannel("instrumentFriendlyName", "channel", "channelFriendlyName", rampRate, rampThreshold, softwareMin, softwareMax);
% After smready: smget("instrumentName", "propertyName") reads a public/read-only property;
% smset("instrumentName", "propertyName", value) writes a public settable property.

if CS165MU_Use && CS165CU_Use
    error("demo:MultipleCS165Cameras", "Enable only one CS165 camera because both use the shared cam_* aliases.");
end

AF_cameraInstrumentFriendlyName = "";
AF_cameraColorChannelName = "";

%% create instruments
if counter_Use
    recipe.addInstrument("handle_counter", "instrument_counter", "counter", "counter");
    recipe.addStatement("counter", "handle_counter.requireSetCheck = false;");
    recipe.addChannel("counter", "count", "count");
end

if clock_Use
    recipe.addInstrument("handle_clock", "instrument_clock", "clock", "clock");
    recipe.addStatement("clock", "handle_clock.requireSetCheck = true;");
    recipe.addChannel("clock", "timeStamp", "time");
end

if strainController_Use
    if ~isfield(strain_cellNumbers, strain_cryostat)
        error("demo:InvalidStrainCryostat", "Unknown strain_cryostat '%s'. Choose one of %s.", ...
            strain_cryostat, strjoin(string(fieldnames(strain_cellNumbers)), ", "));
    end

    recipe.addInstrument("handle_strainController", "instrument_strainController", "strain", "strainController_1", ...
        address_E4980AL = gpibAddress(E4980AL_GPIB, adaptorIndex_strain), ...
        address_K2450_A = gpibAddress(K2450_A_GPIB, adaptorIndex_strain), ...
        address_K2450_B = gpibAddress(K2450_B_GPIB, adaptorIndex_strain), ...
        address_Montana2 = Montana2_IP, ...
        address_OptiCool = OptiCool_IP, ...
        address_FourNine = FourNine_Host, ...
        port_FourNine = FourNine_Port, ...
        cryostat = strain_cryostat, ...
        strainCellNumber = strain_cellNumbers.(strain_cryostat), ...
        outerCurrentLimit = strain_outerCurrentLimit, ...
        innerCurrentLimit = strain_innerCurrentLimit, ...
        useConservativeVoltageBounds = strain_useConservativeVoltageBounds, ...
        numWorkersRequested = 1);
    recipe.addStatement("strain", "handle_strainController.requireSetCheck = true;");

    % Strain controller constructor restores tareData from logs (or tares if missing).
    % Warm up, then pump down when Montana is Ready (3 purges, no bake): smstrainwarmup();

    recipe.addChannel("strain", "del_d", "del_d", [], [], -5E-5, 5E-5);
    recipe.addChannel("strain", "T", "T");
    recipe.addChannel("strain", "Cp", "Cp");
    recipe.addChannel("strain", "Q", "Q");
    recipe.addChannel("strain", "C", "C");
    recipe.addChannel("strain", "d", "d");
    recipe.addChannel("strain", "V_str_o", "V_str_o");
    recipe.addChannel("strain", "V_str_i", "V_str_i");
    recipe.addChannel("strain", "I_str_o", "I_str_o");
    recipe.addChannel("strain", "I_str_i", "I_str_i");
    recipe.addChannel("strain", "activeControl", "activeControl");

    % use instrument_strainController.plotLastSession() to view last
    % active control session

end

if Montana1_Use
    recipe.addInstrument("handle_Montana1", "instrument_Montana1", "Montana1", Montana1_IP);
    recipe.addStatement("Montana1", "handle_Montana1.requireSetCheck = true;");
    recipe.addChannel("Montana1", "T", "T");
end

if Montana2_Use && ~strainController_Use
    recipe.addInstrument("handle_Montana2", "instrument_Montana2", "Montana2", Montana2_IP);
    recipe.addStatement("Montana2", "handle_Montana2.requireSetCheck = true;");
    recipe.addChannel("Montana2", "T", "T");
end

if OptiCool_Use
    recipe.addInstrument("handle_OptiCool", "instrument_OptiCool", "OptiCool", OptiCool_IP);
    recipe.addStatement("OptiCool", "handle_OptiCool.requireSetCheck = true;");
    if ~strainController_Use
        recipe.addChannel("OptiCool", "T", "T");
    end
    recipe.addChannel("OptiCool", "B", "B");
end

if FourNine_Use && ~strainController_Use
    recipe.addInstrument("handle_FourNine", "instrument_fournine", "FourNine", FourNine_Host, FourNine_Port);
    recipe.addStatement("FourNine", "handle_FourNine.requireSetCheck = true;");
    recipe.addChannel("FourNine", "T", "T");
end

if MPMS3_Use
    recipe.addInstrument("handle_MPMS3", "instrument_MPMS3", "MPMS3", MPMS3_IP, MPMS3_Port);
    recipe.addStatement("MPMS3", "handle_MPMS3.requireSetCheck = true;");
    recipe.addChannel("MPMS3", "T", "T");
    recipe.addChannel("MPMS3", "B", "B");
    recipe.addChannel("MPMS3", "temperature_rate", "T_rate");
    recipe.addChannel("MPMS3", "field_rate", "B_rate");
end

if LS336_Use
    recipe.addInstrument("handle_LS336", "instrument_LS336", "LS336", gpibAddress(LS336_GPIB, adaptorIndex), ...
        cMagHe3 = LS336_CMagHe3);
    recipe.addStatement("LS336", "handle_LS336.requireSetCheck = true;");
    recipe.addChannel("LS336", "T_A", "T", [], [], 0, 350);
    recipe.addChannel("LS336", "T_B", "T_VTI", [], [], 0, 350);
    recipe.addChannel("LS336", "T_C", "T_CON", [], [], 0, 350); % Read-only on the He-3 insert
    recipe.addChannel("LS336", "T_D", "T_SORP", [], [], 0, 350);
    % He-3 uses Zone on A (sample) or closed-loop PID on D (pump). Confirm the cable at startup.
    % After rewiring, check the cable and update the choice
    % with smset("LS336", "confirmedHeater", "sample") or smset("LS336", "confirmedHeater", "pump").
    % To cool down: smeval("handle_LS336.cooldown()");      % SETP 1 and 2 -> 0 K
    % Standard insert only: smeval("handle_LS336.warmup()"); % Disabled on the C-Mag He-3 insert
end

if GMPS4_Use
    recipe.addInstrument("handle_4GMPS", "instrument_4GMPS", "4GMPS", gpibAddress(GMPS4_GPIB, adaptorIndex));
    recipe.addStatement("4GMPS", "handle_4GMPS.requireSetCheck = true;");
    recipe.addStatement("4GMPS", "handle_4GMPS.setSetTolerances(""B"", 1E-2);");
    recipe.addChannel("4GMPS", "B", "B", [], [], -9, 9);
end

if TM620_Use
    recipe.addInstrument("handle_TM620", "instrument_TM620", "TM620", TM620_COM);
    recipe.addStatement("TM620", "handle_TM620.requireSetCheck = false;");
    recipe.addChannel("TM620", "MEAS_A", "T_Shield");
    recipe.addChannel("TM620", "MEAS_B", "T_Magnet");
end

if BreakoutBox4x8_Use
    % M1..M4: 0 floats; nonzero integers wrap over 1..nPins (default 8).
    % smset("nPins", 6) uses contacts 1..6 for future writes without switching any relay.
    % Protocol 2 preserves contacts on reset; unknown rows read NaN until explicitly set.
    % M reads/writes all four together, e.g. smset("M", [1 6 2 5]); known readback is 0..8.
    recipe.addInstrument("handle_BreakoutBox4x8", "instrument_breakoutBox4x8", "BreakoutBox4x8", BreakoutBox4x8_COM);
    recipe.addStatement("BreakoutBox4x8", "handle_BreakoutBox4x8.requireSetCheck = true;");
    for measurementPin = 1:4
        recipe.addChannel("BreakoutBox4x8", "M" + measurementPin, "M" + measurementPin);
    end
    recipe.addChannel("BreakoutBox4x8", "M", "M");
    recipe.addChannel("BreakoutBox4x8", "nPins", "nPins");
end
% demo_breakoutBox4x8_401.m loads its companion scan: 8 inner positions, 401 outer counts.
% It sets up this board and count; enable counter_Use here too if loading that scan. Start manually.
% Keep excitation zero for wiring tests; add real voltage/current get channels
% and settling time to the saved scan for transport data.

% Startup inverts CH2 AC and mirrors CH1's DC offset with opposite sign.
% The demo selects High Z and Vrms on BOTH channels; limits assume sine waves:
% 2 mVpp to 20 Vpp / (2*sqrt(2)) gives Vrms; DC range is +/-10 V.
% Combined headroom: abs(V_dc) + sqrt(2)*V_exc <= 10 V per channel.
% Configure waveform, output enable, phase and CH1 polarity manually.
if K33512B_Use
    recipe.addInstrument("handle_K33512B", "instrument_K33512B", "K33512B", gpibAddress(K33512B_GPIB, adaptorIndex_FG));
    recipe.addStatement("K33512B", "handle_K33512B.requireSetCheck = false;"); % true verifies both outputs
    recipe.addStatement("K33512B", "h = handle_K33512B.communicationHandle;");
    recipe.addStatement("K33512B", "writeline(h, "":OUTP1:LOAD INF;:OUTP2:LOAD INF"");");
    recipe.addStatement("K33512B", "writeline(h, "":SOUR1:VOLT:UNIT VRMS;:SOUR2:VOLT:UNIT VRMS"");");
    % Load changes rescale offsets; re-establish the opposite pair.
    recipe.addStatement("K33512B", "handle_K33512B.setWriteChannel(""dc_offset"", handle_K33512B.getChannel(""dc_offset""));");
    recipe.addChannel("K33512B", "frequency", K33512B_keyword + "_Freq"); % Hz
    recipe.addChannel("K33512B", "amplitude", K33512B_keyword + "_V_exc", [], [], 2e-3/(2*sqrt(2)), 20/(2*sqrt(2))); % Vrms per channel
    recipe.addChannel("K33512B", "dc_offset", K33512B_keyword + "_V_dc", 0.5, 0.5, -10, 10); % V; 0.5 V/s ramp, 0.5 V threshold
end

if SR860_1_Use
    recipe.addInstrument("handle_SR860_1", "instrument_SR860", "SR860_1", gpibAddress(SR860_1_GPIB, adaptorIndex));
    recipe.addStatement("SR860_1", "handle_SR860_1.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_1", "h = handle_SR860_1.communicationHandle;");
    % recipe.addStatement("SR860_1", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_1", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_1", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_1", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_1", "X", SR860_1_keyword + "_X");
    % recipe.addChannel("SR860_1", "Y", SR860_1_keyword + "_Y");
    % recipe.addChannel("SR860_1", "R", SR860_1_keyword + "_R");
    % recipe.addChannel("SR860_1", "Theta", SR860_1_keyword + "_Theta");
    recipe.addChannel("SR860_1", "frequency", SR860_1_keyword + "_Freq");
    recipe.addChannel("SR860_1", "amplitude", SR860_1_keyword + "_V_exc");
    % recipe.addChannel("SR860_1", "aux_in_0", "SR860_aux_in_0");
    % recipe.addChannel("SR860_1", "aux_in_1", "SR860_aux_in_1");
    % recipe.addChannel("SR860_1", "aux_in_2", "SR860_aux_in_2");
    % recipe.addChannel("SR860_1", "aux_in_3", "SR860_aux_in_3");
    % recipe.addChannel("SR860_1", "aux_out_0", "SR860_aux_out_0");
    % recipe.addChannel("SR860_1", "aux_out_1", "SR860_aux_out_1");
    % recipe.addChannel("SR860_1", "aux_out_2", "SR860_aux_out_2");
    % recipe.addChannel("SR860_1", "aux_out_3", "SR860_aux_out_3");
    recipe.addChannel("SR860_1", "sensitivity", SR860_1_keyword + "_Sens");
    % recipe.addChannel("SR860_1", "time_constant", SR860_1_keyword + "_tau");
    % recipe.addChannel("SR860_1", "sync_filter", SR860_1_keyword + "_sync");
    % recipe.addChannel("SR860_1", "XY", SR860_1_keyword + "_XY");
    recipe.addChannel("SR860_1", "XTheta", SR860_1_keyword + "_XTheta");
    recipe.addChannel("SR860_1", "YTheta", SR860_1_keyword + "_YTheta");
    % recipe.addChannel("SR860_1", "RTheta", SR860_1_keyword + "_RTheta");
    % recipe.addChannel("SR860_1", "dc_offset", SR860_1_keyword + "_dc_offset");
end

if SR830_1_Use
    recipe.addInstrument("handle_SR830_1", "instrument_SR830", "SR830_1", gpibAddress(SR830_1_GPIB, adaptorIndex));
    recipe.addStatement("SR830_1", "handle_SR830_1.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_1", "h = handle_SR830_1.communicationHandle;");
    % recipe.addStatement("SR830_1", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_1", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_1", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_1", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_1", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_1", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_1", "X", SR830_1_keyword + "_X");
    % recipe.addChannel("SR830_1", "Y", SR830_1_keyword + "_Y");
    % recipe.addChannel("SR830_1", "R", SR830_1_keyword + "_R");
    % recipe.addChannel("SR830_1", "Theta", SR830_1_keyword + "_Theta");
    recipe.addChannel("SR830_1", "frequency", SR830_1_keyword + "_Freq");
    recipe.addChannel("SR830_1", "amplitude", SR830_1_keyword + "_V_exc");
    % recipe.addChannel("SR830_1", "aux_in_1", "SR830_1_aux_in_1");
    % recipe.addChannel("SR830_1", "aux_in_2", "SR830_1_aux_in_2");
    % recipe.addChannel("SR830_1", "aux_in_3", "SR830_1_aux_in_3");
    % recipe.addChannel("SR830_1", "aux_in_4", "SR830_1_aux_in_4");
    % recipe.addChannel("SR830_1", "aux_out_1", "SR830_1_aux_out_1");
    % recipe.addChannel("SR830_1", "aux_out_2", "SR830_1_aux_out_2");
    % recipe.addChannel("SR830_1", "aux_out_3", "SR830_1_aux_out_3");
    % recipe.addChannel("SR830_1", "aux_out_4", "SR830_1_aux_out_4");
    recipe.addChannel("SR830_1", "sensitivity", SR830_1_keyword + "_Sens");
    % recipe.addChannel("SR830_1", "time_constant", SR830_1_keyword + "_tau");
    % recipe.addChannel("SR830_1", "sync_filter", SR830_1_keyword + "_sync");
    % recipe.addChannel("SR830_1", "XY", SR830_1_keyword + "_XY");
    recipe.addChannel("SR830_1", "XTheta", SR830_1_keyword + "_XTheta");
    recipe.addChannel("SR830_1", "YTheta", SR830_1_keyword + "_YTheta");
    % recipe.addChannel("SR830_1", "RTheta", SR830_1_keyword + "_RTheta");
end

if SR860_2_Use
    recipe.addInstrument("handle_SR860_2", "instrument_SR860", "SR860_2", gpibAddress(SR860_2_GPIB, adaptorIndex));
    recipe.addStatement("SR860_2", "handle_SR860_2.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_2", "h = handle_SR860_2.communicationHandle;");
    % recipe.addStatement("SR860_2", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_2", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_2", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_2", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_2", "X", SR860_2_keyword + "_X");
    % recipe.addChannel("SR860_2", "Y", SR860_2_keyword + "_Y");
    % recipe.addChannel("SR860_2", "R", SR860_2_keyword + "_R");
    % recipe.addChannel("SR860_2", "Theta", SR860_2_keyword + "_Theta");
    % recipe.addChannel("SR860_2", "frequency", SR860_2_keyword + "_Freq");
    % recipe.addChannel("SR860_2", "amplitude", SR860_2_keyword + "_V_exc");
    % recipe.addChannel("SR860_2", "aux_in_0", "SR860_2_aux_in_0");
    % recipe.addChannel("SR860_2", "aux_in_1", "SR860_2_aux_in_1");
    % recipe.addChannel("SR860_2", "aux_in_2", "SR860_2_aux_in_2");
    % recipe.addChannel("SR860_2", "aux_in_3", "SR860_2_aux_in_3");
    % recipe.addChannel("SR860_2", "aux_out_0", "SR860_2_aux_out_0");
    % recipe.addChannel("SR860_2", "aux_out_1", "SR860_2_aux_out_1");
    % recipe.addChannel("SR860_2", "aux_out_2", "SR860_2_aux_out_2");
    % recipe.addChannel("SR860_2", "aux_out_3", "SR860_2_aux_out_3");
    recipe.addChannel("SR860_2", "sensitivity", SR860_2_keyword + "_Sens");
    % recipe.addChannel("SR860_2", "time_constant", SR860_2_keyword + "_tau");
    % recipe.addChannel("SR860_2", "sync_filter", SR860_2_keyword + "_sync");
    % recipe.addChannel("SR860_2", "XY", SR860_2_keyword + "_XY");
    recipe.addChannel("SR860_2", "XTheta", SR860_2_keyword + "_XTheta");
    recipe.addChannel("SR860_2", "YTheta", SR860_2_keyword + "_YTheta");
    % recipe.addChannel("SR860_2", "RTheta", SR860_2_keyword + "_RTheta");
    % recipe.addChannel("SR860_2", "dc_offset", SR860_2_keyword + "_dc_offset");
end

if SR830_2_Use
    recipe.addInstrument("handle_SR830_2", "instrument_SR830", "SR830_2", gpibAddress(SR830_2_GPIB, adaptorIndex));
    recipe.addStatement("SR830_2", "handle_SR830_2.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_2", "h = handle_SR830_2.communicationHandle;");
    % recipe.addStatement("SR830_2", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_2", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_2", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_2", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_2", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_2", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_2", "X", SR830_2_keyword + "_X");
    % recipe.addChannel("SR830_2", "Y", SR830_2_keyword + "_Y");
    % recipe.addChannel("SR830_2", "R", SR830_2_keyword + "_R");
    % recipe.addChannel("SR830_2", "Theta", SR830_2_keyword + "_Theta");
    % recipe.addChannel("SR830_2", "frequency", SR830_2_keyword + "_Freq");
    % recipe.addChannel("SR830_2", "amplitude", SR830_2_keyword + "_V_exc");
    % recipe.addChannel("SR830_2", "aux_in_1", "SR830_2_aux_in_1");
    % recipe.addChannel("SR830_2", "aux_in_2", "SR830_2_aux_in_2");
    % recipe.addChannel("SR830_2", "aux_in_3", "SR830_2_aux_in_3");
    % recipe.addChannel("SR830_2", "aux_in_4", "SR830_2_aux_in_4");
    % recipe.addChannel("SR830_2", "aux_out_1", "SR830_2_aux_out_1");
    % recipe.addChannel("SR830_2", "aux_out_2", "SR830_2_aux_out_2");
    % recipe.addChannel("SR830_2", "aux_out_3", "SR830_2_aux_out_3");
    % recipe.addChannel("SR830_2", "aux_out_4", "SR830_2_aux_out_4");
    recipe.addChannel("SR830_2", "sensitivity", SR830_2_keyword + "_Sens");
    % recipe.addChannel("SR830_2", "time_constant", SR830_2_keyword + "_tau");
    % recipe.addChannel("SR830_2", "sync_filter", SR830_2_keyword + "_sync");
    % recipe.addChannel("SR830_2", "XY", SR830_2_keyword + "_XY");
    recipe.addChannel("SR830_2", "XTheta", SR830_2_keyword + "_XTheta");
    recipe.addChannel("SR830_2", "YTheta", SR830_2_keyword + "_YTheta");
    % recipe.addChannel("SR830_2", "RTheta", SR830_2_keyword + "_RTheta");
end

if SR860_3_Use
    recipe.addInstrument("handle_SR860_3", "instrument_SR860", "SR860_3", gpibAddress(SR860_3_GPIB, adaptorIndex));
    recipe.addStatement("SR860_3", "handle_SR860_3.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_3", "h = handle_SR860_3.communicationHandle;");
    % recipe.addStatement("SR860_3", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_3", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_3", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_3", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_3", "X", SR860_3_keyword + "_X");
    % recipe.addChannel("SR860_3", "Y", SR860_3_keyword + "_Y");
    % recipe.addChannel("SR860_3", "R", SR860_3_keyword + "_R");
    % recipe.addChannel("SR860_3", "Theta", SR860_3_keyword + "_Theta");
    % recipe.addChannel("SR860_3", "frequency", SR860_3_keyword + "_Freq");
    % recipe.addChannel("SR860_3", "amplitude", SR860_3_keyword + "_V_exc");
    % recipe.addChannel("SR860_3", "aux_in_0", "SR860_3_aux_in_0");
    % recipe.addChannel("SR860_3", "aux_in_1", "SR860_3_aux_in_1");
    % recipe.addChannel("SR860_3", "aux_in_2", "SR860_3_aux_in_2");
    % recipe.addChannel("SR860_3", "aux_in_3", "SR860_3_aux_in_3");
    % recipe.addChannel("SR860_3", "aux_out_0", "SR860_3_aux_out_0");
    % recipe.addChannel("SR860_3", "aux_out_1", "SR860_3_aux_out_1");
    % recipe.addChannel("SR860_3", "aux_out_2", "SR860_3_aux_out_2");
    % recipe.addChannel("SR860_3", "aux_out_3", "SR860_3_aux_out_3");
    recipe.addChannel("SR860_3", "sensitivity", SR860_3_keyword + "_Sens");
    % recipe.addChannel("SR860_3", "time_constant", SR860_3_keyword + "_tau");
    % recipe.addChannel("SR860_3", "sync_filter", SR860_3_keyword + "_sync");
    % recipe.addChannel("SR860_3", "XY", SR860_3_keyword + "_XY");
    recipe.addChannel("SR860_3", "XTheta", SR860_3_keyword + "_XTheta");
    recipe.addChannel("SR860_3", "YTheta", SR860_3_keyword + "_YTheta");
    % recipe.addChannel("SR860_3", "RTheta", SR860_3_keyword + "_RTheta");
    % recipe.addChannel("SR860_3", "dc_offset", SR860_3_keyword + "_dc_offset");
end

if SR830_3_Use
    recipe.addInstrument("handle_SR830_3", "instrument_SR830", "SR830_3", gpibAddress(SR830_3_GPIB, adaptorIndex));
    recipe.addStatement("SR830_3", "handle_SR830_3.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_3", "h = handle_SR830_3.communicationHandle;");
    % recipe.addStatement("SR830_3", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_3", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_3", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_3", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_3", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_3", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_3", "X", SR830_3_keyword + "_X");
    % recipe.addChannel("SR830_3", "Y", SR830_3_keyword + "_Y");
    % recipe.addChannel("SR830_3", "R", SR830_3_keyword + "_R");
    % recipe.addChannel("SR830_3", "Theta", SR830_3_keyword + "_Theta");
    % recipe.addChannel("SR830_3", "frequency", SR830_3_keyword + "_Freq");
    % recipe.addChannel("SR830_3", "amplitude", SR830_3_keyword + "_V_exc");
    % recipe.addChannel("SR830_3", "aux_in_1", "SR830_3_aux_in_1");
    % recipe.addChannel("SR830_3", "aux_in_2", "SR830_3_aux_in_2");
    % recipe.addChannel("SR830_3", "aux_in_3", "SR830_3_aux_in_3");
    % recipe.addChannel("SR830_3", "aux_in_4", "SR830_3_aux_in_4");
    % recipe.addChannel("SR830_3", "aux_out_1", "SR830_3_aux_out_1");
    % recipe.addChannel("SR830_3", "aux_out_2", "SR830_3_aux_out_2");
    % recipe.addChannel("SR830_3", "aux_out_3", "SR830_3_aux_out_3");
    % recipe.addChannel("SR830_3", "aux_out_4", "SR830_3_aux_out_4");
    recipe.addChannel("SR830_3", "sensitivity", SR830_3_keyword + "_Sens");
    % recipe.addChannel("SR830_3", "time_constant", SR830_3_keyword + "_tau");
    % recipe.addChannel("SR830_3", "sync_filter", SR830_3_keyword + "_sync");
    % recipe.addChannel("SR830_3", "XY", SR830_3_keyword + "_XY");
    recipe.addChannel("SR830_3", "XTheta", SR830_3_keyword + "_XTheta");
    recipe.addChannel("SR830_3", "YTheta", SR830_3_keyword + "_YTheta");
    % recipe.addChannel("SR830_3", "RTheta", SR830_3_keyword + "_RTheta");
end

if SR860_4_Use
    recipe.addInstrument("handle_SR860_4", "instrument_SR860", "SR860_4", gpibAddress(SR860_4_GPIB, adaptorIndex));
    recipe.addStatement("SR860_4", "handle_SR860_4.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_4", "h = handle_SR860_4.communicationHandle;");
    % recipe.addStatement("SR860_4", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_4", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_4", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_4", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_4", "X", SR860_4_keyword + "_X");
    % recipe.addChannel("SR860_4", "Y", SR860_4_keyword + "_Y");
    % recipe.addChannel("SR860_4", "R", SR860_4_keyword + "_R");
    % recipe.addChannel("SR860_4", "Theta", SR860_4_keyword + "_Theta");
    % recipe.addChannel("SR860_4", "frequency", SR860_4_keyword + "_Freq");
    % recipe.addChannel("SR860_4", "amplitude", SR860_4_keyword + "_V_exc");
    % recipe.addChannel("SR860_4", "aux_in_0", "SR860_4_aux_in_0");
    % recipe.addChannel("SR860_4", "aux_in_1", "SR860_4_aux_in_1");
    % recipe.addChannel("SR860_4", "aux_in_2", "SR860_4_aux_in_2");
    % recipe.addChannel("SR860_4", "aux_in_3", "SR860_4_aux_in_3");
    % recipe.addChannel("SR860_4", "aux_out_0", "SR860_4_aux_out_0");
    % recipe.addChannel("SR860_4", "aux_out_1", "SR860_4_aux_out_1");
    % recipe.addChannel("SR860_4", "aux_out_2", "SR860_4_aux_out_2");
    % recipe.addChannel("SR860_4", "aux_out_3", "SR860_4_aux_out_3");
    recipe.addChannel("SR860_4", "sensitivity", SR860_4_keyword + "_Sens");
    % recipe.addChannel("SR860_4", "time_constant", SR860_4_keyword + "_tau");
    % recipe.addChannel("SR860_4", "sync_filter", SR860_4_keyword + "_sync");
    % recipe.addChannel("SR860_4", "XY", SR860_4_keyword + "_XY");
    recipe.addChannel("SR860_4", "XTheta", SR860_4_keyword + "_XTheta");
    recipe.addChannel("SR860_4", "YTheta", SR860_4_keyword + "_YTheta");
    % recipe.addChannel("SR860_4", "RTheta", SR860_4_keyword + "_RTheta");
    % recipe.addChannel("SR860_4", "dc_offset", SR860_4_keyword + "_dc_offset");
end

if SR830_4_Use
    recipe.addInstrument("handle_SR830_4", "instrument_SR830", "SR830_4", gpibAddress(SR830_4_GPIB, adaptorIndex));
    recipe.addStatement("SR830_4", "handle_SR830_4.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_4", "h = handle_SR830_4.communicationHandle;");
    % recipe.addStatement("SR830_4", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_4", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_4", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_4", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_4", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_4", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_4", "X", SR830_4_keyword + "_X");
    % recipe.addChannel("SR830_4", "Y", SR830_4_keyword + "_Y");
    % recipe.addChannel("SR830_4", "R", SR830_4_keyword + "_R");
    % recipe.addChannel("SR830_4", "Theta", SR830_4_keyword + "_Theta");
    % recipe.addChannel("SR830_4", "frequency", SR830_4_keyword + "_Freq");
    % recipe.addChannel("SR830_4", "amplitude", SR830_4_keyword + "_V_exc");
    % recipe.addChannel("SR830_4", "aux_in_1", "SR830_4_aux_in_1");
    % recipe.addChannel("SR830_4", "aux_in_2", "SR830_4_aux_in_2");
    % recipe.addChannel("SR830_4", "aux_in_3", "SR830_4_aux_in_3");
    % recipe.addChannel("SR830_4", "aux_in_4", "SR830_4_aux_in_4");
    % recipe.addChannel("SR830_4", "aux_out_1", "SR830_4_aux_out_1");
    % recipe.addChannel("SR830_4", "aux_out_2", "SR830_4_aux_out_2");
    % recipe.addChannel("SR830_4", "aux_out_3", "SR830_4_aux_out_3");
    % recipe.addChannel("SR830_4", "aux_out_4", "SR830_4_aux_out_4");
    recipe.addChannel("SR830_4", "sensitivity", SR830_4_keyword + "_Sens");
    % recipe.addChannel("SR830_4", "time_constant", SR830_4_keyword + "_tau");
    % recipe.addChannel("SR830_4", "sync_filter", SR830_4_keyword + "_sync");
    % recipe.addChannel("SR830_4", "XY", SR830_4_keyword + "_XY");
    recipe.addChannel("SR830_4", "XTheta", SR830_4_keyword + "_XTheta");
    recipe.addChannel("SR830_4", "YTheta", SR830_4_keyword + "_YTheta");
    % recipe.addChannel("SR830_4", "RTheta", SR830_4_keyword + "_RTheta");
end

if SR860_5_Use
    recipe.addInstrument("handle_SR860_5", "instrument_SR860", "SR860_5", gpibAddress(SR860_5_GPIB, adaptorIndex));
    recipe.addStatement("SR860_5", "handle_SR860_5.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_5", "h = handle_SR860_5.communicationHandle;");
    % recipe.addStatement("SR860_5", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_5", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_5", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_5", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_5", "X", SR860_5_keyword + "_X");
    % recipe.addChannel("SR860_5", "Y", SR860_5_keyword + "_Y");
    % recipe.addChannel("SR860_5", "R", SR860_5_keyword + "_R");
    % recipe.addChannel("SR860_5", "Theta", SR860_5_keyword + "_Theta");
    % recipe.addChannel("SR860_5", "frequency", SR860_5_keyword + "_Freq");
    % recipe.addChannel("SR860_5", "amplitude", SR860_5_keyword + "_V_exc");
    % recipe.addChannel("SR860_5", "aux_in_0", "SR860_5_aux_in_0");
    % recipe.addChannel("SR860_5", "aux_in_1", "SR860_5_aux_in_1");
    % recipe.addChannel("SR860_5", "aux_in_2", "SR860_5_aux_in_2");
    % recipe.addChannel("SR860_5", "aux_in_3", "SR860_5_aux_in_3");
    % recipe.addChannel("SR860_5", "aux_out_0", "SR860_5_aux_out_0");
    % recipe.addChannel("SR860_5", "aux_out_1", "SR860_5_aux_out_1");
    % recipe.addChannel("SR860_5", "aux_out_2", "SR860_5_aux_out_2");
    % recipe.addChannel("SR860_5", "aux_out_3", "SR860_5_aux_out_3");
    recipe.addChannel("SR860_5", "sensitivity", SR860_5_keyword + "_Sens");
    % recipe.addChannel("SR860_5", "time_constant", SR860_5_keyword + "_tau");
    % recipe.addChannel("SR860_5", "sync_filter", SR860_5_keyword + "_sync");
    % recipe.addChannel("SR860_5", "XY", SR860_5_keyword + "_XY");
    recipe.addChannel("SR860_5", "XTheta", SR860_5_keyword + "_XTheta");
    recipe.addChannel("SR860_5", "YTheta", SR860_5_keyword + "_YTheta");
    % recipe.addChannel("SR860_5", "RTheta", SR860_5_keyword + "_RTheta");
    % recipe.addChannel("SR860_5", "dc_offset", SR860_5_keyword + "_dc_offset");
end

if SR830_5_Use
    recipe.addInstrument("handle_SR830_5", "instrument_SR830", "SR830_5", gpibAddress(SR830_5_GPIB, adaptorIndex));
    recipe.addStatement("SR830_5", "handle_SR830_5.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_5", "h = handle_SR830_5.communicationHandle;");
    % recipe.addStatement("SR830_5", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_5", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_5", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_5", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_5", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_5", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_5", "X", SR830_5_keyword + "_X");
    % recipe.addChannel("SR830_5", "Y", SR830_5_keyword + "_Y");
    % recipe.addChannel("SR830_5", "R", SR830_5_keyword + "_R");
    % recipe.addChannel("SR830_5", "Theta", SR830_5_keyword + "_Theta");
    % recipe.addChannel("SR830_5", "frequency", SR830_5_keyword + "_Freq");
    % recipe.addChannel("SR830_5", "amplitude", SR830_5_keyword + "_V_exc");
    % recipe.addChannel("SR830_5", "aux_in_1", "SR830_5_aux_in_1");
    % recipe.addChannel("SR830_5", "aux_in_2", "SR830_5_aux_in_2");
    % recipe.addChannel("SR830_5", "aux_in_3", "SR830_5_aux_in_3");
    % recipe.addChannel("SR830_5", "aux_in_4", "SR830_5_aux_in_4");
    % recipe.addChannel("SR830_5", "aux_out_1", "SR830_5_aux_out_1");
    % recipe.addChannel("SR830_5", "aux_out_2", "SR830_5_aux_out_2");
    % recipe.addChannel("SR830_5", "aux_out_3", "SR830_5_aux_out_3");
    % recipe.addChannel("SR830_5", "aux_out_4", "SR830_5_aux_out_4");
    recipe.addChannel("SR830_5", "sensitivity", SR830_5_keyword + "_Sens");
    % recipe.addChannel("SR830_5", "time_constant", SR830_5_keyword + "_tau");
    % recipe.addChannel("SR830_5", "sync_filter", SR830_5_keyword + "_sync");
    % recipe.addChannel("SR830_5", "XY", SR830_5_keyword + "_XY");
    recipe.addChannel("SR830_5", "XTheta", SR830_5_keyword + "_XTheta");
    recipe.addChannel("SR830_5", "YTheta", SR830_5_keyword + "_YTheta");
    % recipe.addChannel("SR830_5", "RTheta", SR830_5_keyword + "_RTheta");
end

if SR860_6_Use
    recipe.addInstrument("handle_SR860_6", "instrument_SR860", "SR860_6", gpibAddress(SR860_6_GPIB, adaptorIndex));
    recipe.addStatement("SR860_6", "handle_SR860_6.requireSetCheck = false;");
    % Optional SR860 frontend settings (commented by default):
    % recipe.addStatement("SR860_6", "h = handle_SR860_6.communicationHandle;");
    % recipe.addStatement("SR860_6", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B
    % recipe.addStatement("SR860_6", "writeline(h, ""ivmd 0"");"); % Input source: 0=voltage, 1=current
    % recipe.addStatement("SR860_6", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR860_6", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % Optional SR860 channels (commented by default):
    % recipe.addChannel("SR860_6", "X", SR860_6_keyword + "_X");
    % recipe.addChannel("SR860_6", "Y", SR860_6_keyword + "_Y");
    % recipe.addChannel("SR860_6", "R", SR860_6_keyword + "_R");
    % recipe.addChannel("SR860_6", "Theta", SR860_6_keyword + "_Theta");
    % recipe.addChannel("SR860_6", "frequency", SR860_6_keyword + "_Freq");
    % recipe.addChannel("SR860_6", "amplitude", SR860_6_keyword + "_V_exc");
    % recipe.addChannel("SR860_6", "aux_in_0", "SR860_6_aux_in_0");
    % recipe.addChannel("SR860_6", "aux_in_1", "SR860_6_aux_in_1");
    % recipe.addChannel("SR860_6", "aux_in_2", "SR860_6_aux_in_2");
    % recipe.addChannel("SR860_6", "aux_in_3", "SR860_6_aux_in_3");
    % recipe.addChannel("SR860_6", "aux_out_0", "SR860_6_aux_out_0");
    % recipe.addChannel("SR860_6", "aux_out_1", "SR860_6_aux_out_1");
    % recipe.addChannel("SR860_6", "aux_out_2", "SR860_6_aux_out_2");
    % recipe.addChannel("SR860_6", "aux_out_3", "SR860_6_aux_out_3");
    recipe.addChannel("SR860_6", "sensitivity", SR860_6_keyword + "_Sens");
    % recipe.addChannel("SR860_6", "time_constant", SR860_6_keyword + "_tau");
    % recipe.addChannel("SR860_6", "sync_filter", SR860_6_keyword + "_sync");
    % recipe.addChannel("SR860_6", "XY", SR860_6_keyword + "_XY");
    recipe.addChannel("SR860_6", "XTheta", SR860_6_keyword + "_XTheta");
    recipe.addChannel("SR860_6", "YTheta", SR860_6_keyword + "_YTheta");
    % recipe.addChannel("SR860_6", "RTheta", SR860_6_keyword + "_RTheta");
    % recipe.addChannel("SR860_6", "dc_offset", SR860_6_keyword + "_dc_offset");
end

if SR830_6_Use
    recipe.addInstrument("handle_SR830_6", "instrument_SR830", "SR830_6", gpibAddress(SR830_6_GPIB, adaptorIndex));
    recipe.addStatement("SR830_6", "handle_SR830_6.requireSetCheck = false;");
    % Optional SR830 frontend settings (commented by default):
    % recipe.addStatement("SR830_6", "h = handle_SR830_6.communicationHandle;");
    % recipe.addStatement("SR830_6", "writeline(h, ""isrc 1"");"); % Input source: 0=A, 1=A-B, 2=I(1MOhm), 3=I(100MOhm)
    % recipe.addStatement("SR830_6", "writeline(h, ""ignd 1"");"); % Input grounding: 0=float, 1=ground
    % recipe.addStatement("SR830_6", "writeline(h, ""icpl 0"");"); % Input coupling: 0=AC, 1=DC
    % recipe.addStatement("SR830_6", "writeline(h, ""ilin 0"");"); % Input line notch filter: 0=none, 1=line, 2=2xline, 3=both
    % recipe.addStatement("SR830_6", "writeline(h, ""rmod 0"");"); % Reserve mode: 0=high, 1=normal, 2=low
    % recipe.addStatement("SR830_6", "writeline(h, ""slp 0"");"); % Output filter slope: 0=6dB, 1=12dB, 2=18dB, 3=24dB
    % Optional SR830 channels (commented by default):
    % recipe.addChannel("SR830_6", "X", SR830_6_keyword + "_X");
    % recipe.addChannel("SR830_6", "Y", SR830_6_keyword + "_Y");
    % recipe.addChannel("SR830_6", "R", SR830_6_keyword + "_R");
    % recipe.addChannel("SR830_6", "Theta", SR830_6_keyword + "_Theta");
    % recipe.addChannel("SR830_6", "frequency", SR830_6_keyword + "_Freq");
    % recipe.addChannel("SR830_6", "amplitude", SR830_6_keyword + "_V_exc");
    % recipe.addChannel("SR830_6", "aux_in_1", "SR830_6_aux_in_1");
    % recipe.addChannel("SR830_6", "aux_in_2", "SR830_6_aux_in_2");
    % recipe.addChannel("SR830_6", "aux_in_3", "SR830_6_aux_in_3");
    % recipe.addChannel("SR830_6", "aux_in_4", "SR830_6_aux_in_4");
    % recipe.addChannel("SR830_6", "aux_out_1", "SR830_6_aux_out_1");
    % recipe.addChannel("SR830_6", "aux_out_2", "SR830_6_aux_out_2");
    % recipe.addChannel("SR830_6", "aux_out_3", "SR830_6_aux_out_3");
    % recipe.addChannel("SR830_6", "aux_out_4", "SR830_6_aux_out_4");
    recipe.addChannel("SR830_6", "sensitivity", SR830_6_keyword + "_Sens");
    % recipe.addChannel("SR830_6", "time_constant", SR830_6_keyword + "_tau");
    % recipe.addChannel("SR830_6", "sync_filter", SR830_6_keyword + "_sync");
    % recipe.addChannel("SR830_6", "XY", SR830_6_keyword + "_XY");
    recipe.addChannel("SR830_6", "XTheta", SR830_6_keyword + "_XTheta");
    recipe.addChannel("SR830_6", "YTheta", SR830_6_keyword + "_YTheta");
    % recipe.addChannel("SR830_6", "RTheta", SR830_6_keyword + "_RTheta");
end

if K2450_A_Use && ~strainController_Use
    recipe.addInstrument("handle_K2450_A", "instrument_K2450", "K2450_A", gpibAddress(K2450_A_GPIB, adaptorIndex));
    recipe.addStatement("K2450_A", "handle_K2450_A.requireSetCheck = false;");
    recipe.addStatement("K2450_A", "h = handle_K2450_A.communicationHandle;");
    recipe.addStatement("K2450_A", "writeline(h, ':SOURce:VOLTage:READ:BACK OFF');");
    recipe.addStatement("K2450_A", "writeline(h, ':SENSe:CURRent:AZERo:STATe OFF');");
    recipe.addStatement("K2450_A", "writeline(h, ':SENSe:CURRent:AVERage:STATe OFF');");
    recipe.addStatement("K2450_A", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2450_A", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2450_A", "writeline(h, ':SOURce:VOLTage:ILIMit 1e-7');");
    recipe.addStatement("K2450_A", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2450_A", "writeline(h, ':SENSe:CURRent:NPLCycles 1');");
    recipe.addStatement("K2450_A", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2450_A", "pause(2);");
    recipe.addChannel("K2450_A", "V_source", "V_" + K2450_A_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2450_A", "I_measure", "I_" + K2450_A_keyword + "_raw");
    recipe.addChannel("K2450_A", "VI", "VI_" + K2450_A_keyword + "_raw");
end

if K2450_B_Use && ~strainController_Use
    recipe.addInstrument("handle_K2450_B", "instrument_K2450", "K2450_B", gpibAddress(K2450_B_GPIB, adaptorIndex));
    recipe.addStatement("K2450_B", "handle_K2450_B.requireSetCheck = false;");
    recipe.addStatement("K2450_B", "h = handle_K2450_B.communicationHandle;");
    recipe.addStatement("K2450_B", "writeline(h, ':SOURce:VOLTage:READ:BACK OFF');");
    recipe.addStatement("K2450_B", "writeline(h, ':SENSe:CURRent:AZERo:STATe OFF');");
    recipe.addStatement("K2450_B", "writeline(h, ':SENSe:CURRent:AVERage:STATe OFF');");
    recipe.addStatement("K2450_B", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2450_B", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2450_B", "writeline(h, ':SOURce:VOLTage:ILIMit 1e-7');");
    recipe.addStatement("K2450_B", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2450_B", "writeline(h, ':SENSe:CURRent:NPLCycles 1');");
    recipe.addStatement("K2450_B", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2450_B", "pause(2);");
    recipe.addChannel("K2450_B", "V_source", "V_" + K2450_B_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2450_B", "I_measure", "I_" + K2450_B_keyword + "_raw");
    recipe.addChannel("K2450_B", "VI", "VI_" + K2450_B_keyword + "_raw");
end

if K2450_C_Use
    recipe.addInstrument("handle_K2450_C", "instrument_K2450", "K2450_C", gpibAddress(K2450_C_GPIB, adaptorIndex));
    recipe.addStatement("K2450_C", "handle_K2450_C.requireSetCheck = false;");
    recipe.addStatement("K2450_C", "h = handle_K2450_C.communicationHandle;");
    recipe.addStatement("K2450_C", "writeline(h, ':SOURce:VOLTage:READ:BACK OFF');");
    recipe.addStatement("K2450_C", "writeline(h, ':SENSe:CURRent:AZERo:STATe OFF');");
    recipe.addStatement("K2450_C", "writeline(h, ':SENSe:CURRent:AVERage:STATe OFF');");
    recipe.addStatement("K2450_C", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2450_C", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2450_C", "writeline(h, ':SOURce:VOLTage:ILIMit 1e-7');");
    recipe.addStatement("K2450_C", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2450_C", "writeline(h, ':SENSe:CURRent:NPLCycles 1');");
    recipe.addStatement("K2450_C", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2450_C", "pause(2);");
    recipe.addChannel("K2450_C", "V_source", "V_" + K2450_C_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2450_C", "I_measure", "I_" + K2450_C_keyword + "_raw");
    recipe.addChannel("K2450_C", "VI", "VI_" + K2450_C_keyword + "_raw");
end

if K2400_A_Use
    recipe.addInstrument("handle_K2400_A", "instrument_K2400", "K2400_A", gpibAddress(K2400_A_GPIB, adaptorIndex));
    recipe.addStatement("K2400_A", "handle_K2400_A.requireSetCheck = false;");
    recipe.addStatement("K2400_A", "h = handle_K2400_A.communicationHandle;");
    recipe.addStatement("K2400_A", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2400_A", "writeline(h, ':SYSTem:AZERo:STATe OFF');");
    recipe.addStatement("K2400_A", "writeline(h, ':SENSe:AVERage:STATe OFF');");
    recipe.addStatement("K2400_A", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2400_A", "writeline(h, ':SENSe:CURRent:PROTection 1e-7');");
    recipe.addStatement("K2400_A", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2400_A", "writeline(h, ':CURRent:NPLCycles 1');");
    recipe.addStatement("K2400_A", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2400_A", "pause(2);");
    recipe.addChannel("K2400_A", "V_source", "V_" + K2400_A_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2400_A", "I_measure", "I_" + K2400_A_keyword + "_raw");
    recipe.addChannel("K2400_A", "VI", "VI_" + K2400_A_keyword + "_raw");
end

if K2400_B_Use
    recipe.addInstrument("handle_K2400_B", "instrument_K2400", "K2400_B", gpibAddress(K2400_B_GPIB, adaptorIndex));
    recipe.addStatement("K2400_B", "handle_K2400_B.requireSetCheck = false;");
    recipe.addStatement("K2400_B", "h = handle_K2400_B.communicationHandle;");
    recipe.addStatement("K2400_B", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2400_B", "writeline(h, ':SYSTem:AZERo:STATe OFF');");
    recipe.addStatement("K2400_B", "writeline(h, ':SENSe:AVERage:STATe OFF');");
    recipe.addStatement("K2400_B", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2400_B", "writeline(h, ':SENSe:CURRent:PROTection 1e-7');");
    recipe.addStatement("K2400_B", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2400_B", "writeline(h, ':CURRent:NPLCycles 1');");
    recipe.addStatement("K2400_B", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2400_B", "pause(2);");
    recipe.addChannel("K2400_B", "V_source", "V_" + K2400_B_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2400_B", "I_measure", "I_" + K2400_B_keyword + "_raw");
    recipe.addChannel("K2400_B", "VI", "VI_" + K2400_B_keyword + "_raw");
end

if K2400_C_Use
    recipe.addInstrument("handle_K2400_C", "instrument_K2400", "K2400_C", gpibAddress(K2400_C_GPIB, adaptorIndex));
    recipe.addStatement("K2400_C", "handle_K2400_C.requireSetCheck = false;");
    recipe.addStatement("K2400_C", "h = handle_K2400_C.communicationHandle;");
    recipe.addStatement("K2400_C", "writeline(h, ':SOURce:DELay 0');");
    recipe.addStatement("K2400_C", "writeline(h, ':SYSTem:AZERo:STATe OFF');");
    recipe.addStatement("K2400_C", "writeline(h, ':SENSe:AVERage:STATe OFF');");
    recipe.addStatement("K2400_C", "writeline(h, ':SENSe:CURRent:RANGe 1e-7');");
    recipe.addStatement("K2400_C", "writeline(h, ':SENSe:CURRent:PROTection 1e-7');");
    recipe.addStatement("K2400_C", "writeline(h, ':SOURce:VOLTage:RANGe 20');");
    recipe.addStatement("K2400_C", "writeline(h, ':CURRent:NPLCycles 1');");
    recipe.addStatement("K2400_C", "writeline(h, ':OUTPut ON');");
    recipe.addStatement("K2400_C", "pause(2);");
    recipe.addChannel("K2400_C", "V_source", "V_" + K2400_C_keyword + "_raw", 1, 0.5, -10, 10); % virtual gate exposes protected V_bg/V_tg
    recipe.addChannel("K2400_C", "I_measure", "I_" + K2400_C_keyword + "_raw");
    recipe.addChannel("K2400_C", "VI", "VI_" + K2400_C_keyword + "_raw");
end

if K6220_Use
    recipe.addInstrument("handle_K6220", "instrument_K6220", "K6220", gpibAddress(K6220_GPIB, adaptorIndex), ...
        currentRange_A = 200e-9, compliance_V = 0.5);
    recipe.addChannel("K6220", "I_source", "I_dc", [], [], -100e-9, 100e-9);
end

if K2182A_Use
    recipe.addInstrument("handle_K2182A", "instrument_K2182A", "K2182A", gpibAddress(K2182A_GPIB, adaptorIndex), ...
        voltageRange_V = 0.1, nplc = 5);
    recipe.addChannel("K2182A", "V_measure", "V_dc");
end

if HP34401A_A_Use
    recipe.addInstrument("handle_HP34401A_A", "instrument_HP34401A", "HP34401A_A", gpibAddress(HP34401A_A_GPIB, adaptorIndex));
    recipe.addStatement("HP34401A_A", "handle_HP34401A_A.requireSetCheck = true;");
    recipe.addStatement("HP34401A_A", "h = handle_HP34401A_A.communicationHandle;");
    recipe.addStatement("HP34401A_A", "writeline(h, ':CONF:VOLT:DC');");
    recipe.addStatement("HP34401A_A", "writeline(h, ':VOLT:DC:NPLC 0.5');");
    % recipe.addStatement("HP34401A_A", "handle_HP34401A_A.reset();");
    recipe.addChannel("HP34401A_A", "value", "HP34401A_A_value");
end

if HP34401A_B_Use
    recipe.addInstrument("handle_HP34401A_B", "instrument_HP34401A", "HP34401A_B", gpibAddress(HP34401A_B_GPIB, adaptorIndex));
    recipe.addStatement("HP34401A_B", "handle_HP34401A_B.requireSetCheck = true;");
    recipe.addStatement("HP34401A_B", "h = handle_HP34401A_B.communicationHandle;");
    recipe.addStatement("HP34401A_B", "writeline(h, ':CONF:VOLT:DC');");
    recipe.addStatement("HP34401A_B", "writeline(h, ':VOLT:DC:NPLC 0.5');");
    % recipe.addStatement("HP34401A_B", "handle_HP34401A_B.reset();");
    recipe.addChannel("HP34401A_B", "value", "HP34401A_B_value");
end

if K10CR1_Use
    recipe.addInstrument("handle_K10CR1", "instrument_K10CR1", "K10CR1", K10CR1_Serial);
    recipe.addStatement("K10CR1", "handle_K10CR1.requireSetCheck = true;");
    recipe.addChannel("K10CR1", "position_deg", "K10CR1_position_deg");
end

% After smready(recipe), reopen live view with:
%   engine.evalOnEngine('handle_CS165MU.showLiveView()')
% or:
%   engine.evalOnEngine('handle_CS165CU.showLiveView()')
% Start continuous live mode with smset("cam_live",1). Closing the
% live-view figure stops continuous acquisition.
% Set cam_x, cam_y, cam_w, and cam_h before autofocus references; they
% define the acquired camera ROI image in native top-left camera coordinates.
% MU and CU share cam_live/cam_exp/cam_bin/cam_x/cam_y/cam_w/cam_h/cam_q.
% cam_box toggles the software-only live-view autofocus ROI box. Autofocus
% sets the box location directly; cam_box only controls display on/off.
if CS165MU_Use
    AF_cameraInstrumentFriendlyName = "CS165MU";
    recipe.addInstrument("handle_CS165MU", "instrument_CS165MU", "CS165MU", CS165MU_Serial);
    recipe.addStatement("CS165MU", "handle_CS165MU.requireSetCheck = false;");
    recipe.addChannel("CS165MU", "continuous", "cam_live");
    recipe.addChannel("CS165MU", "exposure_ms", "cam_exp");
    recipe.addChannel("CS165MU", "bin", "cam_bin");
    recipe.addChannel("CS165MU", "roi_origin_x_px", "cam_x");
    recipe.addChannel("CS165MU", "roi_origin_y_px", "cam_y");
    recipe.addChannel("CS165MU", "roi_width_px", "cam_w");
    recipe.addChannel("CS165MU", "roi_height_px", "cam_h");
    recipe.addChannel("CS165MU", "queued_frames", "cam_q");
    recipe.addChannel("CS165MU", "live_overlay_enabled", "cam_box", [], [], 0, 1);
end

% CU only: cam_c selects 0 red, 1 green, 2 blue, 3 gray, 4 RGB truecolor
% live view. If red/green/blue planes look swapped, change bayerPattern here.
if CS165CU_Use
    AF_cameraInstrumentFriendlyName = "CS165CU";
    AF_cameraColorChannelName = "cam_c";
    recipe.addInstrument("handle_CS165CU", "instrument_CS165CU", "CS165CU", CS165CU_Serial);
    recipe.addStatement("CS165CU", "handle_CS165CU.requireSetCheck = false;");
    recipe.addStatement("CS165CU", "handle_CS165CU.bayerPattern = ""RGGB"";");
    recipe.addStatement("CS165CU", "handle_CS165CU.colorChannel = ""red"";");
    recipe.addChannel("CS165CU", "color", "cam_c", [], [], 0, 4);
    recipe.addChannel("CS165CU", "continuous", "cam_live");
    recipe.addChannel("CS165CU", "exposure_ms", "cam_exp");
    recipe.addChannel("CS165CU", "bin", "cam_bin");
    recipe.addChannel("CS165CU", "roi_origin_x_px", "cam_x");
    recipe.addChannel("CS165CU", "roi_origin_y_px", "cam_y");
    recipe.addChannel("CS165CU", "roi_width_px", "cam_w");
    recipe.addChannel("CS165CU", "roi_height_px", "cam_h");
    recipe.addChannel("CS165CU", "queued_frames", "cam_q");
    recipe.addChannel("CS165CU", "live_overlay_enabled", "cam_box", [], [], 0, 1);
end

if Andor_Use
    recipe.addInstrument("handle_AndorSpectrometer", "instrument_AndorSpectrometer", "AndorSpectrometer", "AndorSpectrometer", cameraSerialNumber = 32294);
    recipe.addStatement("AndorSpectrometer", "handle_AndorSpectrometer.requireSetCheck = true;");
    recipe.addStatement("AndorSpectrometer", "handle_AndorSpectrometer.minTimeBetweenAcquisitions_s = 300;");
    recipe.addStatement("AndorSpectrometer", "rack.batchGetTimeout = minutes(10);");
    recipe.addChannel("AndorSpectrometer", "temperature_C", "CCD_T_C");
    recipe.addChannel("AndorSpectrometer", "exposure_time", "exposure");
    recipe.addChannel("AndorSpectrometer", "center_wavelength_nm", "center_wavelength_nm");
    recipe.addChannel("AndorSpectrometer", "grating", "grating");
    recipe.addChannel("AndorSpectrometer", "pixel_index", "pixel_index");
    recipe.addChannel("AndorSpectrometer", "wavelength_nm", "wavelength_nm");
    recipe.addChannel("AndorSpectrometer", "counts_single", "CCD_counts_1x");
    recipe.addChannel("AndorSpectrometer", "counts_double", "CCD_counts_2x");
    recipe.addChannel("AndorSpectrometer", "counts_triple", "CCD_counts_3x");
    recipe.addChannel("AndorSpectrometer", "camera_serial", "CCD_camera_serial");
    recipe.addChannel("AndorSpectrometer", "camera_output_port", "CCD_output_port");
    recipe.addStatement("AndorSpectrometer", "handle_AndorSpectrometer.currentGratingInfo();");
end
% Andor commands AFTER smready(recipe), with the default multi-process engine:
%   smset("CCD_camera_serial", 32294);  % InGaAs; 29398 selects Newton
%   smget("CCD_camera_serial")
% Kymera in optical room 1 has Newton on physical port 1 and InGaAs on physical port 2.
%   smset("CCD_output_port", 0);        % 0 = direct, 1 = side; use YOUR camera/port mapping
%   smget("CCD_output_port")            % The Kymera cannot identify the camera on a port.
% Set BOTH selectors before acquisition. Switching camera preserves its exposure
% and temperature target, resets pixel_index to 1, and refreshes wavelength geometry.
% Startup and camera switching do not set temperature or turn cooling on/off.
% With requireSetCheck=true, setting temperature waits for the measured value.
% For a long cooldown, choose a suitable timeout before setting the target:
%   smset("AndorSpectrometer", "setTimeout", minutes(30));
%   target_C = -60;                    % EXAMPLE ONLY: choose for the model and cooling setup
%   smset("CCD_T_C", target_C);         % sets target AND enables cooling on the selected camera
%   smget("CCD_T_C")                   % measured temperature, not the target
%   smset("exposure", 0.1);            % seconds, selected camera only
%   smget("exposure")
% Channels are numeric get/set controls. Dimensions/identity are read-only
% properties (not channels); smget forwards these requests to the engine worker:
%   smget("AndorSpectrometer", "xPixels")
%   smget("AndorSpectrometer", "yPixels")
%   smget("AndorSpectrometer", "pixelSizeX")   % micrometres
%   smget("AndorSpectrometer", "pixelSizeY")
%   smget("AndorSpectrometer", "bitDepth")
%   smget("AndorSpectrometer", "cameraSerialNumber")
%   smget("AndorSpectrometer", "cameraName")
%   smget("AndorSpectrometer", "availableCameras")
%   smget("AndorSpectrometer", "temperatureRange_C") % SDK range, NOT air-cooling capability
%   smget("AndorSpectrometer")          % lists all public properties
% One function call prints the camera identity, geometry, exposure, temperature,
% cooler status, port and applied readout settings through worker-safe logging:
%   smeval("handle_AndorSpectrometer.cameraInfo();")
% To return ordinary MATLAB data to the client instead of printing:
%   global engine
%   info = engine.evalOnEngine("handle_AndorSpectrometer.cameraInfo()");
%   info.serialNumber; info.name; info.xPixels; info.yPixels
%   gratings = engine.evalOnEngine("handle_AndorSpectrometer.currentGratingInfo()");
%   image = engine.evalOnEngine("handle_AndorSpectrometer.acquireImage()"); % supported cameras only
% A NaN commanded temperature means this instance has not set that camera's target.
% Readout mode/gain/speed fields describe settings applied by this class; direct
% SDK changes through communicationHandle are outside this bookkeeping.

if attoDRY2100_Use
    recipe.addInstrument("handle_attoDRY2100", "instrument_attoDRY2100", "attoDRY2100", attoDRY2100_Address);
    recipe.addStatement("attoDRY2100", "handle_attoDRY2100.requireSetCheck = true;");
    recipe.addChannel("attoDRY2100", "T", "T");
    recipe.addChannel("attoDRY2100", "B", "B");
    recipe.addChannel("attoDRY2100", "driven", "driven");
end

if ANC300_Use
    recipe.addInstrument("handle_ANC300", "instrument_ANC300", "ANC300", ANC300_Serial);
    recipe.addStatement("ANC300", "handle_ANC300.requireSetCheck = true;");
    recipe.addChannel("ANC300", "voltage_x", "Vx", [], [], 0, 60);
    recipe.addChannel("ANC300", "voltage_y", "Vy", [], [], 0, 60);
    recipe.addChannel("ANC300", "voltage_z", "Vz", [], [], 0, 60);
    recipe.addChannel("ANC300", "frequency_x", "fx", [], [], 1, 10000);
    recipe.addChannel("ANC300", "frequency_y", "fy", [], [], 1, 10000);
    recipe.addChannel("ANC300", "frequency_z", "fz", [], [], 1, 10000);
    % Optional one-shot step command:
    % recipe.addStatement("ANC300", "handle_ANC300.stepAxis(""x"", 100);");
end

if ST3215HS_Use
    recipe.addInstrument("handle_ST3215HS", "instrument_ST3215HS", "ST3215HS", ST3215HS_Serial, servoId_1 = 12, servoId_2 = 13);
    recipe.addStatement("ST3215HS", "handle_ST3215HS.requireSetCheck = true;");
    recipe.addChannel("ST3215HS", "position_1_deg", "ST3215HS_pos1_deg");
    recipe.addChannel("ST3215HS", "load_1_percent", "ST3215HS_load1_percent");
    % 0 = direct set, 1 = setPositionConsistent
    recipe.addChannel("ST3215HS", "setConsistently_1", "ST3215HS_setConsistently1", [], [], 0, 1);
    % recipe.addStatement("ST3215HS", "handle_ST3215HS.calibrateSoftLimits(1, loadThreshold_percent = 6);");
    recipe.addChannel("ST3215HS", "position_2_deg", "ST3215HS_pos2_deg");
    recipe.addChannel("ST3215HS", "load_2_percent", "ST3215HS_load2_percent");
    % 0 = direct set, 1 = setPositionConsistent
    recipe.addChannel("ST3215HS", "setConsistently_2", "ST3215HS_setConsistently2", [], [], 0, 1);
    % recipe.addStatement("ST3215HS", "handle_ST3215HS.calibrateSoftLimits(2, loadThreshold_percent = 6);");
end

% Attodry autofocus optics: camera BS + LED BS (beamsplitters)
if ST3215HS_BS_Use
    recipe.addInstrument("handle_ST3215HS_BS", "instrument_ST3215HS", "ST3215HS_BS", ST3215HS_BS_Serial, servoId_1 = 10, servoId_2 = 11);
    recipe.addStatement("ST3215HS_BS", "handle_ST3215HS_BS.requireSetCheck = true;");
    recipe.addChannel("ST3215HS_BS", "position_1_deg", "bs_cam");
    recipe.addChannel("ST3215HS_BS", "load_1_percent", "bs_cam_load");
    recipe.addChannel("ST3215HS_BS", "setConsistently_1", "bs_cam_c", [], [], 0, 1);
    recipe.addChannel("ST3215HS_BS", "position_2_deg", "bs_LED");
    recipe.addChannel("ST3215HS_BS", "load_2_percent", "bs_LED_load");
    recipe.addChannel("ST3215HS_BS", "setConsistently_2", "bs_LED_c", [], [], 0, 1);
    % recipe.addStatement("ST3215HS_BS", "handle_ST3215HS_BS.calibrateSoftLimits(1, loadThreshold_percent = 6);");
    % recipe.addStatement("ST3215HS_BS", "handle_ST3215HS_BS.calibrateSoftLimits(2, loadThreshold_percent = 6);");
end

% Attodry autofocus optics: red beam block + red ND
if ST3215HS_red_Use
    recipe.addInstrument("handle_ST3215HS_red", "instrument_ST3215HS", "ST3215HS_red", ST3215HS_red_Serial, servoId_1 = 20, servoId_2 = 21);
    recipe.addStatement("ST3215HS_red", "handle_ST3215HS_red.requireSetCheck = true;");
    recipe.addChannel("ST3215HS_red", "position_1_deg", "blk_r");
    recipe.addChannel("ST3215HS_red", "load_1_percent", "blk_r_load");
    recipe.addChannel("ST3215HS_red", "setConsistently_1", "blk_r_c", [], [], 0, 1);
    recipe.addChannel("ST3215HS_red", "position_2_deg", "nd_r");
    recipe.addChannel("ST3215HS_red", "load_2_percent", "nd_r_load");
    recipe.addChannel("ST3215HS_red", "setConsistently_2", "nd_r_c", [], [], 0, 1);
    % recipe.addStatement("ST3215HS_red", "handle_ST3215HS_red.calibrateSoftLimits(1, loadThreshold_percent = 6);");
    % recipe.addStatement("ST3215HS_red", "handle_ST3215HS_red.calibrateSoftLimits(2, loadThreshold_percent = 6);");
end

% Attodry autofocus optics: green beam block + green ND
if ST3215HS_green_Use
    recipe.addInstrument("handle_ST3215HS_green", "instrument_ST3215HS", "ST3215HS_green", ST3215HS_green_Serial, servoId_1 = 22, servoId_2 = 23);
    recipe.addStatement("ST3215HS_green", "handle_ST3215HS_green.requireSetCheck = true;");
    recipe.addChannel("ST3215HS_green", "position_1_deg", "blk_g");
    recipe.addChannel("ST3215HS_green", "load_1_percent", "blk_g_load");
    recipe.addChannel("ST3215HS_green", "setConsistently_1", "blk_g_c", [], [], 0, 1);
    recipe.addChannel("ST3215HS_green", "position_2_deg", "nd_g");
    recipe.addChannel("ST3215HS_green", "load_2_percent", "nd_g_load");
    recipe.addChannel("ST3215HS_green", "setConsistently_2", "nd_g_c", [], [], 0, 1);
    % recipe.addStatement("ST3215HS_green", "handle_ST3215HS_green.calibrateSoftLimits(1, loadThreshold_percent = 6);");
    % recipe.addStatement("ST3215HS_green", "handle_ST3215HS_green.calibrateSoftLimits(2, loadThreshold_percent = 6);");
end

if colorLED_Use
    recipe.addInstrument("handle_colorLED", "instrument_colorLED", "colorLED", colorLED_Serial);
    recipe.addStatement("colorLED", "handle_colorLED.requireSetCheck = false;");
    recipe.addChannel("colorLED", "R", "LED_R", [], [], 0, 1);
    recipe.addChannel("colorLED", "G", "LED_G", [], [], 0, 1);
    recipe.addChannel("colorLED", "B", "LED_B", [], [], 0, 1);
    recipe.addChannel("colorLED", "RGB", "LED_RGB", [], [], 0, 1);
end

if USB6001_Use
    recipe.addInstrument("handle_USB6001", "instrument_USB6001", "USB6001", ...
        USB6001_Device, USB6001_numAIChannels, USB6001_accumulations, USB6001_samplingRate_Hz);
    recipe.addStatement("USB6001", "handle_USB6001.requireSetCheck = false;");
    for aiIndex = 0:USB6001_numAIChannels-1
        aiChannelName = "AI" + string(aiIndex);
        recipe.addChannel("USB6001", aiChannelName, "USB6001_" + aiChannelName);
    end
    if USB6001_numAIChannels > 1
        aiVectorChannelName = "AI" + join(string(0:USB6001_numAIChannels-1), "");
        recipe.addChannel("USB6001", aiVectorChannelName, "USB6001_" + aiVectorChannelName);
    end
    recipe.addChannel("USB6001", "AO0", "USB6001_AO0");
    recipe.addChannel("USB6001", "AO1", "USB6001_AO1");
    recipe.addChannel("USB6001", "AO01", "USB6001_AO01");
    recipe.addChannel("USB6001", "accumulations", "USB6001_accumulations");
end

if E4980AL_Use
    recipe.addInstrument("handle_E4980AL", "instrument_E4980AL", "E4980AL", gpibAddress(E4980AL_GPIB, adaptorIndex_strain));
    recipe.addStatement("E4980AL", "handle_E4980AL.requireSetCheck = true;");
    recipe.addChannel("E4980AL", "Cp", "E4980_Cp");
    recipe.addChannel("E4980AL", "Q", "E4980_Q");
    recipe.addChannel("E4980AL", "CpQ", "E4980_CpQ");
end

if BK889B_Use
    recipe.addInstrument("handle_BK889B", "instrument_BK889B", "BK889B", BK889B_Serial);
    recipe.addStatement("BK889B", "handle_BK889B.requireSetCheck = true;");
    recipe.addChannel("BK889B", "Cp", "BK_Cp");
    recipe.addChannel("BK889B", "Q", "BK_Q");
    recipe.addChannel("BK889B", "CpQ", "BK_CpQ");
end

if MFLI_Use
    recipe.addInstrument("handle_MFLI", "instrument_MFLI", "MFLI", MFLI_Address);
    recipe.addStatement("MFLI", "handle_MFLI.requireSetCheck = true;");
    for i = 1:4
        recipe.addChannel("MFLI", "amplitude_" + string(i), "A" + string(i), [], [], -2, 2);
        recipe.addChannel("MFLI", "phase_" + string(i), "Th" + string(i));
        recipe.addChannel("MFLI", "signed_amplitude_" + string(i), "As" + string(i), [], [], -2, 2);
        recipe.addChannel("MFLI", "frequency_" + string(i), "f" + string(i));
        recipe.addChannel("MFLI", "oscillator_" + string(i), "Osc" + string(i), [], [], 1, 4);
        recipe.addChannel("MFLI", "harmonic_" + string(i), "Harm" + string(i));
        recipe.addChannel("MFLI", "output_sine_on_" + string(i), "OutSineOn" + string(i));
        recipe.addChannel("MFLI", "demod_on_" + string(i), "DOn" + string(i));
        recipe.addChannel("MFLI", "XYRTheta_" + string(i), "XYRTheta" + string(i));
    end
end

% Calibrate these endpoints for the actual potentiometers before use.
% Do not use calibrateSoftLimits: it would drive into the potentiometer stops.
potTicks = [3420, 150]; % [0 Ohm, 1000 Ohm], 4096 ticks per revolution.
if servoPot1k_1_Use
    recipe.addInstrument("handle_servoPot1k_1_servo", "instrument_ST3215HS", "servoPot1k_1_servo", servoPot1k_1_Serial, ...
        servoId_1 = 1, baudRate = 115200, bootWaitSeconds = 2, bridgeId = servoPot1k_1_BridgeId, ...
        softMin_1_deg = potTicks(2)*360/4096, softMax_1_deg = potTicks(1)*360/4096);
    recipe.addChannel("servoPot1k_1_servo", "position_1_deg", "pot1_pos_deg", [], [], potTicks(2)*360/4096, potTicks(1)*360/4096);
    recipe.addChannel("servoPot1k_1_servo", "load_1_percent", "pot1_load_percent");
    if SDG2042X_mixed_Use && groundDuringMixedUpload
        recipe.addStatement("servoPot1k_1_servo", "rack.rackSet(""pot1_pos_deg"", " + string(potTicks(1)) + "*360/4096);");
        recipe.addStatement("servoPot1k_1_servo", "if ~(abs(rack.rackGet(""pot1_pos_deg"") - " + string(potTicks(1)) + "*360/4096) <= 360/4096), error(""SDG2042X:PotNotGrounded"", ""Pot 1 did not reach its grounded position.""), end");
    end
    recipe.addVirtualInstrument("handle_servoPot1k_1", "virtualInstrument_servoPot1k", "servoPot1k_1", "servoPot1k_1", ...
        positionChannelName = "pot1_pos_deg", tickAt0Ohm = potTicks(1), tickAtMaxOhm = potTicks(2));
    recipe.addChannel("servoPot1k_1", "resistance_ohm", "R_pot1", [], [], 0, 1000);
end
if servoPot1k_2_Use
    recipe.addInstrument("handle_servoPot1k_2_servo", "instrument_ST3215HS", "servoPot1k_2_servo", servoPot1k_2_Serial, ...
        servoId_1 = 1, baudRate = 115200, bootWaitSeconds = 2, bridgeId = servoPot1k_2_BridgeId, ...
        softMin_1_deg = potTicks(2)*360/4096, softMax_1_deg = potTicks(1)*360/4096);
    recipe.addChannel("servoPot1k_2_servo", "position_1_deg", "pot2_pos_deg", [], [], potTicks(2)*360/4096, potTicks(1)*360/4096);
    recipe.addChannel("servoPot1k_2_servo", "load_1_percent", "pot2_load_percent");
    if SDG2042X_mixed_Use && groundDuringMixedUpload
        recipe.addStatement("servoPot1k_2_servo", "rack.rackSet(""pot2_pos_deg"", " + string(potTicks(1)) + "*360/4096);");
        recipe.addStatement("servoPot1k_2_servo", "if ~(abs(rack.rackGet(""pot2_pos_deg"") - " + string(potTicks(1)) + "*360/4096) <= 360/4096), error(""SDG2042X:PotNotGrounded"", ""Pot 2 did not reach its grounded position.""), end");
    end
    recipe.addVirtualInstrument("handle_servoPot1k_2", "virtualInstrument_servoPot1k", "servoPot1k_2", "servoPot1k_2", ...
        positionChannelName = "pot2_pos_deg", tickAt0Ohm = potTicks(1), tickAtMaxOhm = potTicks(2));
    recipe.addChannel("servoPot1k_2", "resistance_ohm", "R_pot2", [], [], 0, 1000);
end

if SDG2042X_mixed_Use
    if groundDuringMixedUpload && ~(servoPot1k_1_Use && servoPot1k_2_Use)
        error("SDG2042X:MissingGroundingPots", "Mixed AWG upload grounding requires both R_pot1 and R_pot2.");
    end
    recipe.addInstrument("handle_SDG2042X_mixed_raw", "instrument_SDG2042X_mixed", "SDG2042X_mixed_raw", SDG2042X_mixed_Address, ...
        waveformArraySize = 2^15, ...
        uploadFundamentalFrequencyHz = mixedFundamentalHz, ...
        internalTimebase = true);
    recipe.addStatement("SDG2042X_mixed_raw", "handle_SDG2042X_mixed_raw.requireSetCheck = true;");
    recipe.addChannel("SDG2042X_mixed_raw", "waveform", "SDG2042X_mixed_raw_waveform");
    recipe.addChannel("SDG2042X_mixed_raw", "resync", "SDG2042X_mixed_raw_resync");
end

% Native sine on both pure outputs; the mixed virtual instrument coordinates the pair.
pureSettingsChannel = "";
if SDG2042X_pure_Use
    recipe.addInstrument("handle_SDG2042X_pure_raw", "instrument_SDG2042X_pure", "SDG2042X_pure_raw", SDG2042X_pure_Address, ...
        internalTimebase = ~logical(SDG2042X_mixed_Use));
    recipe.addStatement("SDG2042X_pure_raw", "handle_SDG2042X_pure_raw.requireSetCheck = true;");
    recipe.addChannel("SDG2042X_pure_raw", "settings", "SDG2042X_pure_raw_settings");
    if SDG2042X_mixed_Use
        pureSettingsChannel = "SDG2042X_pure_raw_settings";
    else
        % Standalone native generator, with no mixed master to synchronize to.
        for i = 1:2
            recipe.addChannel("SDG2042X_pure_raw", "amplitude_" + string(i), "pure_A_" + string(i));
            recipe.addChannel("SDG2042X_pure_raw", "phase_" + string(i), "pure_Th_" + string(i));
            recipe.addChannel("SDG2042X_pure_raw", "frequency_" + string(i), "pure_f_" + string(i));
        end
        recipe.addChannel("SDG2042X_pure_raw", "global_phase_offset", "pure_Th");
    end
end

if SDG2042X_mixed_TARB_Use
    recipe.addInstrument("handle_SDG2042X_mixed_TARB", "instrument_SDG2042X_mixed_TARB", "SDG2042X_mixed_TARB", SDG2042X_mixed_TARB_Address, ...
        waveformArraySize = 2^20, ...
        uploadFundamentalFrequencyHz = 1, ...
        internalTimebase = true);
    recipe.addStatement("SDG2042X_mixed_TARB", "handle_SDG2042X_mixed_TARB.requireSetCheck = true;");
    for i = 1:n_tones
        recipe.addChannel("SDG2042X_mixed_TARB", "amplitude_" + string(i), "mixTARB_A_" + string(i));
        recipe.addChannel("SDG2042X_mixed_TARB", "phase_" + string(i), "mixTARB_Th_" + string(i));
        recipe.addChannel("SDG2042X_mixed_TARB", "frequency_" + string(i), "mixTARB_f_" + string(i));
    end
    recipe.addChannel("SDG2042X_mixed_TARB", "global_phase_offset", "mixTARB_Th");
end

%% Virtual Instruments

if LS336_Use && virtual_LS336He3_Use
    recipe.addVirtualInstrument("handle_LS336He3", "virtualInstrument_LS336He3", "LS336He3");
    % After verifying the pump wiring and Output 1 PID on D, run manually with
    % smeval("handle_LS336He3.recondenseHe3()")
end

if SDG2042X_mixed_Use
    mixedPotChannels = strings(0, 1);
    if groundDuringMixedUpload
        mixedPotChannels = ["R_pot1"; "R_pot2"];
    end
    recipe.addVirtualInstrument("handle_SDG2042X_mixed", "virtualInstrument_SDG2042X_mixed", "SDG2042X_mixed", "SDG2042X_mixed", ...
        waveformChannelName = "SDG2042X_mixed_raw_waveform", ...
        pureSettingsChannelName = pureSettingsChannel, resyncChannelName = "SDG2042X_mixed_raw_resync", ...
        potChannelNames = mixedPotChannels, settleSeconds = mixedUploadSettleSeconds);
    recipe.addStatement("SDG2042X_mixed", "handle_SDG2042X_mixed.requireSetCheck = true;");
    for i = 1:n_tones
        recipe.addChannel("SDG2042X_mixed", "amplitude_" + string(i), "mix_A_" + string(i));
        recipe.addChannel("SDG2042X_mixed", "phase_" + string(i), "mix_Th_" + string(i));
        recipe.addChannel("SDG2042X_mixed", "frequency_" + string(i), "mix_f_" + string(i));
    end
    for i = 1:72
        recipe.addChannel("SDG2042X_mixed", "on_" + string(i), "mix_on_" + string(i), [], [], 0, 1);
    end
    recipe.addChannel("SDG2042X_mixed", "global_phase_offset", "mix_Th");
    recipe.addChannel("SDG2042X_mixed", "waveform", "SDG2042X_mixed_waveform");
    recipe.addChannel("SDG2042X_mixed", "enabled", "mix_on");
    recipe.addChannel("SDG2042X_mixed", "resync", "mix_resync");
    if SDG2042X_pure_Use
        for i = 1:2
            recipe.addChannel("SDG2042X_mixed", "pure_amplitude_" + string(i), "pure_A_" + string(i));
            recipe.addChannel("SDG2042X_mixed", "pure_phase_" + string(i), "pure_Th_" + string(i));
            recipe.addChannel("SDG2042X_mixed", "pure_frequency_" + string(i), "pure_f_" + string(i));
        end
        recipe.addChannel("SDG2042X_mixed", "pure_global_phase_offset", "pure_Th");
        recipe.addChannel("SDG2042X_mixed", "pure_settings", "pure_settings");
    end
    % Runs after both physical devices and the protective virtual channels exist.
    recipe.addStatement("SDG2042X_mixed", "rack.rackSet(""mix_resync"", 1);");
    recipe.addVirtualInstrument("handle_SDG2042X_nTones", "virtualInstrument_SDG2042X_nTones", "SDG2042X_nTones", "SDG2042X_nTones");
    recipe.addChannel("SDG2042X_nTones", "n_tones", "n_tones", [], [], 0, 70);
end
% smloadSDG2042XCSV(); % Choose a CSV file on the client.
% smloadSDG2042XCSV("C:\path\tones.csv"); % Optional second argument: mixed friendly name.
% smset("mix_on_5", 0); % Mute tone 5 without changing its amplitude/frequency/phase.
% smset("n_tones", 2); % Enable tones 3,4; disable 5..72; leave tones 1,2 alone.

if virtual_gate_bg_Use
    recipe.addVirtualInstrument("handle_virtual_gate_bg", "virtualInstrument_gate", "virtual_gate_bg", "virtual_gate_bg", ...
        voltageChannelName = "V_bg_raw", currentChannelName = "I_bg_raw", viChannelName = "VI_bg_raw", ...
        currentMin = virtual_gate_bg_currentMin, currentMax = virtual_gate_bg_currentMax, occurrence = virtual_gate_bg_occurrence);
    recipe.addStatement("virtual_gate_bg", "handle_virtual_gate_bg.requireSetCheck = true;");
    recipe.addChannel("virtual_gate_bg", "voltage", "V_bg");
    recipe.addChannel("virtual_gate_bg", "current", "I_bg");
    recipe.addChannel("virtual_gate_bg", "VI", "VI_bg");
end

if virtual_gate_tg_Use
    recipe.addVirtualInstrument("handle_virtual_gate_tg", "virtualInstrument_gate", "virtual_gate_tg", "virtual_gate_tg", ...
        voltageChannelName = "V_tg_raw", currentChannelName = "I_tg_raw", viChannelName = "VI_tg_raw", ...
        currentMin = virtual_gate_tg_currentMin, currentMax = virtual_gate_tg_currentMax, occurrence = virtual_gate_tg_occurrence);
    recipe.addStatement("virtual_gate_tg", "handle_virtual_gate_tg.requireSetCheck = true;");
    recipe.addChannel("virtual_gate_tg", "voltage", "V_tg");
    recipe.addChannel("virtual_gate_tg", "current", "I_tg");
    recipe.addChannel("virtual_gate_tg", "VI", "VI_tg");
end

if virtual_del_V_Use
    recipe.addVirtualInstrument("handle_virtual_del_V", "virtualInstrument_del_V", "virtual_delta", "virtual_delta", ...
        vGetChannelName = "V_WSe2", vSetChannelName = "V_tg");
    recipe.addStatement("virtual_delta", "handle_virtual_del_V.requireSetCheck = true;");
    recipe.addChannel("virtual_delta", "del_V", "del_V", [], [], -10, 10);
end

if virtual_nonlinear_T_Use
    recipe.addVirtualInstrument("handle_virtual_nonlinear_T", "virtualInstrument_nonlinear_T", "virtual_nonlinear_T", "virtual_nonlinear_T", ...
        tSetChannelName = "T", tMin = 4, tMax = 200);
    recipe.addStatement("virtual_nonlinear_T", "handle_virtual_nonlinear_T.requireSetCheck = true;");
    recipe.addChannel("virtual_nonlinear_T", "nonlinear_T", "T_normalized", [], [], 0, 1);
end

if virtual_nE_Use
    recipe.addVirtualInstrument("handle_virtual_nE", "virtualInstrument_nE", "virtual_nE", "virtual_nE", ...
        vBgChannelName = "V_bg", ...
        vTgChannelName = "V_tg", ...
        vBgLimits = virtual_nE_V_bg_limits, ...
        vTgLimits = virtual_nE_V_tg_limits, ...
        vBg_n0E0 = 1, ...
        vTg_n0E0 = -1, ...
        vBg_n0ENot0 = 2, ...
        vTg_n0ENot0 = -2);
    recipe.addStatement("virtual_nE", "handle_virtual_nE.requireSetCheck = false;");
    recipe.addChannel("virtual_nE", "n", "n_normalized", [], [], 0, 1);
    recipe.addChannel("virtual_nE", "E", "E_normalized", [], [], 0, 1);
    recipe.addChannel("virtual_nE", "nE_within_bounds", "nE_within_bounds");
    recipe.addChannel("virtual_nE", "nFast0EFast1", "nFast0EFast1", [], [], 0, 1);
end

% Run autofocus with camera continuous acquisition off, for example
% smset("cam_live",0), because live view and autofocus both consume
% CS165 frames.
% cam_* ROI channels define the larger acquired camera ROI in native top-left
% camera coordinates. Autofocus uses offsetFitRoi_px = [x,y,width,height]
% inside the acquired image for the sample feature ROI, while the beamspot
% is found over the whole camera ROI.
% Autofocus publishes offsetFitRoi_px to the camera's software live-view box
% and turns cam_box on automatically.
% XY calibration targets 0.75 px/step, probes 0.75/1/1.25 px/step with 4-step
% +/- oscillation commands, accepts the median of the last two target pairs
% within +/-10%, and autofocuses Z once before XY trials rather than during
% each oscillation.
% T_af/B_af/cooldown diagnostics save .png + .mat files every 5 min and at
% convergence under temp/attodry_autofocus_diagnostics by default.
% To run Z autofocus only before taking a reference, e.g. while aligning the
% laser spot with the sample, use:
%   engine.evalOnEngine('handle_virtual_attodryAutofocus.performAutofocusOnly()')
% After smready(recipe), take a reference and then select the offset-fit ROI:
%   engine.evalOnEngine('handle_virtual_attodryAutofocus.takeReferenceData()')
%   engine.evalOnEngine('handle_virtual_attodryAutofocus.selectOffsetFitRoi()')
% Cooldown with active autofocus:
%   engine.evalOnEngine('handle_virtual_attodryAutofocus.cooldown()')
if virtual_attodryAutofocus_Use && strlength(AF_cameraInstrumentFriendlyName) == 0
    error("demo:AutofocusCameraMissing", "Enable CS165MU_Use or CS165CU_Use before virtual_attodryAutofocus_Use.");
end

if virtual_attodryAutofocus_Use
    recipe.addVirtualInstrument("handle_virtual_attodryAutofocus", "virtualInstrument_attodryAutofocus", "attodryAutofocus", "attodryAutofocus", ...
        T_channelName = "T", ...
        B_channelName = "B", ...
        cameraInstrumentFriendlyName = AF_cameraInstrumentFriendlyName, ...
        cameraColorChannelName = AF_cameraColorChannelName, ...
        block_red_positionChannelName = "blk_r", ...
        block_green_positionChannelName = "blk_g", ...
        ND_red_positionChannelName = "nd_r", ...
        ND_green_positionChannelName = "nd_g", ...
        BS_camera_positionChannelName = "bs_cam", ...
        BS_LED_positionChannelName = "bs_LED", ...
        BS_camera_setConsistentlyChannelName = "bs_cam_c", ...
        BS_LED_setConsistentlyChannelName = "bs_LED_c", ...
        LEDRGBChannelName = "LED_RGB", ...
        attoDRYInstrumentFriendlyName = "attoDRY2100", ...
        ANC300InstrumentFriendlyName = "ANC300", ...
        ANC300_voltage_x_ChannelName = "Vx", ...
        ANC300_voltage_y_ChannelName = "Vy", ...
        ANC300_voltage_z_ChannelName = "Vz", ...
        targetStepSizePixel = 0.75, ...
        xyCalibrationStepSizeToleranceFraction = 0.10);
    recipe.addStatement("attodryAutofocus", "handle_virtual_attodryAutofocus.requireSetCheck = true;");
    recipe.addChannel("attodryAutofocus", "T", "T_af", [], [], 0, 400);
    recipe.addChannel("attodryAutofocus", "B", "B_af", [], [], -1, 1);
    recipe.addChannel("attodryAutofocus", "color", "af_color", [], [], 0, 1);
end

if virtual_hysteresis_V_bg_Use
    recipe.addVirtualInstrument("handle_virtual_hysteresis_V_bg", "virtualInstrument_hysteresis", "virtual_hysteresis_V_bg", "virtual_hysteresis_V_bg", ...
        setChannelName = "V_bg", point1 = virtual_hysteresis_V_bg_points(1), point2 = virtual_hysteresis_V_bg_points(2));
    recipe.addStatement("virtual_hysteresis_V_bg", "handle_virtual_hysteresis_V_bg.requireSetCheck = false;");
    recipe.addChannel("virtual_hysteresis_V_bg", "hysteresis", "hys_V_bg", [], [], -0.25, 1.25);

end

if virtual_hysteresis_V_tg_Use
    recipe.addVirtualInstrument("handle_virtual_hysteresis_V_tg", "virtualInstrument_hysteresis", "virtual_hysteresis_V_tg", "virtual_hysteresis_V_tg", ...
        setChannelName = "V_tg", point1 = virtual_hysteresis_V_tg_points(1), point2 = virtual_hysteresis_V_tg_points(2));
    recipe.addStatement("virtual_hysteresis_V_tg", "handle_virtual_hysteresis_V_tg.requireSetCheck = false;");
    recipe.addChannel("virtual_hysteresis_V_tg", "hysteresis", "hys_V_tg", [], [], -0.25, 1.25);
end

if virtual_hysteresis_n_Use
    recipe.addVirtualInstrument("handle_virtual_hysteresis_n", "virtualInstrument_hysteresis", "virtual_hysteresis_n", "virtual_hysteresis_n", ...
        setChannelName = "n_normalized", point1 = 0, point2 = 1);
    recipe.addStatement("virtual_hysteresis_n", "handle_virtual_hysteresis_n.requireSetCheck = false;");
    recipe.addChannel("virtual_hysteresis_n", "hysteresis", "hys_n", [], [], -0.25, 1.25);

end

if virtual_hysteresis_E_Use
    recipe.addVirtualInstrument("handle_virtual_hysteresis_E", "virtualInstrument_hysteresis", "virtual_hysteresis_E", "virtual_hysteresis_E", ...
        setChannelName = "E_normalized", point1 = 0, point2 = 1);
    recipe.addStatement("virtual_hysteresis_E", "handle_virtual_hysteresis_E.requireSetCheck = false;");
    recipe.addChannel("virtual_hysteresis_E", "hysteresis", "hys_E", [], [], -0.25, 1.25);
end

if virtual_hysteresis_B_Use
    recipe.addVirtualInstrument("handle_virtual_hysteresis_B", "virtualInstrument_hysteresis", "virtual_hysteresis_B", "virtual_hysteresis_B", ...
        setChannelName = "B", point1 = virtual_hysteresis_B_points(1), point2 = virtual_hysteresis_B_points(2));
    recipe.addStatement("virtual_hysteresis_B", "handle_virtual_hysteresis_B.requireSetCheck = false;");
    recipe.addChannel("virtual_hysteresis_B", "hysteresis", "hys_B", [], [], -0.25, 1.25);
end


if virtual_array_Use
    recipe.addVirtualInstrument("handle_virtual_array", "virtualInstrument_array", "virtual_array", "virtual_array", ...
        setChannelName = virtual_array_channel, values = virtual_array_values);
    recipe.addChannel("virtual_array", "index", "array_index"); % Write-only; no ramp or index bounds.
end
% After setup: smeval("handle_virtual_array.setValues([0 0.2 0.1]);");
% Change destination: smset("virtual_array", "setChannelName", "pure_f_2");
% Sweep array_index from 1 to N with N points; out-of-range integers do nothing.

%% wrap up setup
%smready(recipe, singleThreaded = true); % Debug: run recipe on client instead of engine worker.
%smready(recipe, verboseClient=true, verboseWorker=true); % Debug: allow logging to files.
smready(recipe);
if LS336_Use && LS336_CMagHe3
    heaterChoice = questdlg( ...
        "Check the Output 1 cable. Which heater is physically connected? If unsure, leave it unconfirmed.", ...
        "C-Mag He-3 | LS336 Output 1", "Sample", "Pump", "Unconfirmed", "Unconfirmed");
    if ~strcmp(heaterChoice, "Sample") && ~strcmp(heaterChoice, "Pump")
        heaterChoice = "";
    end
    smset("LS336", "confirmedHeater", lower(string(heaterChoice)));
end
if SDG2042X_mixed_Use && strlength(mixedCSVFile) > 0
    smloadSDG2042XCSV(mixedCSVFile);
end
