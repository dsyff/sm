function folder = smdatapathStartNextFolder(dataDir)
%SMDATAPATHSTARTNEXTFOLDER Start a fresh sibling folder after run 999.
    base = regexprep(string(dataDir), "[\\/]+$", "");
    suffix = regexp(base, "_([1-9]\d*)$", "tokens", "once");
    number = 1;
    if ~isempty(suffix)
        number = str2double(suffix(1));
        base = extractBefore(base, strlength(base) - strlength(suffix(1)));
    end

    while true
        number = number + 1;
        folder = base + "_" + number;
        if isfolder(folder) || isfile(folder), continue; end
        [ok, message, id] = mkdir(folder);
        if ~ok
            error("smdatapath:CreateFailed", "Cannot create data folder %s. %s", folder, message);
        end
        if isempty(id), break; end
    end
    smdatapathUpdateGlobalState("engine", folder);
    experimentContext.print("Starting run 001 in %s.", folder);
end
