function tones = smloadSDG2042XCSV(filename, instrumentFriendlyName)
% Load 1..72 mixed DDS tones through one client-side smset vector write.
% CSV headers: frequency_Hz, amplitude_Vpp, phase_deg (any column order).
% Phases are 0 or 180 degrees. Unused tones are cleared and disabled;
% global phase is reset to zero. No changes are made to the pure generator.
% Register the instrument's waveform channel as <instrumentFriendlyName>_waveform.
% Omit filename (or pass "") to choose a CSV on the client. Cancel makes no changes.
% Examples: smloadSDG2042XCSV(); smloadSDG2042XCSV("tones.csv", "SDG2042X_mixed")
arguments
    filename (1, 1) string = ""
    instrumentFriendlyName (1, 1) string {mustBeNonzeroLengthText} = "SDG2042X_mixed"
end

if strlength(filename) == 0
    [file, folder] = uigetfile("*.csv", "Select mixed-tone CSV");
    if isequal(file, 0)
        tones = table();
        return;
    end
    filename = string(fullfile(folder, file));
end
mustBeFile(filename);
tones = readtable(filename, VariableNamingRule = "preserve", TextType = "string");
headers = ["frequency_Hz", "amplitude_Vpp", "phase_deg"];
if width(tones) ~= 3 || ~isequal(sort(string(tones.Properties.VariableNames)), sort(headers))
    error("smloadSDG2042XCSV:InvalidHeaders", "CSV must contain exactly frequency_Hz, amplitude_Vpp, phase_deg.");
end
tones = tones(:, headers);
if height(tones) < 1 || height(tones) > 72 || ...
        ~all(varfun(@isnumeric, tones, OutputFormat = "uniform"))
    error("smloadSDG2042XCSV:InvalidTones", "CSV must contain 1 to 72 numeric tone rows.");
end
values = tones{:,:};
if ~isreal(values) || any(~isfinite(values), "all") || ...
        any(values(:, 1) <= 0) || any(values(:, 2) < 0) || ...
        any(~ismember(values(:, 3), [0 180]))
    error("smloadSDG2042XCSV:InvalidTones", ...
        "Require finite positive frequency, nonnegative amplitude, and phase 0 or 180 degrees.");
end
settings = zeros(72, 4);
settings(1:height(tones), :) = [values(:, [2 3 1]), ones(height(tones), 1)];
smset(instrumentFriendlyName + "_waveform", [reshape(settings.', [], 1); 0]);
end
