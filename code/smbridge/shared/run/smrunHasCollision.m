function tf = smrunHasCollision(dataDir, runValue)
%SMRUNHASCOLLISION Check all candidate prefixes in one directory listing.

    if ~isfolder(dataDir)
        tf = false(size(runValue));
        return;
    end

    files = dir(fullfile(dataDir, "*.mat"));
    prefixes = regexpi({files.name}, '^\d{3}(?=_|\.mat$)', 'match', 'once');
    tf = ismember(round(double(runValue)), str2double(prefixes));
end


