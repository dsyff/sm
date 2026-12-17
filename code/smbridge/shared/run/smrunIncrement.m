function nextValue = smrunIncrement(runValue, launchPath, expectedRevision)
%SMRUNINCREMENT Compute the next number and, for an engine run, publish it.

    if nargin < 1 || isempty(runValue) || isnan(runValue)
        nextValue = NaN;
        return;
    end

    runValue = mod(round(double(runValue)), 1000);
    nextValue = runValue + 1;
    if runValue == 999
        nextValue = 1;
    end
    if nargin < 3, return; end

    % Respect a path or number chosen by the operator during this scan.
    if runValue == 999 && strcmp(smdatapathGetState(), launchPath)
        [~, revision] = smrunGetState();
        if revision ~= expectedRevision, return; end
        smdatapathStartNextFolder(launchPath);
    end
    smrunUpdateGlobalState("engine", nextValue, expectedRevision);
end


