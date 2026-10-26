function info = slackNotificationSource(source)
% Capture the sending session without querying instrument hardware.
info = struct("username", string(getenv("USERNAME")), ...
    "mainScript", "Command Window", "cryostat", "Unknown");

% Keep the outermost user file, excluding SM internals and MATLAB's run wrapper.
stack = dbstack("-completenames");
files = string({stack.file});
codeRoot = string(fileparts(fileparts(mfilename("fullpath"))));
caller = find(~startsWith(files, codeRoot + filesep, IgnoreCase = true) & ...
    ~startsWith(files, string(matlabroot) + filesep, IgnoreCase = true), 1, "last");
if ~isempty(caller)
    [~, name, extension] = fileparts(files(caller));
    info.mainScript = name + extension;
end

if isa(source, "instrumentRackRecipe")
    classes = string({source.instrumentSteps.className});
else
    instruments = source.instrumentTable.instruments(~source.instrumentTable.virtual);
    classes = strings(size(instruments));
    for k = 1:numel(instruments)
        classes(k) = string(class(instruments(k)));
    end
end
cryostats = [ ...
    "instrument_Montana1", "Montana 1"; ...
    "instrument_Montana2", "Montana 2"; ...
    "instrument_attoDRY2100", "attoDRY"; ...
    "instrument_OptiCool", "OptiCool"; ...
    "instrument_4GMPS", "Cmag"; ...
    "instrument_strainController", "Strain controller"; ...
    "instrument_MPMS3", "MPMS3"; ...
    "instrument_fournine", "FourNine"];
labels = cryostats(ismember(cryostats(:, 1), classes), 2);
if ~isempty(labels)
    info.cryostat = strjoin(labels, ", ");
end
end
