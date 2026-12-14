function [dataOut, scanForSave, plotState, pendingClose] = runWorkerCore_(obj, scanObj, tempFile)
    % Runs a scan on the engine worker and keeps the save copy on the client.

    scanForSave = scanObj.toSaveStruct();
    scanForSave.isComplete = false;
    scanForSave.stopRequested = false;
    scanForSave.stopMessage = "";

    layout = measurementEngine.computeFlatDataLayout_(scanObj);
    dataFlat = measurementEngine.initializeFlatData_(layout);

    saveLI = double(scanObj.saveloop);
    if ~(isfinite(saveLI) && saveLI >= 1 && mod(saveLI, 1) == 0)
        error("measurementEngine:InvalidSaveLoop", "saveloop must be a positive integer loop index.");
    end
    saveMinInterval_s = seconds(scanObj.saveMinInterval);
    if ~(isfinite(saveMinInterval_s) && saveMinInterval_s > 0)
        error("measurementEngine:InvalidSaveMinInterval", "saveMinInterval must be a finite, positive duration.");
    end

    [figHandle, plotState] = obj.initLiveFigure_(scanObj, scanForSave);
    pendingClose = false;
    runId = "";
    runSent = false;

    set(figHandle, "CloseRequestFcn", @onClose);

    function onClose(~, ~)
        if ~obj.isScanInProgress
            try
                set(figHandle, "CloseRequestFcn", "closereq");
                delete(figHandle);
            catch
            end
            return;
        end
        selection = questdlg("Stop the scan and close this figure?", "Closing", "Stop", "Cancel", "Cancel");
        if selection ~= "Stop"
            return;
        end
        pendingClose = true;
        obj.requestScanStop("Scan stopped after a close request for the scan figure.");
    end

    function pumpUi(fullDraw)
        if fullDraw
            drawnow;
        else
            drawnow limitrate;
        end
        lastUiPumpTic = tic;
        if isempty(figHandle) || ~ishandle(figHandle)
            return;
        end
        try
            current_char = get(figHandle, "CurrentCharacter");
        catch
            return;
        end
        if isequal(current_char, char(27))
            set(figHandle, "CurrentCharacter", char(0));
            obj.requestScanStop("Scan stopped with Escape.");
        end
    end

    function applyDataDirty(channelIdx, flatIdx, values)
        channelIdx = double(channelIdx(:));
        flatIdx = double(flatIdx(:));
        values = double(values(:));
        if isempty(values)
            return;
        end
        chans = unique(channelIdx(:).');
        for ch = chans
            mask = channelIdx == ch;
            dataFlat{ch}(flatIdx(mask)) = values(mask);
        end
    end

    function applyTurboPlotDirty(msg)
        if isempty(plotState.disp) || isappdata(figHandle, "smSceneFailed")
            return;
        end
        if isfield(msg, "resetDispIdx") && ~isempty(msg.resetDispIdx)
            plotState = measurementEngine.resetSweepPlots_(plotState, msg.resetDispIdx);
        end

        if ~isfield(msg, "plotDispIdx") || isempty(msg.plotDispIdx)
            return;
        end
        plotDispIdx = double(msg.plotDispIdx(:));
        plotX = double(msg.plotX(:));
        plotY = double(msg.plotY(:));
        plotValues = double(msg.plotValues(:));
        for k = unique(plotDispIdx(:).')
            if k < 1 || k > numel(plotState.disp)
                continue;
            end
            mask = plotDispIdx == k;
            if plotState.disp(k).dim == 2 && plotState.yLoop(k) > 0
                z = plotState.twoDData{k};
                lin = sub2ind(size(z), plotY(mask), plotX(mask));
                z(lin) = plotValues(mask);
                plotState.twoDData{k} = z;
                set(plotState.handles(k), CData=z, AlphaData=~isnan(z));
            else
                plotState.lineLength(k) = measurementEngine.updateSweepLine_( ...
                    plotState.handles(k), plotState.lineLength(k), plotX(mask), plotValues(mask));
            end
        end
    end

    enableTemp = numel(scanObj.loops) > 1 && strlength(tempFile) > 0;
    lastTempSaveTic = [];
    function maybeSaveTemp(saveLoopHit)
        if ~enableTemp || ~saveLoopHit
            return;
        end
        if ~isempty(lastTempSaveTic) && toc(lastTempSaveTic) < saveMinInterval_s
            return;
        end
        try
            savePayload = struct();
            savePayload.scan = scanForSave;
            savePayload.data = measurementEngine.reshapeFlatData_(dataFlat, layout);
            save(tempFile, "-struct", "savePayload");
            lastTempSaveTic = tic;
        catch
        end
    end

    try
        runId = obj.nextRequestId_();
        obj.activeRunRequestId = runId;
        if obj.scanStopRequested
            obj.safeSendScanControl_(struct("type", "stop", "requestId", runId, "message", obj.scanStopMessage));
        end
        obj.secondaryStopForwardedRunId = "";
        scanStart = datetime("now");
        scanForSave.startTime = scanStart;
        scanObj = obj.prepareScanConstants_(scanObj);
        scanForSave.consts = scanObj.consts;
        msg = struct("type", "run", "requestId", runId, "scan", scanObj);
        if scanObj.mode == "turbo"
            snapshotInterval = obj.turboSnapshotInterval;
            if ~(isduration(snapshotInterval) && isfinite(seconds(snapshotInterval)) && snapshotInterval > seconds(0))
                error("measurementEngine:InvalidTurboInterval", "turboSnapshotInterval must be a finite, positive duration.");
            end
            msg.snapshotInterval = snapshotInterval;
        end
        obj.activeRunPhase = "acquiring";
        obj.safeSendToEngine_(msg);
        runSent = true;
        obj.logClient_("run started " + runId + " mode=" + scanObj.mode + " name=" + scanObj.name);

        gotAnyData = false;
        nextWaitLogTime = datetime("now") + seconds(2);
        sentFirstAck = false;
        uiInterval = 0.05;
        lastUiPumpTic = tic;

        done = false;
        runComplete = false;
        fut = obj.engineWorkerFuture_();
        while ~done
            if ~isempty(obj.engineToClientBacklog)
                backlog = obj.engineToClientBacklog;
                obj.engineToClientBacklog = cell(1, 0);
                for i = 1:numel(backlog)
                    handleEngineMessage(backlog{i});
                    if done
                        break;
                    end
                end
            end

            if done
                break;
            end

            % Wake on incoming data or when the UI needs to service callbacks.
            [msg, received] = poll(obj.engineToClient, max(0, uiInterval - toc(lastUiPumpTic)));
            if received
                handleEngineMessage(msg);
            end
            if toc(lastUiPumpTic) >= uiInterval
                pumpUi(false);
            end

            if ~gotAnyData && obj.verboseClient && datetime("now") >= nextWaitLogTime
                obj.logClient_("waiting for worker messages " + runId + " qlen=" + obj.engineToClient.QueueLength);
                nextWaitLogTime = datetime("now") + seconds(2);
            end

            if ~done && ~isempty(fut) && isprop(fut, "State") && fut.State ~= "running"
                error("measurementEngine:EngineWorkerFailed", "Engine worker failed during run. State: %s", fut.State);
            end
        end

        pumpUi(false); % Dispatch a stop already queued when runDone arrived.
        scanEnd = datetime("now");
        scanForSave.startTime = scanStart;
        scanForSave.endTime = scanEnd;
        scanForSave.duration = scanEnd - scanStart;
        if obj.scanStopRequested && ~scanForSave.stopRequested
            scanForSave.stopRequested = true;
            scanForSave.stopMessage = obj.scanStopMessage;
        end
        scanForSave.isComplete = runComplete && ~scanForSave.stopRequested;
        dataOut = measurementEngine.reshapeFlatData_(dataFlat, layout);
        obj.activeRunRequestId = "";
        obj.secondaryStopForwardedRunId = "";
    catch ME
        if runSent
            try
                obj.safeSendScanControl_(struct( ...
                    "type", "stop", "requestId", runId, ...
                    "message", "Scan stopped after a client error: " + string(ME.message), ...
                    "abort", true));
            catch
            end
        end
        obj.activeRunRequestId = "";
        obj.secondaryStopForwardedRunId = "";
        try
            set(figHandle, "CloseRequestFcn", "closereq");
            delete(figHandle);
        catch
        end
        rethrow(ME);
    end

    function handleEngineMessage(msg)
        if ~isstruct(msg) || ~isfield(msg, "type")
            return;
        end

        msgType = msg.type;
        if msgType == "parfeval"
            obj.handleEngineToClientMessage_(msg);
            return;
        end

        if ~isfield(msg, "requestId")
            return;
        end
        if msg.requestId ~= runId
            if any(string(msgType) == ["safePoint", "sweepReset", "turboDirty", "scanStopRequested", "runDone"])
                return;
            end
            obj.engineToClientBacklog{end+1} = msg;
            return;
        end

        if msgType == "sweepReset"
            plotState = measurementEngine.resetSweepPlots_(plotState, msg.resetDispIdx);
            pumpUi(false);
            return;
        end

        if msgType == "safePoint"
            if ~gotAnyData
                gotAnyData = true;
                obj.logClient_("received first safePoint " + runId);
            end
            if isfield(msg, "channelIdx")
                applyDataDirty(msg.channelIdx, msg.flatIdx, msg.values);
            end
            loopIdx = double(msg.loopIdx);
            count = double(msg.count(:)).';
            plotValues = double(msg.plotValues(:));
            plotState = obj.applySafePlotUpdate_(plotState, loopIdx, count, plotValues);
            maybeSaveTemp(loopIdx == saveLI);
            if ~isappdata(figHandle, "smSceneFailed")
                pumpUi(true);
            end
            if ~sentFirstAck && obj.verboseClient
                sentFirstAck = true;
                obj.logClient_("send first ack " + runId);
            end
            obj.safeSendScanControl_(struct("type", "ack", "requestId", runId));
            return;
        end

        if msgType == "turboDirty"
            if ~gotAnyData
                gotAnyData = true;
                obj.logClient_("received first turboDirty " + runId);
            end
            applyDataDirty(msg.channelIdx, msg.flatIdx, msg.values);
            applyTurboPlotDirty(msg);
            maybeSaveTemp(isfield(msg, "saveLoopHit") && logical(msg.saveLoopHit));
            pumpUi(false);
            if isfield(msg, "seq")
                obj.safeSendScanControl_(struct("type", "turboReady", "requestId", runId, "seq", msg.seq));
            end
            return;
        end

        if msgType == "scanStopRequested"
            if ~scanForSave.stopRequested
                scanForSave.stopRequested = true;
                scanForSave.stopMessage = string(msg.message);
            end
            experimentContext.print("Engine worker requested scan stop: %s", scanForSave.stopMessage);
            return;
        end

        if msgType == "runDone"
            if isfield(msg, "ok") && ~logical(msg.ok)
                obj.throwRemoteError_(msg);
            end
            runComplete = isfield(msg, "completed") && logical(msg.completed);
            obj.logClient_("runDone ok " + runId);
            done = true;
        end
    end
end

