classdef measurementScan
    % Self-contained scan description for measurementEngine.
    %
    % This object is serializable and can be sent to a worker engine.
    % It is NOT responsible for plotting, but it records plot selections so the
    % engine can decide what data to send to the client.

    properties
        name (1, 1) string = ""
        comments = []

        % Filled by measurementEngine at run time.
        startTime (1, 1) datetime = NaT
        endTime (1, 1) datetime = NaT
        duration (1, 1) duration = seconds(NaN)

        % Legacy-style constants struct array with fields:
        %   setchan (char/string or legacy scalar cellstr), val (double), set (logical/double)
        consts (1, :) struct = struct("setchan", {}, "val", {}, "set", {})
        % Same row contract as consts; applied after a scan finishes or is canceled.
        finish (1, :) struct = struct("setchan", {}, "val", {}, "set", {})
        % Internal run-time flag: true when scan startup already applied
        % set constants and refreshed get constants for this scan instance.
        constsPrepared (1, 1) logical = false

        % Loop definitions (struct array). Required fields:
        %   npoints (double)
        %   getchan (string row/col) - VECTOR channel friendly names
        %   setchan (string row/col) - PURE scalar channel friendly names
        %   setchanranges (cell row) - one numeric [start end] pair per set channel.
        loops (1, :) struct = struct([])

        % Loop index used for temp-save checks.
        saveloop (1, 1) double {mustBePositive, mustBeInteger} = 2

        % Minimum time between temp saves.
        saveMinInterval (1, 1) duration = minutes(10)

        % Display selections (legacy scan.disp struct array)
        disp (1, :) struct = struct("loop", {}, "channel", {}, "dim", {}, "name", {})

        figure (1, 1) double = NaN

        mode (1, 1) string {mustBeMember(mode, ["safe", "turbo"])} = "safe"

        % Scalar get-channel names per loop (cell array of string columns).
        scalarGetNamesByLoop (1, :) cell = cell(1, 0)

        % Scalar get-channel names in the save-data order (column).
        flatScalarGetNames (:, 1) string = string.empty(0, 1)

        % Scalar plot channel names (1 per disp entry, column).
        plotScalarNames (:, 1) string = string.empty(0, 1)
    end

    methods (Static)
        function shape = subplotShape(count)
            count = max(1, count);
            cols = ceil(sqrt(count));
            shape = [ceil(count / cols), cols];
        end

        function idx = displayChannel(entry, names, loops)
            % A record edit can shift scalar indices. Repeated names also need the acquisition loop.
            idx = [];
            channel = [];
            name = strings(0, 1);
            if isfield(entry, "channel")
                channel = entry.channel;
            end
            if isfield(entry, "name")
                name = string(entry.name);
                name = name(~ismissing(name) & strlength(name) > 0);
            end
            if isempty(name) && (ischar(channel) || isstring(channel))
                name = string(channel);
            end
            hasIndex = isnumeric(channel) && isscalar(channel) && channel >= 1 ...
                && channel <= numel(names) && channel == fix(channel);
            if isempty(name) && hasIndex
                idx = double(channel);
                return;
            end
            if ~isscalar(name), return; end

            matches = find(names == name);
            if numel(matches) > 1 && isfield(entry, "loop") && isscalar(entry.loop)
                isImage = isfield(entry, "dim") && isequal(entry.dim, 2);
                matches = matches(loops(matches) == entry.loop - isImage);
            end
            if isscalar(matches)
                idx = matches;
            elseif hasIndex && any(matches == channel)
                idx = double(channel);
            end
        end

        function obj = fromStruct(scan, channelSizeFcn, mode)
            arguments
                scan (1, 1) struct
                channelSizeFcn (1, 1) function_handle
                mode (1, 1) string {mustBeMember(mode, ["safe", "turbo"])} = "safe"
            end

            if ~isfield(scan, "loops") || ~isstruct(scan.loops)
                error("measurementScan:UnsupportedScanFormat", "scan.loops must be a struct array.");
            end

            obj = measurementScan();
            obj.mode = mode;

            if isfield(scan, "name")
                obj.name = string(scan.name);
            end
            if isfield(scan, "comments")
                obj.comments = scan.comments;
            end
            if isfield(scan, "figure")
                obj.figure = double(scan.figure);
            end
            if isfield(scan, "startTime")
                try
                    obj.startTime = datetime(scan.startTime);
                catch
                end
            end
            if isfield(scan, "endTime")
                try
                    obj.endTime = datetime(scan.endTime);
                catch
                end
            end
            if isfield(scan, "duration")
                try
                    d = scan.duration;
                    if isduration(d)
                        obj.duration = d;
                    else
                        obj.duration = seconds(double(d));
                    end
                catch
                end
            end

            if isfield(scan, "consts") && ~isempty(scan.consts)
                obj.consts = measurementScan.normalizeConsts(scan.consts);
            end
            if isfield(scan, "finish") && ~isempty(scan.finish)
                obj.finish = measurementScan.normalizeConsts(scan.finish, "scan.finish");
            end

            loops = measurementScan.normalizeLoopRanges(scan.loops);
            nloops = numel(loops);

            % Normalize saveloop to a single loop index.
            if ~isfield(scan, "saveloop") || isempty(scan.saveloop)
                obj.saveloop = min(2, max(1, nloops));
            else
                saveLoop = double(scan.saveloop);
                if ~(isscalar(saveLoop) && isfinite(saveLoop) && saveLoop >= 1 && mod(saveLoop, 1) == 0)
                    error("measurementScan:InvalidSaveLoop", "saveloop must be a positive integer loop index.");
                end
                obj.saveloop = saveLoop;
            end

            if ~isfield(scan, "saveMinInterval") || isempty(scan.saveMinInterval)
                obj.saveMinInterval = minutes(10);
            else
                saveMinInterval = scan.saveMinInterval;
                if ~isduration(saveMinInterval)
                    saveMinInterval = seconds(double(saveMinInterval));
                end
                if ~(isscalar(saveMinInterval) && isfinite(seconds(saveMinInterval)) && saveMinInterval > seconds(0))
                    error("measurementScan:InvalidSaveMinInterval", ...
                        "saveMinInterval must be a finite, positive duration.");
                end
                obj.saveMinInterval = saveMinInterval;
            end

            obj.loops = loops;

            % Normalize loops fields and convert timing to duration.
            for loopIdx = 1:nloops
                loopDef = obj.loops(loopIdx);

                if ~isfield(loopDef, "getchan") || isempty(loopDef.getchan)
                    loopDef.getchan = string.empty(0, 1);
                else
                    loopDef.getchan = string(loopDef.getchan);
                    if isrow(loopDef.getchan)
                        loopDef.getchan = loopDef.getchan.';
                    end
                end

                if ~isfield(loopDef, "setchan") || isempty(loopDef.setchan)
                    loopDef.setchan = string.empty(0, 1);
                else
                    loopDef.setchan = string(loopDef.setchan);
                    if isrow(loopDef.setchan)
                        loopDef.setchan = loopDef.setchan.';
                    end
                end

                % startwait / waittime are stored as duration.
                if ~isfield(loopDef, "startwait") || isempty(loopDef.startwait)
                    loopDef.startwait = seconds(0);
                elseif ~isduration(loopDef.startwait)
                    loopDef.startwait = seconds(double(loopDef.startwait));
                end

                if ~isfield(loopDef, "waittime") || isempty(loopDef.waittime)
                    loopDef.waittime = seconds(0);
                elseif ~isduration(loopDef.waittime)
                    loopDef.waittime = seconds(double(loopDef.waittime));
                end
                % Assign updated fields back without struct replacement, to
                % avoid "dissimilar structures" errors when adding new fields.
                obj.loops(loopIdx).npoints = loopDef.npoints;
                obj.loops(loopIdx).getchan = loopDef.getchan;
                obj.loops(loopIdx).setchan = loopDef.setchan;
                obj.loops(loopIdx).startwait = loopDef.startwait;
                obj.loops(loopIdx).waittime = loopDef.waittime;
            end

            % Expand scalar get channel names for saving/plotting.
            scalarByLoop = cell(1, nloops);
            flatScalar = strings(0, 1);
            for loopIdx = 1:nloops
                getNames = obj.loops(loopIdx).getchan;
                loopScalar = strings(0, 1);
                for nameIdx = 1:numel(getNames)
                    chanName = getNames(nameIdx);
                    chanSize = channelSizeFcn(chanName);
                    if ~(isnumeric(chanSize) && isscalar(chanSize) && isfinite(chanSize) && chanSize >= 1)
                        error("measurementScan:InvalidChannelSize", "channelSizeFcn returned invalid size for %s.", chanName);
                    end
                    if chanSize > 1
                        for vecIdx = 1:chanSize
                            scalarName = chanName + "_" + vecIdx;
                            loopScalar(end+1, 1) = scalarName;
                            flatScalar(end+1, 1) = scalarName;
                        end
                    else
                        loopScalar(end+1, 1) = chanName;
                        flatScalar(end+1, 1) = chanName;
                    end
                end
                scalarByLoop{loopIdx} = loopScalar;
            end
            obj.scalarGetNamesByLoop = scalarByLoop;
            obj.flatScalarGetNames = flatScalar;

            if isfield(scan, "disp") && ~isempty(scan.disp)
                obj.disp = scan.disp;
                loopByChannel = repelem(1:nloops, cellfun(@numel, scalarByLoop));
                plotNames = strings(numel(obj.disp), 1);
                for dispIdx = 1:numel(obj.disp)
                    idx = measurementScan.displayChannel(obj.disp(dispIdx), flatScalar, loopByChannel);
                    if isempty(idx)
                        error("measurementScan:InvalidDispChannel", ...
                            "disp(%d) must identify one recorded channel. Check its name, loop and channel index.", dispIdx);
                    end
                    plotNames(dispIdx) = flatScalar(idx);
                    obj.disp(dispIdx).channel = idx;
                    obj.disp(dispIdx).name = plotNames(dispIdx);
                end
                obj.plotScalarNames = plotNames;
            end
        end

        function loops = normalizeLoopRanges(loops)
            % Validate the current scan format; older range schemas are unsupported.
            if ~isstruct(loops) || ~all(isfield(loops, ["npoints", "setchan", "setchanranges"])) || isfield(loops, "rng")
                error("measurementScan:UnsupportedScanFormat", ...
                    "Scan loops require npoints, setchan and setchanranges. The rng field is unsupported.");
            end
            for i = 1:numel(loops)
                n = loops(i).npoints;
                if ~(isnumeric(n) && isreal(n) && isscalar(n) && isfinite(n) && n >= 1 && n == fix(n))
                    error("measurementScan:InvalidPointCount", "Loop %d npoints must be a positive integer.", i);
                end
                nset = numel(string(loops(i).setchan));
                ranges = loops(i).setchanranges;
                if ~iscell(ranges) || numel(ranges) ~= nset
                    error("measurementScan:InvalidLoopRange", ...
                        "Loop %d requires exactly one range per set channel.", i);
                end
                ranges = reshape(ranges, 1, []);
                for j = 1:numel(ranges)
                    r = ranges{j};
                    if ~(isnumeric(r) && isreal(r) && numel(r) == 2 && all(isfinite(r(:))))
                        error("measurementScan:InvalidLoopRange", "Loop %d range %d must contain exactly two finite real endpoints.", i, j);
                    end
                    ranges{j} = double(r(:).');
                end
                loops(i).npoints = double(n);
                loops(i).setchanranges = ranges;
            end
        end

        function points = loopSetpoints(loop)
            n = loop.npoints;
            points = zeros(n, numel(loop.setchanranges));
            for j = 1:numel(loop.setchanranges)
                range = loop.setchanranges{j};
                if n == 1
                    points(:, j) = range(1);
                else
                    points(:, j) = range(1) + (range(2) - range(1)) * (0:n-1).' / (n-1);
                end
            end
        end

        function consts = normalizeConsts(consts, fieldLabel)
            if nargin < 2
                fieldLabel = "scan.consts";
            end
            fieldLabel = char(fieldLabel);
            if isempty(consts)
                consts = struct("setchan", {}, "val", {}, "set", {});
                return;
            end
            if ~isstruct(consts)
                error("measurementScan:InvalidConst", "%s must be a struct array.", fieldLabel);
            end
            if ~isfield(consts, "setchan")
                [consts.setchan] = deal([]);
            end
            if ~isfield(consts, "val")
                [consts.val] = deal([]);
            end
            if ~isfield(consts, "set")
                [consts.set] = deal(1);
            end

            normalized = struct("setchan", {}, "val", {}, "set", {});
            for constIdx = 1:numel(consts)
                rawName = consts(constIdx).setchan;
                if iscell(rawName)
                    if isempty(rawName)
                        continue;
                    end
                    if ~isscalar(rawName)
                        error("measurementScan:InvalidConst", ...
                            "%s(%d).setchan must contain one channel name.", fieldLabel, constIdx);
                    end
                    rawName = rawName{1};
                end
                if isempty(rawName)
                    continue;
                end
                if ~(ischar(rawName) || isstring(rawName))
                    error("measurementScan:InvalidConst", ...
                        "%s(%d).setchan must be a string scalar or character vector.", fieldLabel, constIdx);
                end
                name = strip(string(rawName));
                if ~(isscalar(name) && ~ismissing(name))
                    error("measurementScan:InvalidConst", ...
                        "%s(%d).setchan must be one channel name.", fieldLabel, constIdx);
                end
                if strlength(name) == 0 || name == "none"
                    continue;
                end

                rawVal = consts(constIdx).val;
                if ~(isnumeric(rawVal) && isscalar(rawVal))
                    error("measurementScan:InvalidConst", ...
                        "%s(%d).val must be a numeric scalar.", fieldLabel, constIdx);
                end

                rawSet = consts(constIdx).set;
                if ~((isnumeric(rawSet) || islogical(rawSet)) && isscalar(rawSet))
                    error("measurementScan:InvalidConst", ...
                        "%s(%d).set must be a numeric or logical scalar.", fieldLabel, constIdx);
                end

                normalized(end+1) = struct("setchan", name, "val", double(rawVal), "set", double(rawSet) ~= 0); %#ok<AGROW>
            end
            consts = normalized;
        end
    end

    methods
        function scanStruct = toSaveStruct(obj)
            scanStruct = struct();
            scanStruct.name = char(obj.name);
            scanStruct.comments = obj.comments;
            scanStruct.startTime = obj.startTime;
            scanStruct.endTime = obj.endTime;
            scanStruct.duration = obj.duration;
            scanStruct.consts = obj.consts;
            scanStruct.finish = obj.finish;
            scanStruct.saveloop = obj.saveloop;
            scanStruct.saveMinInterval = seconds(obj.saveMinInterval);
            scanStruct.disp = obj.disp;
            scanStruct.figure = obj.figure;

            loopsOut = measurementScan.normalizeLoopRanges(obj.loops);
            nloops = numel(loopsOut);
            for loopIdx = 1:nloops
                loopDef = loopsOut(loopIdx);

                % Convert scalar-expanded getchan to cellstr row for compatibility.
                scalarNames = strings(0, 1);
                if loopIdx <= numel(obj.scalarGetNamesByLoop)
                    scalarNames = obj.scalarGetNamesByLoop{loopIdx};
                end

                loopDef.getchan = cellstr(scalarNames(:)).';
                loopDef.setchan = cellstr(string(loopDef.setchan(:)).');

                if isfield(loopDef, "waittime") && isduration(loopDef.waittime)
                    loopDef.waittime = seconds(loopDef.waittime);
                end
                if isfield(loopDef, "startwait") && isduration(loopDef.startwait)
                    loopDef.startwait = seconds(loopDef.startwait);
                end

                loopsOut(loopIdx) = loopDef;
            end

            scanStruct.loops = loopsOut;
        end
    end
end
