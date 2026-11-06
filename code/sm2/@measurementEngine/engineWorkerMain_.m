function engineWorkerMain_(engineToClient, recipe, workerFprintfQueue, experimentRootPath, options)
    % Worker process entrypoint: build rack, then serve requests.
    %
    % Notes:
    % - This function must not touch any GUI.
    % - It uses PollableDataQueue only (no Destination).
    arguments
        engineToClient parallel.pool.PollableDataQueue
        recipe (1, 1) instrumentRackRecipe
        workerFprintfQueue (1, 1) parallel.pool.DataQueue
        experimentRootPath (1, 1) string = ""
        options.verbose (1, 1) logical = false
        options.logFile (1, 1) string = ""
    end

    % Mirror experiment root on the engine worker (available to all worker-side code).
    if strlength(experimentRootPath) == 0
        experimentRootPath = string(getenv("SM_EXPERIMENT_ROOT"));
    end
    if strlength(experimentRootPath) == 0
        experimentRootPath = string(pwd);
    end
    experimentContext.setExperimentRootPath(experimentRootPath);
    experimentContext.setFprintfRelay(workerFprintfQueue, "engine");

    verbose = options.verbose;
    logFile = options.logFile;
    fid = -1;
    if verbose
        if strlength(logFile) == 0
            error("measurementEngine:WorkerLogMissingFile", "Worker verbose logging requires logFile.");
        end
        [fid, msg] = fopen(char(logFile), "a");
        if fid < 0
            error("measurementEngine:WorkerLogOpenFailed", "Failed to open worker log file. %s", msg);
        end
        cleaner = onCleanup(@() fclose(fid));
    end

    function wlog(msg)
        if ~verbose || fid < 0
            return;
        end
        try
            ts = char(datetime("now", "Format", "yyyy-MM-dd HH:mm:ss.SSS"));
            experimentContext.print(fid, "%s %s\n", ts, char(msg));
            fflush(fid);
        catch
        end
    end

    keepAlive = true;
    clientToEngine = parallel.pool.PollableDataQueue;
    scanControlToEngine = parallel.pool.PollableDataQueue;

    if verbose
        wlog("engine worker starting. logFile=" + logFile);
    end
    send(engineToClient, struct( ...
        "type", "engineReady", ...
        "clientToEngine", clientToEngine, ...
        "scanControlToEngine", scanControlToEngine));

    try
        % Provide a generic "spawn on client" API for worker-side code.
        % Instruments that need additional workers can call requestWorkerSpawn(...).
        rack = measurementEngine.buildRackFromRecipe_(recipe, @spawnOnClient);

        % Publish channel metadata back to client.
        if verbose
            wlog("rackReady channels=" + height(rack.channelTable));
        end
        send(engineToClient, struct( ...
            "type", "rackReady", ...
            "instrumentFriendlyNames", rack.instrumentTable.instrumentFriendlyNames(:), ...
            "channelFriendlyNames", rack.channelTable.channelFriendlyNames(:), ...
            "channelSizes", double(rack.channelTable.channelSizes(:))));

    catch ME
        if verbose
            wlog("rackReady failed: " + ME.identifier + " " + ME.message);
        end
        send(engineToClient, struct("type", "rackReady", "instrumentFriendlyNames", string.empty(0, 1), ...
            "channelFriendlyNames", string.empty(0, 1), "channelSizes", double.empty(0, 1), ...
            "ok", false, "error", measurementEngine.serializeException_(ME)));
        return;
    end

    % Serve basic requests.
    while keepAlive
        if clientToEngine.QueueLength == 0
            pause(1E-6);
            continue;
        end

        msg = poll(clientToEngine);
        if ~isstruct(msg) || ~isfield(msg, "type")
            continue;
        end

        switch msg.type
            case "shutdown"
                if verbose
                    wlog("recv shutdown");
                end
                keepAlive = false;

            case "run"
                currentRunRequestId = msg.requestId;
                currentRunScanObj = msg.scan;
                if verbose
                    wlog("recv run " + currentRunRequestId + " mode=" + currentRunScanObj.mode + " name=" + currentRunScanObj.name);
                end
                ok = true;
                err = [];
                completed = false;
                stopContextCleanup = onCleanup(@() experimentContext.setScanStopHandler([]));
                try
                    if ~isa(currentRunScanObj, "measurementScan")
                        error("measurementEngine:InvalidScan", "run expects a measurementScan.");
                    end
                    currentRunScanObj.loops = measurementScan.normalizeLoopRanges(currentRunScanObj.loops);

                    mode = currentRunScanObj.mode;
                    experimentContext.setScanStopHandler(@sendScanStopRequest);
                    logCore = [];
                    if verbose
                        logCore = @wlog;
                    end
                    if mode == "safe"
                        [~, stopped] = measurementEngine.runSafeScanCore_(rack, currentRunScanObj, scanControlToEngine, engineToClient, currentRunRequestId, logCore);
                        completed = ~stopped;
                    elseif mode == "turbo"
                        snapshotInterval = seconds(0.2);
                        if isfield(msg, "snapshotInterval") && ~isempty(msg.snapshotInterval)
                            snapshotInterval = msg.snapshotInterval;
                            if ~isduration(snapshotInterval)
                                snapshotInterval = seconds(double(snapshotInterval));
                            end
                        end
                        if ~(isduration(snapshotInterval) && isfinite(seconds(snapshotInterval)) && snapshotInterval > seconds(0))
                            error("measurementEngine:InvalidTurboInterval", "Invalid snapshotInterval for turbo mode.");
                        end
                        [~, stopped] = measurementEngine.runTurboScanCore_(rack, currentRunScanObj, scanControlToEngine, engineToClient, currentRunRequestId, snapshotInterval, logCore);
                        completed = ~stopped;
                    else
                        error("measurementEngine:InvalidMode", "Unknown scan mode %s.", mode);
                    end

                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end

                clear stopContextCleanup;

                send(engineToClient, struct( ...
                    "type", "runDone", ...
                    "requestId", currentRunRequestId, ...
                    "ok", ok, ...
                    "completed", completed, ...
                    "error", err));
                if verbose
                    wlog("send runDone " + currentRunRequestId + " ok=" + ok);
                end

            case "eval"
                requestId = msg.requestId;
                if verbose
                    wlog("recv eval " + requestId);
                end
                ok = true;
                err = [];
                out = [];
                outputMode = "value";
                try
                    nOut = 0;
                    if isfield(msg, "nOut") && ~isempty(msg.nOut)
                        nOut = double(msg.nOut);
                    end
                    if ~(isscalar(nOut) && isfinite(nOut) && nOut >= 0 && mod(nOut, 1) == 0)
                        error("measurementEngine:InvalidEvalNOut", "nOut must be a nonnegative integer.");
                    end
                    if isfield(msg, "outputMode") && strlength(string(msg.outputMode)) > 0
                        outputMode = string(msg.outputMode);
                    end
                    if ~any(outputMode == ["value", "display"])
                        error("measurementEngine:InvalidEvalOutputMode", "outputMode must be value or display.");
                    end
                    if nOut > 0
                        out = evalin("base", char(msg.code));
                        if outputMode == "display" || ~measurementEngine.isEvalOutputValueSerializable_(out)
                            out = measurementEngine.evalOutputDisplayText_(out);
                            outputMode = "display";
                        end
                    else
                        evalin("base", char(msg.code));
                    end
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                    out = [];
                end
                reply = struct();
                reply.type = "evalDone";
                reply.requestId = requestId;
                reply.ok = ok;
                reply.output = out;
                reply.outputMode = outputMode;
                reply.error = err;
                try
                    send(engineToClient, reply);
                catch ME
                    if verbose
                        wlog("send evalDone failed " + requestId + ": " + ME.identifier + " " + ME.message);
                    end
                    safeReply = struct("type", "evalDone", ...
                        "requestId", requestId, ...
                        "ok", false, ...
                        "output", [], ...
                        "outputMode", "value", ...
                        "error", measurementEngine.serializeException_(ME));
                    try
                        send(engineToClient, safeReply);
                    catch ME2
                        if verbose
                            wlog("send safe evalDone failed " + requestId + ": " + ME2.identifier + " " + ME2.message);
                        end
                        rethrow(ME2);
                    end
                end

            case "rackDisp"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackDisp " + requestId);
                end
                ok = true;
                err = [];
                text = "";
                try
                    text = string(formattedDisplayText(rack));
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackDispDone", "requestId", requestId, "ok", ok, "text", text, "error", err));

            case "rackEditInfo"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackEditInfo " + requestId);
                end
                ok = true;
                err = [];
                info = table( ...
                    Size = [0, 7], ...
                    VariableTypes = ["string", "string", "double", "cell", "cell", "cell", "cell"], ...
                    VariableNames = ["instrumentFriendlyName", "channelFriendlyName", "channelSize", "rampRates", "rampThresholds", "softwareMins", "softwareMaxs"]);
                try
                    info = rack.getRackInfoForEditing();
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackEditInfoDone", "requestId", requestId, "ok", ok, "info", info, "error", err));

            case "rackEditPatch"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackEditPatch " + requestId);
                end
                ok = true;
                err = [];
                try
                    if isfield(msg, "patch") && isa(msg.patch, "instrumentRackEditPatch")
                        experimentContext.print("rackEditPatch received (%s): %d row(s).", requestId, msg.patch.numEntries());
                    else
                        payloadClass = "missing";
                        if isfield(msg, "patch")
                            payloadClass = class(msg.patch);
                        end
                        experimentContext.print("rackEditPatch received invalid payload (%s): %s.", requestId, payloadClass);
                    end
                    if ~isfield(msg, "patch") || ~isa(msg.patch, "instrumentRackEditPatch")
                        error("measurementEngine:InvalidRackEditPatch", ...
                            "rackEditPatch expects a scalar instrumentRackEditPatch payload.");
                    end
                    rack.applyRackEditPatch(msg.patch);
                    experimentContext.print("rackEditPatch applied (%s).", requestId);
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                    experimentContext.print("rackEditPatch failed (%s): %s", requestId, ME.message);
                end
                send(engineToClient, struct("type", "rackEditPatchDone", "requestId", requestId, "ok", ok, "error", err));

            case "rackGet"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackGet " + requestId);
                end
                ok = true;
                err = [];
                values = [];
                try
                    values = rack.rackGet(string(msg.channelNames));
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackGetDone", "requestId", requestId, "ok", ok, "values", values, "error", err));

            case "rackSetWrite"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackSetWrite " + requestId);
                end
                ok = true;
                err = [];
                try
                    rack.rackSetWrite(string(msg.channelNames), double(msg.values));
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackSetWriteDone", "requestId", requestId, "ok", ok, "error", err));

            case "rackSetCheck"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackSetCheck " + requestId);
                end
                ok = true;
                err = [];
                TF = false;
                try
                    TF = logical(rack.rackSetCheck(string(msg.channelNames)));
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackSetCheckDone", "requestId", requestId, "ok", ok, "TF", TF, "error", err));

            case "rackSet"
                requestId = msg.requestId;
                if verbose
                    wlog("recv rackSet " + requestId);
                end
                ok = true;
                err = [];
                try
                    channelNames = string(msg.channelNames);
                    rack.rackSetWrite(channelNames, double(msg.values));
                    while ~rack.rackSetCheck(channelNames)
                        pause(1E-6);
                    end
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "rackSetDone", "requestId", requestId, "ok", ok, "error", err));

            case "instrumentPropertyGet"
                requestId = msg.requestId;
                ok = true;
                err = [];
                value = [];
                try
                    value = rack.getInstrumentProperty(string(msg.instrumentName), string(msg.propertyName));
                    if ~measurementEngine.isEvalOutputValueSerializable_(value)
                        error("instrumentRack:PropertyNotSerializable", ...
                            "Property read failed: property ""%s"" cannot be returned to the client.", string(msg.propertyName));
                    end
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "instrumentPropertyGetDone", ...
                    "requestId", requestId, "ok", ok, "value", value, "error", err));

            case "instrumentPropertiesGet"
                requestId = msg.requestId;
                ok = true;
                err = [];
                properties = table();
                try
                    properties = rack.getInstrumentProperties(string(msg.instrumentName));
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "instrumentPropertiesGetDone", ...
                    "requestId", requestId, "ok", ok, "properties", properties, "error", err));

            case "instrumentPropertySet"
                requestId = msg.requestId;
                ok = true;
                err = [];
                try
                    rack.setInstrumentProperty(string(msg.instrumentName), string(msg.propertyName), msg.value);
                catch ME
                    ok = false;
                    err = measurementEngine.serializeException_(ME);
                end
                send(engineToClient, struct("type", "instrumentPropertySetDone", ...
                    "requestId", requestId, "ok", ok, "error", err));

            otherwise
                % ignore unknown
        end
    end

    function fut = spawnOnClient(requestedBy, fcn, nOut, varargin)
        if nargin < 1 || strlength(string(requestedBy)) == 0
            requestedBy = string(func2str(fcn));
        else
            requestedBy = string(requestedBy);
        end
        if verbose
            wlog("spawnOnClient " + requestedBy + " -> " + func2str(fcn));
        end

        requestId = measurementEngine.nextRequestId_();
        send(engineToClient, struct( ...
            "type", "parfeval", ...
            "requestId", requestId, ...
            "requestedBy", string(requestedBy), ...
            "fcn", fcn, ...
            "nOut", nOut, ...
            "args", {varargin}));
        fut = [];

        startTime = datetime("now");
        timeout = minutes(2);
        while true
            if clientToEngine.QueueLength > 0
                msg2 = poll(clientToEngine);
                if isstruct(msg2) && isfield(msg2, "type")
                    msgType2 = msg2.type;
                    if msgType2 == "shutdown"
                        error("measurementEngine:ParfevalCancelled", "Engine worker is shutting down.");
                    end
                    if msgType2 == "parfevalDone" && isfield(msg2, "requestId") && msg2.requestId == requestId
                        if isfield(msg2, "ok") && ~logical(msg2.ok)
                            error("measurementEngine:ParfevalFailed", "%s", msg2.error.message);
                        end
                        if isfield(msg2, "state") && msg2.state == "queued"
                            error("measurementEngine:ParfevalQueued", ...
                                "Worker spawn request was queued. Increase numWorkersRequested in the recipe (pool size) and restart the engine.");
                        end
                        return;
                    end
                end
            end
            assert(datetime("now") - startTime < timeout, "measurementEngine:ParfevalTimeout", "Timed out waiting for parfevalDone.");
            pause(1E-6);
        end
    end

    function sendScanStopRequest(message)
        send(engineToClient, struct("type", "scanStopRequested", ...
            "requestId", currentRunRequestId, "message", string(message)));
    end

end

