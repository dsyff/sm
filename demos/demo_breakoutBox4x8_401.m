global smscan smaux smdata bridge; %#ok<NUSED>
%#ok<*GVMIS,*UNRCH>
% Set up the 4x8 breakout box and load 401 eight-position circuits (3208 points).
% Keep excitation zero for this wiring test. Routing readback is not a
% physical continuity or transport measurement. Keep the saved scan beside
% this script if copying it to another experiment folder.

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
BreakoutBox4x8_COM = "COM3";

%% instrument usage flags
counter_Use = 1;
BreakoutBox4x8_Use = 1;

%% Create instrumentRackRecipe
recipe = instrumentRackRecipe();
recipe.slack_notification_account_email = "";

%% create instruments
if counter_Use
    recipe.addInstrument("handle_counter", "instrument_counter", "counter", "counter");
    recipe.addStatement("counter", "handle_counter.requireSetCheck = false;");
    recipe.addChannel("counter", "count", "count");
end

if BreakoutBox4x8_Use
    % M1..M4: 0 floats; nonzero integers wrap over 1..nPins (default 8).
    % smset("nPins", 6) uses contacts 1..6 for future writes without switching any relay.
    % Protocol 2 preserves contacts on reset; unknown rows read NaN until explicitly set.
    % M reads/writes all four together, e.g. smset("M", [1 6 2 5]); known readback is 0..8.
    % This scan uses M1=source, M2=drain, M3=probe A, M4=probe B.
    recipe.addInstrument("handle_BreakoutBox4x8", "instrument_breakoutBox4x8", "BreakoutBox4x8", BreakoutBox4x8_COM);
    recipe.addStatement("BreakoutBox4x8", "handle_BreakoutBox4x8.requireSetCheck = true;");
    for measurementPin = 1:4
        recipe.addChannel("BreakoutBox4x8", "M" + measurementPin, "M" + measurementPin);
    end
    recipe.addChannel("BreakoutBox4x8", "M", "M");
    recipe.addChannel("BreakoutBox4x8", "nPins", "nPins");
end

%% wrap up setup
% Inner loop rotates [S D A B]=[1 6 2 5] through 8 positions; outer count runs 1..401.
% Finish/cancel leaves connections in place; there is no automatic float action.
scanFile = fullfile(fileparts(mfilename("fullpath")), "demo_breakoutBox4x8_401_scan.mat");
savedScan = load(scanFile, "scan");
smscan = savedScan.scan;
%smready(recipe, singleThreaded = true); % Debug: run recipe on client instead of engine worker.
%smready(recipe, verboseClient=true, verboseWorker=true); % Debug: allow logging to files.
smready(recipe);

% Run manually when ready; setup does not start acquisition.
%global engine
%[data, metadata] = engine.run(smscan, "", "turbo"); % Current data folder; automatic filename.
