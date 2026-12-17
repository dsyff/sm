function runValue = smrunNextAvailableRunNumber(dataDir, candidate)
%SMRUNNEXTAVAILABLERUNNUMBER Find the next unused run number.
%
%   Returns [] when the remaining numbers through 999 are all taken.

    if nargin < 2 || isnan(candidate)
        error('smrun:InvalidCandidate', 'Candidate run number must be provided.');
    end

    candidates = round(double(candidate)):999;
    runValue = candidates(find(~smrunHasCollision(dataDir, candidates), 1));
end


