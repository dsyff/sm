classdef measurementEngine < handle
    % measurementEngine
    % Client-side orchestrator for measurements and GUIs.
    %
    % Construction modes:
    % - measurementEngine(recipe): rack is built on an engine worker; measurement runs on that worker.
    % - measurementEngine(recipe, singleThreaded=true): recipe is materialized on the client; measurement runs locally.
    % - measurementEngine.fromRack(rack): rack lives on the client; measurement runs locally (single-threaded).

    properties
        turboSnapshotInterval (1, 1) duration = seconds(0.2)
        verboseClient (1, 1) logical = false
    end

    properties (SetAccess = private)
        % "rack" (local) or "recipe" (worker rack)
        constructionMode (1, 1) string {mustBeMember(constructionMode, ["rack", "recipe"])} = "rack"

        experimentRootPath (1, 1) string = ""
        slack_notification_settings (1, 1) struct = struct("webhook", "", "api_token", "", "channel_id", "", "user_id", "", "account_email", "")

        rackLocal instrumentRack = instrumentRack.empty(0, 1)
        recipe instrumentRackRecipe = instrumentRackRecipe.empty(0, 1)

        pool = []

        % Worker engine (recipe mode only)
        clientToEngine parallel.pool.PollableDataQueue = parallel.pool.PollableDataQueue.empty(0, 1)
        scanControlToEngine parallel.pool.PollableDataQueue = parallel.pool.PollableDataQueue.empty(0, 1)
        engineToClient parallel.pool.PollableDataQueue = parallel.pool.PollableDataQueue.empty(0, 1)

        verboseWorker (1, 1) logical = false
        workerLogFile (1, 1) string = ""
        clientLogFile (1, 1) string = ""

        % Rack metadata (recipe mode)
        instrumentFriendlyNames (:, 1) string = string.empty(0, 1)
        channelFriendlyNames (:, 1) string = string.empty(0, 1)
        channelSizes (:, 1) double = double.empty(0, 1)

        % Spawned futures on the client (instrument workers, etc.)
        spawnedFutures (1, :) struct = struct( ...
            "future", {}, ...
            "requestedBy", {}, ...
            "fcn", {}, ...
            "args", {}, ...
            "time", {})

        isScanInProgress (1, 1) logical = false
    end

    properties (SetAccess = private, SetObservable)
        activeRunMode (1, 1) string {mustBeMember(activeRunMode, ["", "safe", "turbo"])} = ""
        activeRunPhase (1, 1) string {mustBeMember(activeRunPhase, ["idle", "startup", "acquiring", "finalizing"])} = "idle"
    end

    properties (Dependent, SetAccess = private)
        % Array of structs with fields:
        % - future: parallel.FevalFuture
        % - purpose: "engine" or instrument friendly name
        workerFutures (1, :) struct
    end

    properties (Access = private)
        engineToClientBacklog (1, :) cell = cell(1, 0)
        workerFprintfQueue = parallel.pool.DataQueue.empty(0, 1)
        workerFprintfListener = []
        workerEventQueue = parallel.pool.DataQueue.empty(0, 1)
        workerEventListener = []
        scanStopRequested (1, 1) logical = false
        scanStopMessage (1, 1) string = ""
        activeRunRequestId (1, 1) string = ""
        secondaryStopForwardedRunId (1, 1) string = ""
        activeScanFigure = []
    end

    methods (Static)
        function obj = fromRack(rack, options)
            arguments
                rack (1, 1) instrumentRack
                options.verboseClient (1, 1) logical = false
                options.clientLogFile (1, 1) string = ""
                options.experimentRootPath (1, 1) string = ""
                options.slack_notification_settings (1, 1) struct = struct("webhook", "", "api_token", "", "channel_id", "", "user_id", "", "account_email", "")
            end

            obj = measurementEngine(instrumentRackRecipe(), ...
                internalDeferInit = true, ...
                verboseClient = options.verboseClient, ...
                clientLogFile = options.clientLogFile, ...
                experimentRootPath = options.experimentRootPath, ...
                slack_notification_settings = options.slack_notification_settings);
            obj.constructionMode = "rack";
            obj.rackLocal = rack;
            obj.recipe = instrumentRackRecipe.empty(0, 1);
            obj.slack_notification_settings.source = slackNotificationSource(rack);
            obj.ensurePoolForLocalRack_();
            obj.rackLocal.flush();
        end
    end

    methods
        function obj = measurementEngine(recipe, options)
            arguments
                recipe (1, 1) instrumentRackRecipe
                options.internalDeferInit (1, 1) logical = false
                options.singleThreaded (1, 1) logical = false
                options.verboseClient (1, 1) logical = false
                options.verboseWorker (1, 1) logical = false
                options.workerLogFile (1, 1) string = ""
                options.clientLogFile (1, 1) string = ""
                options.experimentRootPath (1, 1) string = ""
                options.slack_notification_settings (1, 1) struct = struct("webhook", "", "api_token", "", "channel_id", "", "user_id", "", "account_email", "")
            end

            rootPath = options.experimentRootPath;
            if strlength(rootPath) == 0
                rootPath = string(getenv("SM_EXPERIMENT_ROOT"));
            end
            if strlength(rootPath) == 0
                rootPath = string(pwd);
            end
            obj.experimentRootPath = rootPath;
            experimentContext.setExperimentRootPath(rootPath);
            slackSettings = options.slack_notification_settings;
            if ~isfield(slackSettings, "webhook")
                slackSettings.webhook = "";
            end
            if ~isfield(slackSettings, "api_token")
                slackSettings.api_token = "";
            end
            if ~isfield(slackSettings, "channel_id")
                slackSettings.channel_id = "";
            end
            if ~isfield(slackSettings, "user_id")
                slackSettings.user_id = "";
            end
            if ~isfield(slackSettings, "account_email")
                slackSettings.account_email = "";
            end
            slackSettings.webhook = string(slackSettings.webhook);
            slackSettings.api_token = string(slackSettings.api_token);
            slackSettings.channel_id = string(slackSettings.channel_id);
            [slackSettings.account_email, slackSettings.user_id] = ...
                normalizeSlackNotificationRecipients(slackSettings.account_email, slackSettings.user_id);
            if ~isscalar(slackSettings.webhook)
                error("measurementEngine:InvalidSlackNotificationSettings", ...
                    "slack_notification_settings.webhook must be a scalar string.");
            end
            if ~isscalar(slackSettings.api_token)
                error("measurementEngine:InvalidSlackNotificationSettings", ...
                    "slack_notification_settings.api_token must be a scalar string.");
            end
            if ~isscalar(slackSettings.channel_id)
                error("measurementEngine:InvalidSlackNotificationSettings", ...
                    "slack_notification_settings.channel_id must be a scalar string.");
            end
            slackSettings.source = slackNotificationSource(recipe);
            obj.slack_notification_settings = slackSettings;

            obj.verboseClient = options.verboseClient;
            obj.verboseWorker = options.verboseWorker;
            obj.workerLogFile = options.workerLogFile;
            obj.clientLogFile = options.clientLogFile;

            if obj.verboseClient && strlength(obj.clientLogFile) == 0
                obj.clientLogFile = measurementEngine.makeDefaultLogFile_("client");
            end
            if obj.verboseClient
                obj.logClient_("client verbose enabled: " + obj.clientLogFile);
            end

            if options.internalDeferInit
                return;
            end

            if options.singleThreaded
                obj.constructionMode = "rack";
                nInstrumentWorkers = recipe.totalWorkersRequired();
                if nInstrumentWorkers > 0
                    obj.recreatePool_(nInstrumentWorkers);
                    obj.workerFprintfListener = [];
                    obj.workerFprintfQueue = parallel.pool.DataQueue;
                    obj.workerFprintfListener = afterEach(obj.workerFprintfQueue, @(payload) obj.onWorkerFprintf_(payload));
                    obj.workerEventQueue = parallel.pool.DataQueue;
                    obj.workerEventListener = afterEach(obj.workerEventQueue, @(payload) obj.onWorkerEvent_(payload));
                    spawnOnClientFcn = @(requestedBy, fcn, nOut, varargin) obj.spawnOnClientLocal_(requestedBy, fcn, nOut, varargin{:});
                else
                    obj.pool = gcp("nocreate");
                    obj.workerFprintfListener = [];
                    obj.workerFprintfQueue = parallel.pool.DataQueue.empty(0, 1);
                    obj.workerEventListener = [];
                    obj.workerEventQueue = parallel.pool.DataQueue.empty(0, 1);
                    spawnOnClientFcn = [];
                end
                obj.rackLocal = measurementEngine.buildRackFromRecipe_(recipe, spawnOnClientFcn);
                obj.recipe = instrumentRackRecipe.empty(0, 1);
                return;
            end

            obj.constructionMode = "recipe";
            obj.recipe = recipe;
            obj.ensurePoolForRecipe_();
            obj.startEngineWorker_();
        end

        function delete(obj)
            try
                if obj.constructionMode == "recipe"
                    obj.safeSendToEngine_(struct("type", "shutdown"));
                end
            catch
            end

            try
                fut = obj.engineWorkerFuture_();
                if ~isempty(fut)
                    cancel(fut);
                end
            catch
            end

            try
                obj.workerFprintfListener = [];
                obj.workerFprintfQueue = parallel.pool.DataQueue.empty(0, 1);
                obj.workerEventListener = [];
                obj.workerEventQueue = parallel.pool.DataQueue.empty(0, 1);
            catch
            end

            try
                if ~isempty(obj.pool) && isvalid(obj.pool)
                    delete(obj.pool);
                end
            catch
            end
        end

        function fut = parfevalOnClient(obj, fcn, nOut, varargin)
            arguments
                obj
                fcn (1, 1) function_handle
                nOut (1, 1) double {mustBeNonnegative, mustBeInteger}
            end
            arguments (Repeating)
                varargin
            end

            if isempty(obj.pool) || ~isvalid(obj.pool)
                error("measurementEngine:NoPool", "No parallel pool available for parfevalOnClient.");
            end

            fut = parfeval(obj.pool, fcn, nOut, varargin{:});

            st = dbstack("-completenames");
            requestedBy = "unknown";
            if numel(st) >= 2
                requestedBy = string(st(2).name);
            end

            entry = struct();
            entry.future = fut;
            entry.requestedBy = requestedBy;
            entry.fcn = fcn;
            entry.args = {varargin};
            entry.time = datetime("now");
            obj.spawnedFutures(end+1) = entry;

            obj.logClient_("parfevalOnClient: " + requestedBy + " -> " + func2str(fcn));
        end

        function workers = get.workerFutures(obj)
            workers = struct("future", {}, "purpose", {});
            for k = 1:numel(obj.spawnedFutures)
                workers(end+1) = struct( ...
                    "future", obj.spawnedFutures(k).future, ...
                    "purpose", obj.spawnedFutures(k).requestedBy);
            end
        end

        function values = rackGet(obj, channelNames)
            arguments
                obj
                channelNames string {mustBeNonzeroLengthText, mustBeVector}
            end

            obj.assertServiceRpcAvailable_("read rack channels");
            values = obj.rackGetInternal_(channelNames);
        end

        function rackSet(obj, channelNames, values)
            arguments
                obj
                channelNames string {mustBeNonzeroLengthText, mustBeVector}
                values double {mustBeVector}
            end

            obj.assertServiceRpcAvailable_("set rack channels");
            obj.rackSetInternal_(channelNames, values, false);
        end

        function value = getInstrumentProperty(obj, instrumentName, propertyName)
            arguments
                obj
                instrumentName (1, 1) string {mustBeNonzeroLengthText}
                propertyName (1, 1) string {mustBeNonzeroLengthText}
            end

            obj.assertServiceRpcAvailable_("read an instrument property");
            if obj.constructionMode == "rack"
                value = obj.rackLocal.getInstrumentProperty(instrumentName, propertyName);
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct("type", "instrumentPropertyGet", ...
                "requestId", requestId, "instrumentName", instrumentName, "propertyName", propertyName));
            reply = obj.waitForEngineReply_(requestId, "instrumentPropertyGetDone");
            if ~reply.ok
                obj.throwRemoteError_(reply);
            end
            value = reply.value;
        end

        function TF = hasInstrument(obj, instrumentName)
            arguments
                obj
                instrumentName (1, 1) string {mustBeNonzeroLengthText}
            end

            names = obj.instrumentFriendlyNames;
            if obj.constructionMode == "rack"
                names = obj.rackLocal.instrumentTable.instrumentFriendlyNames;
            end
            TF = any(names == instrumentName);
        end

        function properties = getInstrumentProperties(obj, instrumentName)
            arguments
                obj
                instrumentName (1, 1) string {mustBeNonzeroLengthText}
            end

            obj.assertServiceRpcAvailable_("list instrument properties");
            if obj.constructionMode == "rack"
                properties = obj.rackLocal.getInstrumentProperties(instrumentName);
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct("type", "instrumentPropertiesGet", ...
                "requestId", requestId, "instrumentName", instrumentName));
            reply = obj.waitForEngineReply_(requestId, "instrumentPropertiesGetDone");
            if ~reply.ok
                obj.throwRemoteError_(reply);
            end
            properties = reply.properties;
        end

        function setInstrumentProperty(obj, instrumentName, propertyName, value)
            arguments
                obj
                instrumentName (1, 1) string {mustBeNonzeroLengthText}
                propertyName (1, 1) string {mustBeNonzeroLengthText}
                value
            end

            obj.assertServiceRpcAvailable_("write an instrument property");
            if obj.constructionMode == "rack"
                obj.rackLocal.setInstrumentProperty(instrumentName, propertyName, value);
                return;
            end

            if ~measurementEngine.isEvalOutputValueSerializable_(value)
                error("measurementEngine:PropertyNotSerializable", ...
                    "Property write failed: value for property ""%s"" cannot be sent to the engine worker.", propertyName);
            end
            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct("type", "instrumentPropertySet", ...
                "requestId", requestId, "instrumentName", instrumentName, ...
                "propertyName", propertyName, "value", value));
            reply = obj.waitForEngineReply_(requestId, "instrumentPropertySetDone");
            if ~reply.ok
                obj.throwRemoteError_(reply);
            end
        end

        function out = evalOnEngine(obj, codeString, options)
            arguments
                obj
                codeString (1, 1) string {mustBeNonzeroLengthText}
                options.outputMode (1, 1) string {mustBeMember(options.outputMode, ["value", "display"])} = "value"
            end

            out = [];
            obj.assertServiceRpcAvailable_("evaluate code on the engine");
            if obj.constructionMode == "rack"
                if nargout == 0
                    evalin("base", char(codeString));
                else
                    out = evalin("base", char(codeString));
                    if options.outputMode == "display"
                        out = measurementEngine.evalOutputDisplayText_(out);
                    end
                end
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "eval", ...
                "requestId", requestId, ...
                "code", codeString, ...
                "nOut", nargout, ...
                "outputMode", options.outputMode));

            reply = obj.waitForEngineReply_(requestId, "evalDone");
            if isfield(reply, "ok") && ~reply.ok
                obj.throwRemoteError_(reply);
            end
            if nargout > 0 && isfield(reply, "output")
                out = reply.output;
            end
        end

        function txt = rackDisplayString(obj)
            obj.assertServiceRpcAvailable_("display the rack");
            if obj.constructionMode == "rack"
                rack = obj.rackLocal;
                txt = formattedDisplayText(rack);
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "rackDisp", ...
                "requestId", requestId));

            reply = obj.waitForEngineReply_(requestId, "rackDispDone");
            if isfield(reply, "ok") && ~logical(reply.ok)
                obj.throwRemoteError_(reply);
            end
            txt = reply.text;
        end

        function printRack(obj)
            txt = obj.rackDisplayString();
            experimentContext.print("Main rack starts.");
            experimentContext.print(txt);
            experimentContext.print("Main rack ends.");
        end

        function info = getRackInfoForEditing(obj)
            obj.assertServiceRpcAvailable_("inspect rack edit state");
            if obj.constructionMode == "rack"
                info = obj.rackLocal.getRackInfoForEditing();
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "rackEditInfo", ...
                "requestId", requestId));

            reply = obj.waitForEngineReply_(requestId, "rackEditInfoDone", seconds(20));
            if isfield(reply, "ok") && ~logical(reply.ok)
                obj.throwRemoteError_(reply);
            end
            info = reply.info;
        end

        function applyRackEditPatch(obj, patch)
            arguments
                obj
                patch (1, 1) instrumentRackEditPatch
            end

            if obj.isScanInProgress
                error("measurementEngine:ScanActive", "Cannot apply rack edits while a scan is in progress.");
            end
            if patch.isEmpty()
                return;
            end

            if obj.constructionMode == "rack"
                obj.rackLocal.applyRackEditPatch(patch);
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "rackEditPatch", ...
                "requestId", requestId, ...
                "patch", patch));

            reply = obj.waitForEngineReply_(requestId, "rackEditPatchDone", seconds(20));
            if isfield(reply, "ok") && ~logical(reply.ok)
                obj.throwRemoteError_(reply);
            end
        end

        function [channelNames, channelSizes] = getChannelMetadata(obj)
            channelNames = obj.channelFriendlyNames;
            channelSizes = obj.channelSizes;
            if obj.constructionMode == "rack"
                channelNames = obj.rackLocal.channelTable.channelFriendlyNames(:);
                channelSizes = double(obj.rackLocal.channelTable.channelSizes(:));
            end
        end

        function [dataOut, runMetadata] = run(obj, scan, filename, mode)
            arguments
                obj
                scan
                filename (1, 1) string = ""
                mode (1, 1) string {mustBeMember(mode, ["safe", "turbo"])} = "safe"
            end

            if obj.isScanInProgress
                error("measurementEngine:ScanActive", "Cannot start a scan while another scan is in progress.");
            end
            runMetadata = struct("filename", "", "pngFile", "", "pngSaved", false, ...
                "duration", seconds(NaN), "isComplete", false, "stopRequested", false, "stopMessage", "");
            scanObj = scan;
            if isstruct(scanObj)
                scanObj = measurementScan.fromStruct(scanObj, @(name) obj.channelSizeOf_(name), mode);
            elseif isa(scanObj, "measurementScan")
                scanObj.loops = measurementScan.normalizeLoopRanges(scanObj.loops);
            else
                error("measurementEngine:InvalidScan", "scan must be a struct or measurementScan.");
            end

            runCleanup = onCleanup(@() obj.releaseRun_());
            obj.isScanInProgress = true;
            obj.scanStopRequested = false;
            obj.scanStopMessage = "";
            obj.activeRunMode = mode;
            obj.activeRunPhase = "startup";
            scanObj.constsPrepared = false;
            obj.logClient_("run() entered mode=" + mode + " name=" + scanObj.name + " loops=" + numel(scanObj.loops));
            autoRun = false;
            runToUse = NaN;
            runRevision = NaN;
            if strlength(filename) == 0
                dataDir = "";
                try
                    dataDir = string(smdatapathGetState());
                catch
                end
                if strlength(dataDir) == 0
                    dataDir = string(smdatapathDefaultPath());
                    try
                        smdatapathUpdateGlobalState("engine", dataDir);
                    catch
                    end
                end
                if ~exist(dataDir, "dir")
                    mkdir(dataDir);
                end

                baseName = scanObj.name;
                if strlength(baseName) == 0
                    baseName = "scan";
                end
                baseName = regexprep(baseName, "[\\/:*?""<>|.]", "_");

                runCandidate = NaN;
                try
                    [runCandidate, runRevision] = smrunGetState();
                catch
                end
                if ~(isfinite(runCandidate) && ~isnan(runCandidate))
                    runCandidate = 0;
                end
                runToUse = smrunNextAvailableRunNumber(char(dataDir), runCandidate);
                runstring = sprintf('%03u', runToUse);
                filename = fullfile(dataDir, runstring + "_" + baseName + ".mat");
                autoRun = true;
            end

            obj.logClient_("run() target file=" + filename);

            if obj.constructionMode == "rack"
                [dataOut, scanForSave, pngSaved] = obj.runLocal_(scanObj, filename);
            else
                [dataOut, scanForSave, pngSaved] = obj.runOnWorker_(scanObj, filename, mode);
            end

            if autoRun
                try
                    smrunUpdateGlobalState("engine", smrunIncrement(runToUse), runRevision);
                catch
                end
            end

            runMetadata.filename = filename;
            [runPath, runBase] = fileparts(filename);
            if strlength(runBase) == 0
                runMetadata.pngFile = filename + ".png";
            elseif strlength(runPath) == 0
                runMetadata.pngFile = runBase + ".png";
            else
                runMetadata.pngFile = fullfile(runPath, runBase + ".png");
            end
            runMetadata.pngSaved = pngSaved;
            if isfield(scanForSave, "duration") && isduration(scanForSave.duration)
                runMetadata.duration = scanForSave.duration;
            end
            if isfield(scanForSave, "isComplete")
                runMetadata.isComplete = logical(scanForSave.isComplete);
            end
            if isfield(scanForSave, "stopRequested")
                runMetadata.stopRequested = logical(scanForSave.stopRequested);
                runMetadata.stopMessage = string(scanForSave.stopMessage);
            end
        end

        function accepted = requestScanStop(obj, message)
            arguments
                obj
                message (1, 1) string {mustBeNonzeroLengthText} = "Scan stopped by request."
            end

            accepted = obj.isScanInProgress && any(obj.activeRunPhase == ["startup", "acquiring"]);
            if ~accepted || obj.scanStopRequested
                return;
            end
            obj.scanStopMessage = message;
            obj.scanStopRequested = true;
            if obj.constructionMode == "rack"
                experimentContext.requestScanStop(obj.scanStopMessage);
            elseif strlength(obj.activeRunRequestId) > 0
                obj.safeSendScanControl_(struct("type", "stop", "requestId", obj.activeRunRequestId, ...
                    "message", message));
            end
        end

        function cacheSlackNotificationUserId(obj, accountEmail, userId)
            arguments
                obj
                accountEmail (1, :) string
                userId (1, :) string
            end
            accountEmail = strip(accountEmail);
            userId = strip(userId);
            if numel(accountEmail) ~= numel(userId)
                error("measurementEngine:InvalidSlackNotificationSettings", "Each Slack account email must have a matching user ID entry.");
            end
            [configured, index] = ismember(lower(accountEmail), lower(obj.slack_notification_settings.account_email));
            resolved = configured & strlength(accountEmail) > 0 & strlength(userId) > 0;
            obj.slack_notification_settings.user_id(index(resolved)) = userId(resolved);
        end
    end

    methods (Access = private)
        function releaseRun_(obj)
            % Ctrl+C can unwind past catch blocks while the worker is waiting for an ACK.
            if strlength(obj.activeRunRequestId) > 0
                try
                    obj.safeSendScanControl_(struct("type", "stop", "requestId", obj.activeRunRequestId, ...
                        "message", "Scan interrupted on the MATLAB client.", "abort", true));
                catch ME
                    experimentContext.print("Could not send the interrupt to the scan worker: %s", ME.message);
                end
            end
            obj.activeRunRequestId = "";
            obj.secondaryStopForwardedRunId = "";
            if obj.constructionMode == "rack"
                experimentContext.setScanStopHandler([]);
            end
            fig = obj.activeScanFigure;
            if isgraphics(fig, "figure")
                try
                    if isappdata(fig, "smSceneFailed")
                        delete(fig);
                    else
                        set(fig, HandleVisibility="on", CloseRequestFcn="closereq");
                        measurementEngine.watchScanFigure_(fig, "");
                    end
                catch ME
                    experimentContext.print("Could not release the scan figure: %s", ME.message);
                end
            end
            obj.activeScanFigure = [];
            obj.isScanInProgress = false;
            obj.scanStopRequested = false;
            obj.scanStopMessage = "";
            obj.activeRunPhase = "idle";
            obj.activeRunMode = "";
        end

        function values = rackGetInternal_(obj, channelNames)
            channelNames = channelNames(:);
            if obj.constructionMode == "rack"
                values = obj.rackLocal.rackGet(channelNames);
                values = values(:);
                return;
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "rackGet", ...
                "requestId", requestId, ...
                "channelNames", channelNames));

            reply = obj.waitForEngineReply_(requestId, "rackGetDone");
            if isfield(reply, "ok") && ~reply.ok
                obj.throwRemoteError_(reply);
            end
            values = reply.values(:);
        end

        function completed = rackSetInternal_(obj, channelNames, values, stopOnCancel)
            channelNames = channelNames(:);
            values = values(:);
            operationTimeout = hours(3);
            completed = false;

            if obj.constructionMode == "rack"
                obj.rackLocal.rackSetWrite(channelNames, values);
                startTime = datetime("now");
                while true
                    if stopOnCancel && obj.scanStopRequested
                        return;
                    end
                    if obj.rackLocal.rackSetCheck(channelNames)
                        completed = true;
                        return;
                    end
                    assert(datetime("now") - startTime < operationTimeout, ...
                        "measurementEngine:Timeout", ...
                        "Timed out waiting for rackSetCheck.");
                    pause(1E-6);
                end
            end

            requestId = obj.nextRequestId_();
            obj.safeSendToEngine_(struct( ...
                "type", "rackSetWrite", ...
                "requestId", requestId, ...
                "channelNames", channelNames, ...
                "values", values));

            reply = obj.waitForEngineReply_(requestId, "rackSetWriteDone");
            if isfield(reply, "ok") && ~reply.ok
                obj.throwRemoteError_(reply);
            end

            startTime = datetime("now");
            while true
                if stopOnCancel && obj.scanStopRequested
                    return;
                end
                requestId = obj.nextRequestId_();
                obj.safeSendToEngine_(struct( ...
                    "type", "rackSetCheck", ...
                    "requestId", requestId, ...
                    "channelNames", channelNames));

                reply = obj.waitForEngineReply_(requestId, "rackSetCheckDone");
                if isfield(reply, "ok") && ~reply.ok
                    obj.throwRemoteError_(reply);
                end
                if logical(reply.TF)
                    completed = true;
                    return;
                end

                assert(datetime("now") - startTime < operationTimeout, ...
                    "measurementEngine:Timeout", ...
                    "Timed out waiting for rackSetCheck.");
                pause(1E-6);
            end
        end

        function assertServiceRpcAvailable_(obj, actionText)
            if obj.isScanInProgress
                error("measurementEngine:ScanActive", "Cannot %s while a scan is in progress.", actionText);
            end
        end

        function onCloseDuringFinalization_(obj, figHandle, ~)
            if ~obj.isScanInProgress && ishandle(figHandle)
                delete(figHandle);
            end
        end

        function logClient_(obj, msg)
            if ~obj.verboseClient
                return;
            end
            try
                if strlength(obj.clientLogFile) == 0
                    obj.clientLogFile = measurementEngine.makeDefaultLogFile_("client");
                end
                [fid, openMsg] = fopen(char(obj.clientLogFile), "a");
                if fid < 0
                    error("measurementEngine:ClientLogOpenFailed", "Failed to open client log file. %s", openMsg);
                end
                c = onCleanup(@() fclose(fid));
                ts = char(datetime("now", "Format", "yyyy-MM-dd HH:mm:ss.SSS"));
                experimentContext.print(fid, "%s measurementEngine: %s\n", ts, char(msg));
            catch
            end
        end

        function onWorkerFprintf_(~, payload)
            if ~isstruct(payload) || ~isfield(payload, "message")
                return;
            end

            header = "worker";
            if isfield(payload, "header") && ~isempty(payload.header)
                header = string(payload.header);
            end
            header = upper(extractBefore(header, 2)) + extractAfter(header, 1);

            msg = string(payload.message);
            if strlength(msg) == 0
                return;
            end

            lines = splitlines(msg);
            if numel(lines) > 1 && strlength(lines(end)) == 0
                lines = lines(1:end-1);
            end

            for i = 1:numel(lines)
                experimentContext.print("%s: %s", header, lines(i));
            end
        end

        function onWorkerEvent_(obj, payload)
            if ~isstruct(payload) || ~isfield(payload, "type") || payload.type ~= "scanStopRequest" || ...
                    ~isfield(payload, "message") || strlength(string(payload.message)) == 0 || ~obj.isScanInProgress
                return;
            end

            message = string(payload.message);
            if obj.constructionMode == "rack"
                experimentContext.requestScanStop(message);
                return;
            end

            runId = obj.activeRunRequestId;
            if strlength(runId) == 0 || obj.secondaryStopForwardedRunId == runId
                return;
            end
            obj.secondaryStopForwardedRunId = runId;
            obj.safeSendScanControl_(struct( ...
                "type", "stop", "requestId", runId, "message", message));
        end

        function fut = engineWorkerFuture_(obj)
            fut = [];
            if isempty(obj.spawnedFutures)
                return;
            end
            requestedBy = string({obj.spawnedFutures.requestedBy});
            idx = find(requestedBy == "engine", 1, "first");
            if ~isempty(idx)
                fut = obj.spawnedFutures(idx).future;
            end
        end

        function ensurePoolForLocalRack_(obj)
            nInstrumentWorkers = 0;
            if ~isempty(obj.rackLocal) && ~isempty(obj.rackLocal.instrumentTable)
                instruments = obj.rackLocal.instrumentTable.instruments;
                for k = 1:numel(instruments)
                    try
                        nInstrumentWorkers = nInstrumentWorkers + double(instruments(k).numWorkersRequired);
                    catch
                    end
                end
            end
            if nInstrumentWorkers <= 0
                obj.pool = gcp("nocreate");
                return;
            end

            obj.recreatePool_(nInstrumentWorkers);
        end

        function ensurePoolForRecipe_(obj)
            nInstrumentWorkers = obj.recipe.totalWorkersRequired();
            n = 1 + nInstrumentWorkers; % engine worker + instrument workers
            obj.recreatePool_(n);
        end

        function recreatePool_(obj, n)
            arguments
                obj
                n (1, 1) double {mustBePositive, mustBeInteger}
            end

            currentPool = gcp("nocreate");
            if ~isempty(currentPool)
                delete(currentPool);
            end
            obj.pool = parpool("Processes", n);
        end

        function startEngineWorker_(obj)
            obj.engineToClient = parallel.pool.PollableDataQueue;
            obj.clientToEngine = parallel.pool.PollableDataQueue.empty(0, 1);
            obj.scanControlToEngine = parallel.pool.PollableDataQueue.empty(0, 1);
            obj.workerFprintfListener = [];
            obj.workerFprintfQueue = parallel.pool.DataQueue;
            obj.workerFprintfListener = afterEach(obj.workerFprintfQueue, @(payload) obj.onWorkerFprintf_(payload));
            obj.workerEventListener = [];
            obj.workerEventQueue = parallel.pool.DataQueue;
            obj.workerEventListener = afterEach(obj.workerEventQueue, @(payload) obj.onWorkerEvent_(payload));

            workerVerbose = obj.verboseWorker;
            logFile = obj.workerLogFile;
            if workerVerbose && strlength(logFile) == 0
                logFile = measurementEngine.makeDefaultLogFile_("engine");
                obj.workerLogFile = logFile;
            end
            if workerVerbose
                obj.logClient_("worker verbose enabled: " + logFile);
            end

            obj.parfevalOnClient(@measurementEngine.engineWorkerMain_, 0, obj.engineToClient, obj.recipe, obj.workerFprintfQueue, obj.experimentRootPath, ...
                verbose = workerVerbose, logFile = logFile);
            if ~isempty(obj.spawnedFutures)
                obj.spawnedFutures(end).requestedBy = "engine";
            end

            % Wait for engineReady + rackReady (and service parfeval requests during startup).
            startTime = datetime("now");
            timeout = minutes(5);
            gotEngineReady = false;
            while true
                if obj.engineToClient.QueueLength > 0
                    msg = poll(obj.engineToClient);
                    if isstruct(msg) && isfield(msg, "type")
                        msgType = msg.type;
                        if msgType == "engineReady"
                            if isfield(msg, "clientToEngine") && isa(msg.clientToEngine, "parallel.pool.PollableDataQueue") && ...
                                    isfield(msg, "scanControlToEngine") && isa(msg.scanControlToEngine, "parallel.pool.PollableDataQueue")
                                obj.clientToEngine = msg.clientToEngine;
                                obj.scanControlToEngine = msg.scanControlToEngine;
                                gotEngineReady = true;
                                continue;
                            end
                            error("measurementEngine:EngineProtocolError", "engineReady did not include required command queues.");
                        end
                        if msgType == "rackReady"
                            if isfield(msg, "ok") && ~logical(msg.ok)
                                obj.throwRemoteError_(msg);
                            end
                            obj.instrumentFriendlyNames = msg.instrumentFriendlyNames(:);
                            obj.channelFriendlyNames = msg.channelFriendlyNames(:);
                            obj.channelSizes = msg.channelSizes(:);
                            break;
                        end
                    end

                    if isstruct(msg) && isfield(msg, "type") && msg.type == "parfeval" && ~gotEngineReady
                        error("measurementEngine:EngineProtocolError", "Received parfeval before engineReady; cannot respond.");
                    end
                    obj.handleEngineToClientMessage_(msg);
                end

                fut = obj.engineWorkerFuture_();
                if ~isempty(fut) && isprop(fut, "State") && fut.State ~= "running"
                    if isprop(fut, "Error") && ~isempty(fut.Error)
                        throw(fut.Error);
                    end
                    error("measurementEngine:EngineWorkerFailed", "Engine worker failed to start. State: %s", fut.State);
                end

                assert(datetime("now") - startTime < timeout, "measurementEngine:EngineWorkerTimeout", "Timed out waiting for engine worker rackReady.");
                pause(1E-6);
            end
        end

        function handleEngineToClientMessage_(obj, msg)
            if ~isstruct(msg) || ~isfield(msg, "type")
                return;
            end

            switch msg.type
                case "parfeval"
                    obj.handleParfevalRequest_(msg);
                otherwise
                    % Unhandled messages are ignored here; run loops will poll directly.
            end
        end

        function fut = spawnOnClientLocal_(obj, requestedBy, fcn, nOut, varargin)
            requestedBy = string(requestedBy);
            if strlength(requestedBy) == 0
                requestedBy = "instrument";
            end
            if isempty(obj.workerFprintfQueue) || ~isa(obj.workerFprintfQueue, "parallel.pool.DataQueue")
                error("measurementEngine:MissingFprintfQueue", "Instrument worker relay queue is not initialized.");
            end
            if isempty(obj.workerEventQueue) || ~isa(obj.workerEventQueue, "parallel.pool.DataQueue")
                error("measurementEngine:MissingWorkerEventQueue", "Instrument worker event queue is not initialized.");
            end

            fut = obj.parfevalOnClient(@measurementEngine.workerTaskMain_, nOut, ...
                obj.workerFprintfQueue, obj.workerEventQueue, requestedBy, fcn, varargin{:});
            if ~isempty(obj.spawnedFutures)
                obj.spawnedFutures(end).requestedBy = requestedBy;
            end
            if ~isempty(fut) && isprop(fut, "State") && matches(string(fut.State), "queued")
                error("measurementEngine:ParfevalQueued", ...
                    "Worker spawn request was queued. Increase numWorkersRequested in the recipe (pool size) and restart the engine.");
            end
        end

        function handleParfevalRequest_(obj, msg)
            if ~isfield(msg, "requestId") || ~isfield(msg, "fcn") || ~isfield(msg, "nOut") || ~isfield(msg, "args")
                return;
            end

            requestId = msg.requestId;
            fcn = msg.fcn;
            nOut = double(msg.nOut);
            args = msg.args;
            if ~iscell(args)
                args = {args};
            end

            requestedBy = "instrument";
            if isfield(msg, "requestedBy") && strlength(string(msg.requestedBy)) > 0
                requestedBy = string(msg.requestedBy);
            end
            obj.logClient_("parfeval request from worker: " + requestedBy + " -> " + func2str(fcn));

            ok = true;
            err = [];
            state = "";
            try
                fut = obj.parfevalOnClient(@measurementEngine.workerTaskMain_, nOut, ...
                    obj.workerFprintfQueue, obj.workerEventQueue, requestedBy, fcn, args{:});
                try
                    if ~isempty(fut) && isprop(fut, "State")
                        state = fut.State;
                    end
                catch
                end
                if ~isempty(obj.spawnedFutures)
                    obj.spawnedFutures(end).requestedBy = requestedBy;
                end
            catch ME
                ok = false;
                err = measurementEngine.serializeException_(ME);
            end

            obj.safeSendToEngine_(struct( ...
                "type", "parfevalDone", ...
                "requestId", requestId, ...
                "ok", ok, ...
                "state", state, ...
                "error", err));
        end

        function safeSendToEngine_(obj, msg)
            if obj.constructionMode ~= "recipe"
                return;
            end
            if isempty(obj.clientToEngine)
                error("measurementEngine:EngineNotReady", "Engine worker command queue is not initialized.");
            end
            if isstruct(msg) && isfield(msg, "type")
                msgType = msg.type;
                if msgType ~= "ack"
                    rid = "";
                    if isfield(msg, "requestId")
                        rid = msg.requestId;
                    end
                    obj.logClient_("send->engine " + msgType + " " + rid);
                end
            end
            send(obj.clientToEngine, msg);
        end

        function safeSendScanControl_(obj, msg)
            if obj.constructionMode ~= "recipe"
                return;
            end
            if isempty(obj.scanControlToEngine)
                error("measurementEngine:EngineNotReady", "Engine worker scan-control queue is not initialized.");
            end
            send(obj.scanControlToEngine, msg);
        end

        function reply = waitForEngineReply_(obj, requestId, expectedType, timeout)
            if nargin < 4 || isempty(timeout)
                timeout = hours(3);
            end
            if ~isduration(timeout)
                timeout = seconds(double(timeout));
            end
            if ~(isscalar(timeout) && isfinite(seconds(timeout)) && timeout > seconds(0))
                error("measurementEngine:InvalidTimeout", "waitForEngineReply_ timeout must be a finite, positive duration.");
            end
            startTime = datetime("now");
            runScopedTypes = ["safePoint", "sweepReset", "turboDirty", "scanStopRequested", "runDone"];
            while true
                if ~isempty(obj.engineToClientBacklog)
                    for i = numel(obj.engineToClientBacklog):-1:1
                        candidate = obj.engineToClientBacklog{i};
                        if ~isstruct(candidate) || ~isfield(candidate, "type") || ~isfield(candidate, "requestId")
                            continue;
                        end
                        if candidate.type == expectedType && candidate.requestId == requestId
                            reply = candidate;
                            obj.engineToClientBacklog(i) = [];
                            return;
                        end
                        if any(string(candidate.type) == runScopedTypes)
                            obj.engineToClientBacklog(i) = [];
                        end
                    end
                end

                while obj.engineToClient.QueueLength > 0
                    msg = poll(obj.engineToClient);
                    if isstruct(msg) && isfield(msg, "type")
                        msgType = msg.type;
                        if msgType == "parfeval"
                            obj.handleEngineToClientMessage_(msg);
                            continue;
                        end
                        if msgType == expectedType && isfield(msg, "requestId") && msg.requestId == requestId
                            reply = msg;
                            return;
                        end
                        if any(string(msgType) == runScopedTypes)
                            continue;
                        end
                        if isfield(msg, "requestId")
                            obj.engineToClientBacklog{end+1} = msg;
                        end
                    end
                end
                fut = obj.engineWorkerFuture_();
                if ~isempty(fut) && isprop(fut, "State") && string(fut.State) ~= "running"
                    if isprop(fut, "Error") && ~isempty(fut.Error)
                        throw(fut.Error);
                    end
                    error("measurementEngine:EngineWorkerExited", ...
                        "Engine worker exited while waiting for engine reply %s. State: %s", expectedType, string(fut.State));
                end
                assert(datetime("now") - startTime < timeout, "measurementEngine:Timeout", "Timed out waiting for engine reply %s.", expectedType);
                pause(1E-6);
            end
        end

        function throwRemoteError_(~, reply)
            if isfield(reply, "error") && ~isempty(reply.error)
                err = reply.error;
                if isstruct(err) && isfield(err, "message")
                    msgText = char(string(err.message));
                    experimentContext.print("Engine worker error: %s", msgText);

                    idText = "measurementEngine:RemoteError";
                    if isfield(err, "identifier") && strlength(string(err.identifier)) > 0
                        idText = char(string(err.identifier));
                    end

                    if isfield(err, "stack") && ~isempty(err.stack)
                        errStruct = struct();
                        errStruct.identifier = idText;
                        errStruct.message = msgText;
                        errStruct.stack = err.stack;
                        error(errStruct);
                    end

                    error(idText, "%s", msgText);
                end
            end
            error("measurementEngine:RemoteError", "Remote operation failed.");
        end

        function chanSize = channelSizeOf_(obj, channelFriendlyName)
            arguments
                obj
                channelFriendlyName (1, 1) string
            end
            if obj.constructionMode == "rack"
                tbl = obj.rackLocal.channelTable;
                idx = find(tbl.channelFriendlyNames == channelFriendlyName, 1);
                assert(~isempty(idx), "measurementEngine:UnknownChannel", "Unknown channel %s.", channelFriendlyName);
                chanSize = double(tbl.channelSizes(idx));
                return;
            end

            idx = find(obj.channelFriendlyNames == channelFriendlyName, 1);
            assert(~isempty(idx), "measurementEngine:UnknownChannel", "Unknown channel %s.", channelFriendlyName);
            chanSize = double(obj.channelSizes(idx));
        end

        function actions = applyScanActions_(obj, actions, fieldLabel, stopOnCancel)
            if nargin < 4
                stopOnCancel = false;
            end
            actions = measurementScan.normalizeConsts(actions, fieldLabel);
            setMask = [actions.set] ~= 0;
            if any(setMask)
                setchans = string({actions(setMask).setchan});
                if isrow(setchans)
                    setchans = setchans.';
                end
                completed = obj.rackSetInternal_(setchans, double([actions(setMask).val]).', stopOnCancel);
                if ~completed
                    return;
                end
            end

            getMask = ~setMask;
            if any(getMask)
                if stopOnCancel && obj.scanStopRequested
                    return;
                end
                getchans = string({actions(getMask).setchan});
                if isrow(getchans)
                    getchans = getchans.';
                end
                newvals = double(obj.rackGetInternal_(getchans));
                getIdx = find(getMask);
                for k = 1:numel(getIdx)
                    actions(getIdx(k)).val = newvals(k);
                end
            end
        end

        function scanObj = prepareScanConstants_(obj, scanObj)
            if isempty(scanObj.consts)
                return;
            end

            scanObj.consts = obj.applyScanActions_(scanObj.consts, "scan.consts", true);
            scanObj.constsPrepared = true;
        end

        function scanForSave = applyFinishActions_(obj, scanForSave)
            if ~isfield(scanForSave, "finish") || isempty(scanForSave.finish)
                return;
            end

            scanForSave.finish = obj.applyScanActions_(scanForSave.finish, "scan.finish");
        end

        function scanForSave = applyFinishActionsAfterRun_(obj, scanForSave, runError)
            try
                scanForSave = obj.applyFinishActions_(scanForSave);
            catch finishError
                if isempty(runError)
                    rethrow(finishError);
                end
                runError = addCause(runError, finishError);
            end
            if ~isempty(runError)
                rethrow(runError);
            end
        end

        function [dataOut, scanForSave, pngSaved] = runLocal_(obj, scanObj, filename)
            rack = obj.rackLocal;
            if isempty(rack)
                error("measurementEngine:MissingRack", "Local rack is not available.");
            end

            tempFile = filename + "~";
            runError = MException.empty;
            try
                [dataOut, scanForSave, figHandle, pendingClose] = obj.runLocalCore_(rack, scanObj, tempFile);
            catch runError
                scanForSave = scanObj.toSaveStruct();
                scanForSave.isComplete = false;
            end
            [pptEnabled, pptFile] = smpptGetState();
            obj.activeRunPhase = "finalizing";
            if isempty(runError) && ishandle(figHandle)
                set(figHandle, "HandleVisibility", "on", ...
                    "CloseRequestFcn", @(src, event) obj.onCloseDuringFinalization_(src, event));
            end
            scanForSave = obj.applyFinishActionsAfterRun_(scanForSave, runError);
            [figHandle, pngSaved] = obj.saveFinal_(filename, scanForSave, dataOut, figHandle, pptEnabled, string(pptFile));
            if pendingClose && ~isempty(figHandle) && ishandle(figHandle)
                delete(figHandle);
            end
        end

        function [dataOut, scanForSave, pngSaved] = runOnWorker_(obj, scanObj, filename, mode)
            arguments
                obj
                scanObj (1, 1) measurementScan
                filename (1, 1) string {mustBeNonzeroLengthText}
                mode (1, 1) string {mustBeMember(mode, ["safe", "turbo"])}
            end

            scanObj.mode = mode;
            tempFile = filename + "~";
            runError = MException.empty;
            try
                [dataOut, scanForSave, figHandle, pendingClose] = obj.runWorkerCore_(scanObj, tempFile);
            catch runError
                scanForSave = scanObj.toSaveStruct();
                scanForSave.isComplete = false;
            end
            [pptEnabled, pptFile] = smpptGetState();
            obj.activeRunPhase = "finalizing";
            if isempty(runError) && ishandle(figHandle)
                set(figHandle, "HandleVisibility", "on", ...
                    "CloseRequestFcn", @(src, event) obj.onCloseDuringFinalization_(src, event));
            end
            scanForSave = obj.applyFinishActionsAfterRun_(scanForSave, runError);
            [figHandle, pngSaved] = obj.saveFinal_(filename, scanForSave, dataOut, figHandle, pptEnabled, string(pptFile));
            if pendingClose && ~isempty(figHandle) && ishandle(figHandle)
                delete(figHandle);
            end
        end

        function [dataOut, scanForSave, figHandle, pendingClose] = runLocalCore_(obj, rack, scanObj, tempFile)
            % Runs a scan against a local rack and updates GUI on the client.

            scanForSave = scanObj.toSaveStruct();
            scanForSave.isComplete = false;
            scanForSave.stopRequested = false;
            scanForSave.stopMessage = "";
            [figHandle, plotState] = obj.initLiveFigure_(scanObj, scanForSave);

            pendingClose = false;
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
                obj.scanStopRequested = true;
                pendingClose = true;
            end

            function onRead(loopIdx, count, newdata, meta)
                if isappdata(figHandle, "smSceneFailed")
                    drawnow limitrate;
                    return;
                end
                if ~isempty(scanObj.disp)
                    plotValues = nan(numel(scanObj.disp), 1);
                    for k = 1:numel(scanObj.disp)
                        if meta.plotXLoop(k) == loopIdx
                            plotValues(k) = newdata(meta.plotLocalIdx(k));
                        end
                    end
                    plotState = obj.applySafePlotUpdate_(plotState, loopIdx, count, plotValues);
                end
                drawnow;
            end

            function onReset(displays)
                plotState = measurementEngine.resetSweepPlots_(plotState, displays);
                drawnow limitrate;
            end

            function onScanStopRequested(message)
                scanForSave.stopRequested = true;
                scanForSave.stopMessage = string(message);
                obj.scanStopRequested = true;
            end

            function onTemp(~, data, ~)
                if strlength(tempFile) == 0
                    return;
                end
                try
                    savePayload = struct();
                    savePayload.scan = scanForSave;
                    savePayload.data = data;
                    save(tempFile, "-struct", "savePayload");
                catch
                end
            end

            scanStart = datetime("now");
            scanForSave.startTime = scanStart;
            try
                experimentContext.setScanStopHandler(@onScanStopRequested);
                scanObj = obj.prepareScanConstants_(scanObj);
                scanForSave.consts = scanObj.consts;
                obj.activeRunPhase = "acquiring";
                [dataOut, stopped] = measurementEngine.runScanCore_(rack, scanObj, @onRead, figHandle, ...
                    duration.empty, [], @onTemp, [], @() ~obj.scanStopRequested, @onReset);
                if stopped && ~scanForSave.stopRequested
                    stopMessage = obj.scanStopMessage;
                    if strlength(stopMessage) == 0
                        stopMessage = "Scan stopped with Escape.";
                        if pendingClose
                            stopMessage = "Scan stopped after a close request for the scan figure.";
                        end
                    end
                    experimentContext.requestScanStop(stopMessage);
                end
            catch ME
                experimentContext.setScanStopHandler([]);
                try
                    set(figHandle, "CloseRequestFcn", "closereq");
                    delete(figHandle);
                catch
                end
                rethrow(ME);
            end
            experimentContext.setScanStopHandler([]);
            scanEnd = datetime("now");
            scanForSave.startTime = scanStart;
            scanForSave.endTime = scanEnd;
            scanForSave.duration = scanEnd - scanStart;
            scanForSave.isComplete = ~stopped;
        end

        [dataOut, scanForSave, figHandle, pendingClose] = runWorkerCore_(obj, scanObj, tempFile)
        function [figHandle, plotState] = initLiveFigure_(obj, scanObj, scanForSave)
            dispEntries = scanObj.disp;
            numDisp = numel(dispEntries);

            figNum = 1000;
            if isfield(scanForSave, "figure") && ~isempty(scanForSave.figure) && ~isnan(scanForSave.figure)
                figNum = double(scanForSave.figure);
            end

            figHandle = findall(groot, "Type", "figure", "Number", figNum);
            if ~isempty(figHandle) && isappdata(figHandle(1), "smSceneFailed")
                delete(figHandle(1));
                figHandle = [];
            end
            if ~isempty(figHandle)
                figHandle = figHandle(1);
                set(figHandle, "HandleVisibility", "off", "CloseRequestFcn", "");
            else
                defaultCloseRequestFcn = get(groot, "DefaultFigureCloseRequestFcn");
                defaultHandleVisibility = get(groot, "DefaultFigureHandleVisibility");
                set(groot, "DefaultFigureCloseRequestFcn", "", ...
                    "DefaultFigureHandleVisibility", "off");
                defaultFigureCleanup = onCleanup(@() set(groot, ...
                    "DefaultFigureCloseRequestFcn", defaultCloseRequestFcn, ...
                    "DefaultFigureHandleVisibility", defaultHandleVisibility));
                figHandle = figure(figNum);
                clear defaultFigureCleanup
                try
                    figHandle.WindowState = "maximized";
                catch
                end
            end
            obj.activeScanFigure = figHandle;
            measurementEngine.watchScanFigure_(figHandle, "Live plot paused. Data collection and scan controls remain available.");
            clf(figHandle);
            set(figHandle, "CurrentCharacter", char(0));
            set(figHandle, "HandleVisibility", "on");
            figure(figHandle);

            try
            modeLabel = "single threaded";
            if obj.constructionMode == "recipe"
                if scanObj.mode == "turbo"
                    modeLabel = "turbo mode";
                else
                    modeLabel = "safe mode";
                end
            end
            titleText = "SM - " + modeLabel;
            if strlength(scanObj.name) > 0
                titleText = titleText + " - " + scanObj.name;
            end
            try
                figHandle.NumberTitle = "off";
                figHandle.Name = char(titleText);
            catch
            end

            meta = measurementEngine.computeScanMeta_(scanObj);
            sbpl = measurementEngine.subplotShape_(numDisp);

            plotState = struct();
            plotState.figHandle = figHandle;
            plotState.disp = dispEntries;
            plotState.handles = gobjects(1, numDisp);
            plotState.nloops = meta.nloops;
            plotState.npoints = meta.npoints;
            plotState.xLoop = meta.plotXLoop;
            plotState.yLoop = meta.plotYLoop;
            plotState.lineLength = zeros(1, numDisp);
            plotState.twoDData = cell(1, numDisp);

            for k = 1:numDisp
                ax = subplot(sbpl(1), sbpl(2), k, "Parent", figHandle);

                dc = dispEntries(k).channel;
                xLoop = meta.plotXLoop(k);
                yLoop = meta.plotYLoop(k);

                isTwoDPlot = yLoop > 0;
                if isTwoDPlot
                    [xAxis, xLabel] = measurementEngine.buildLoopAxis_(scanObj, xLoop);
                    [yAxis, yLabel] = measurementEngine.buildLoopAxis_(scanObj, yLoop);
                    z0 = nan(numel(yAxis), numel(xAxis));
                    plotState.twoDData{k} = z0;
                    plotState.handles(k) = imagesc(ax, xAxis, yAxis, z0);
                    set(ax, "YDir", "normal");
                    colorbar(ax);
                    xlabel(ax, strrep(xLabel, "_", "\_"));
                    ylabel(ax, strrep(yLabel, "_", "\_"));
                else
                    [xAxis, xLabel] = measurementEngine.buildLoopAxis_(scanObj, xLoop);
                    trace = animatedline(ax, "MaximumNumPoints", numel(xAxis), ...
                        "Color", ax.ColorOrder(1, :), "Tag", "smScanTrace");
                    setappdata(trace, "smSweepX", xAxis);
                    plotState.handles(k) = trace;
                    xlim(ax, measurementEngine.computeAxisLimits_(xAxis));
                    xlabel(ax, strrep(xLabel, "_", "\_"));
                end

                if dc >= 1 && dc <= numel(scanObj.flatScalarGetNames)
                    chName = scanObj.flatScalarGetNames(dc);
                    title(ax, strrep(chName, "_", "\_"));
                    if ~isTwoDPlot
                        ylabel(ax, strrep(chName, "_", "\_"));
                    end
                end
                applyCompactTickFormat(ax);
            end

            % Ensure the empty plots render before the first data update.
            set(figHandle, "HandleVisibility", "off", "CloseRequestFcn", "");
            drawnow;
            catch ME
                try
                    set(figHandle, "CloseRequestFcn", "closereq");
                    delete(figHandle);
                catch
                end
                rethrow(ME);
            end
        end

        function plotState = applySafePlotUpdate_(~, plotState, loopIdx, count, plotValues)
            arguments
                ~
                plotState (1, 1) struct
                loopIdx (1, 1) double {mustBePositive, mustBeInteger}
                count (1, :) double {mustBePositive, mustBeInteger}
                plotValues (:, 1) double
            end
            if isempty(plotState.disp) || isappdata(plotState.figHandle, "smSceneFailed")
                return;
            end

            nloops = plotState.nloops;
            if numel(count) ~= nloops
                error("measurementEngine:InvalidCount", "Expected count length %d, got %d.", nloops, numel(count));
            end

            for k = find(plotState.xLoop == loopIdx)
                if plotState.yLoop(k) > 0
                    yLoop = plotState.yLoop(k);
                    if ~isnan(plotValues(k))
                        z = plotState.twoDData{k};
                        z(count(yLoop), count(loopIdx)) = plotValues(k);
                        plotState.twoDData{k} = z;
                        if count(loopIdx) == plotState.npoints(loopIdx)
                            set(plotState.handles(k), "CData", z);
                        end
                    end
                else
                    plotState.lineLength(k) = measurementEngine.updateSweepLine_( ...
                        plotState.handles(k), plotState.lineLength(k), count(loopIdx), plotValues(k));
                end
            end
        end

        [figHandle, pngSaved] = saveFinal_(obj, filename, scanForSave, data, figHandle, pptEnabled, pptFile)
    end

    methods (Static, Access = private)
        watchScanFigure_(fig, notice)
        function plotState = resetSweepPlots_(plotState, displays)
            if isappdata(plotState.figHandle, "smSceneFailed"), return; end
            for k = reshape(displays, 1, [])
                if plotState.yLoop(k) > 0
                    plotState.twoDData{k}(:) = NaN;
                    set(plotState.handles(k), "CData", plotState.twoDData{k});
                else
                    clearpoints(plotState.handles(k));
                    plotState.lineLength(k) = 0;
                end
            end
        end

        function last = updateSweepLine_(trace, last, indices, values)
            x = getappdata(trace, "smSweepX");
            indices = reshape(indices, 1, []);
            values = reshape(values, 1, []);
            if isequal(indices, last + (1:numel(indices)))
                addpoints(trace, x(indices), values);
                last = indices(end);
            else
                % Outer-loop channels can be reread at the same sweep index.
                [~, previous] = getpoints(trace);
                last = max(last, max(indices));
                y = nan(1, last);
                y(1:numel(previous)) = previous;
                y(indices) = values;
                clearpoints(trace);
                addpoints(trace, x(1:last), y);
            end
        end

        function id = nextRequestId_()
            % Replies are matched within an engine's queues, not across processes.
            persistent sequence
            if isempty(sequence)
                sequence = uint64(0);
            end
            sequence = sequence + 1;
            id = "request-" + string(sequence);
        end

        function logDir = defaultLogDir_()
            rootPath = experimentContext.getExperimentRootPath();
            if strlength(rootPath) == 0
                rootPath = string(pwd);
            end
            logDir = fullfile(rootPath, "logs");
            if ~exist(logDir, "dir")
                [ok, msg] = mkdir(logDir);
                if ~ok
                    error("measurementEngine:LogDirCreateFailed", "Failed to create log dir %s. %s", logDir, msg);
                end
            end
        end

        function file = makeDefaultLogFile_(header)
            arguments
                header (1, 1) string
            end
            logDir = measurementEngine.defaultLogDir_();
            ts = char(datetime("now", "Format", "yyyyMMdd_HHmmss_SSS"));
            file = fullfile(logDir, header + "_" + ts + ".log");
        end

        function err = serializeException_(ME)
            err = struct();
            err.identifier = string(ME.identifier);
            err.message = string(ME.message);
            if ~isempty(ME.stack)
                err.stack = ME.stack;
            else
                err.stack = [];
            end
        end

        function text = evalOutputDisplayText_(value)
            try
                text = string(formattedDisplayText(value));
            catch ME
                error("measurementEngine:EvalOutputDisplayFailed", ...
                    "Failed to format eval output for display (%s): %s", class(value), ME.message);
            end
        end

        function TF = isEvalOutputValueSerializable_(value)
            cls = string(class(value));
            if any(cls == ["double", "single", "logical", "char", "string", ...
                    "int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64"]) || ...
                    isa(value, "datetime") || isa(value, "duration") || isa(value, "calendarDuration") || isa(value, "categorical")
                TF = true;
                return;
            end
            if iscell(value)
                TF = true;
                for k = 1:numel(value)
                    if ~measurementEngine.isEvalOutputValueSerializable_(value{k})
                        TF = false;
                        return;
                    end
                end
                return;
            end
            if isstruct(value)
                TF = true;
                fields = fieldnames(value);
                for f = 1:numel(fields)
                    vals = {value.(fields{f})};
                    for k = 1:numel(vals)
                        if ~measurementEngine.isEvalOutputValueSerializable_(vals{k})
                            TF = false;
                            return;
                        end
                    end
                end
                return;
            end
            if istable(value) || isa(value, "timetable")
                TF = true;
                names = string(value.Properties.VariableNames);
                for k = 1:numel(names)
                    if ~measurementEngine.isEvalOutputValueSerializable_(value.(char(names(k))))
                        TF = false;
                        return;
                    end
                end
                return;
            end
            TF = false;
        end

        rack = buildRackFromRecipe_(recipe, spawnOnClientFcn)
        function meta = computeScanMeta_(scanObj)
            nloops = numel(scanObj.loops);
            npoints = zeros(1, nloops);
            for k = 1:nloops
                npoints(k) = double(scanObj.loops(k).npoints);
            end

            if isempty(scanObj.scalarGetNamesByLoop) || numel(scanObj.scalarGetNamesByLoop) ~= nloops
                error("measurementEngine:MissingScalarGetNames", "scanObj.scalarGetNamesByLoop must be populated for all loops.");
            end

            nScalarGet = zeros(1, nloops);
            for k = 1:nloops
                nScalarGet(k) = numel(scanObj.scalarGetNamesByLoop{k});
            end

            offset0 = zeros(1, nloops);
            for k = 2:nloops
                offset0(k) = offset0(k-1) + nScalarGet(k-1);
            end

            totalScalar = sum(nScalarGet);
            dataloop = zeros(1, totalScalar);
            for loopIdx = 1:nloops
                if nScalarGet(loopIdx) == 0
                    continue;
                end
                idxs = (offset0(loopIdx) + 1):(offset0(loopIdx) + nScalarGet(loopIdx));
                dataloop(idxs) = loopIdx;
            end

            meta = struct();
            meta.nloops = nloops;
            meta.npoints = npoints;
            meta.nScalarGet = nScalarGet;
            meta.offset0 = offset0;
            meta.dataloop = dataloop;
            meta.totalScalar = totalScalar;
            meta.plotXLoop = zeros(1, numel(scanObj.disp));
            meta.plotYLoop = zeros(size(meta.plotXLoop));
            meta.plotLocalIdx = zeros(size(meta.plotXLoop));
            for k = 1:numel(scanObj.disp)
                dc = scanObj.disp(k).channel;
                assert(dc >= 1 && dc <= totalScalar, "measurementEngine:InvalidDispChannel", "Invalid disp channel index %d.", dc);
                xLoop = dataloop(dc);
                meta.plotXLoop(k) = xLoop;
                meta.plotLocalIdx(k) = dc - offset0(xLoop);
                if scanObj.disp(k).dim == 2 && xLoop < nloops
                    meta.plotYLoop(k) = xLoop + 1;
                end
            end
            lastDisplayLoop = max(meta.plotXLoop, meta.plotYLoop);
            meta.resetByLoop = cell(1, nloops);
            for li = 2:nloops
                meta.resetByLoop{li} = find(lastDisplayLoop < li);
            end
        end

        function layout = computeFlatDataLayout_(scanObj)
            meta = measurementEngine.computeScanMeta_(scanObj);
            loopDims = cell(1, meta.nloops);
            loopStride = cell(1, meta.nloops);
            channelDims = cell(1, meta.totalScalar);
            channelLoop = zeros(1, meta.totalScalar);
            for loopIdx = 1:meta.nloops
                dims = meta.npoints(end:-1:loopIdx);
                if isempty(dims)
                    dims = 1;
                end
                if isscalar(dims)
                    dims(2) = 1;
                end
                loopDims{loopIdx} = dims;
                loopStride{loopIdx} = [1 cumprod(dims(1:end-1))];
                for k = 1:meta.nScalarGet(loopIdx)
                    channelIdx = meta.offset0(loopIdx) + k;
                    channelDims{channelIdx} = dims;
                    channelLoop(channelIdx) = loopIdx;
                end
            end

            layout = struct();
            layout.meta = meta;
            layout.loopDims = loopDims;
            layout.loopStride = loopStride;
            layout.channelDims = channelDims;
            layout.channelLoop = channelLoop;
        end

        function dataFlat = initializeFlatData_(layout)
            dataFlat = cell(1, layout.meta.totalScalar);
            for channelIdx = 1:layout.meta.totalScalar
                dataFlat{channelIdx} = nan(prod(layout.channelDims{channelIdx}), 1);
            end
        end

        function data = reshapeFlatData_(dataFlat, layout)
            data = cell(1, layout.meta.totalScalar);
            for channelIdx = 1:layout.meta.totalScalar
                data{channelIdx} = reshape(dataFlat{channelIdx}, layout.channelDims{channelIdx});
            end
        end

        function linIdx = computeFlatLinIdx_(layout, loopIdx, count)
            subs = count(layout.meta.nloops:-1:loopIdx);
            dims = layout.loopDims{loopIdx};
            if numel(subs) < numel(dims)
                subs(end+1:numel(dims)) = 1;
            end
            linIdx = 1 + sum((subs - 1) .* layout.loopStride{loopIdx});
        end

        function sbpl = subplotShape_(numDisp)
            switch numDisp
                case 0
                    sbpl = [1 1];
                case 1
                    sbpl = [1 1];
                case 2
                    sbpl = [1 2];
                case {3, 4}
                    sbpl = [2 2];
                case {5, 6}
                    sbpl = [2 3];
                case {7, 8, 9}
                    sbpl = [3 3];
                case {10, 11, 12}
                    sbpl = [3 4];
                case {13, 14, 15, 16}
                    sbpl = [4 4];
                case {17, 18, 19, 20}
                    sbpl = [4 5];
                case {21, 22, 23, 24, 25}
                    sbpl = [5 5];
                case {26, 27, 28, 29, 30}
                    sbpl = [5 6];
                otherwise
                    sbpl = [6 6];
            end
        end

        function [axisValues, axisLabel] = buildLoopAxis_(scanObj, loopIdx)
            axisValues = [];
            axisLabel = "n";

            nloops = numel(scanObj.loops);
            if ~(loopIdx >= 1 && loopIdx <= nloops)
                return;
            end

            totalPoints = double(scanObj.loops(loopIdx).npoints);
            loopDef = scanObj.loops(loopIdx);
            if isempty(loopDef.setchanranges)
                axisValues = 1:totalPoints;
            else
                range = loopDef.setchanranges{1};
                if totalPoints == 1
                    axisValues = range(1);
                else
                    axisValues = linspace(range(1), range(2), totalPoints);
                end
            end

            if isfield(loopDef, "setchan") && ~isempty(loopDef.setchan)
                axisLabel = string(loopDef.setchan(1));
                if strlength(axisLabel) == 0
                    axisLabel = "n";
                end
            end

            axisValues = double(axisValues(:).');
        end

        function limits = computeAxisLimits_(axisValues)
            axisValues = double(axisValues(:));
            if isempty(axisValues)
                limits = [0 1];
                return;
            end

            minVal = min(axisValues);
            maxVal = max(axisValues);
            if minVal == maxVal
                delta = max(abs(minVal) * 0.05, 1);
                if delta == 0
                    delta = 1;
                end
                limits = [minVal - delta, maxVal + delta];
            else
                limits = [minVal, maxVal];
            end
        end

        [data, stopped] = runScanCore_(rack, scanObj, onRead, figHandle, snapshotInterval, onSnapshot, onTemp, logFcn, isScanInProgressFcn, onReset)
        stopped = waitWithStop_(waitDuration, figHandle, isScanInProgressFcn)
        [data, stopped] = runTurboScanCore_(rack, scanObj, scanControlToEngine, engineToClient, requestId, snapshotInterval, logFcn)
        [data, stopped] = runSafeScanCore_(rack, scanObj, scanControlToEngine, engineToClient, requestId, logFcn)
    end

    methods (Static)
        engineWorkerMain_(engineToClient, recipe, workerFprintfQueue, experimentRootPath, options)
        function varargout = workerTaskMain_(workerFprintfQueue, workerEventQueue, requestedBy, fcn, varargin)
            if isempty(workerFprintfQueue) || ~isa(workerFprintfQueue, "parallel.pool.DataQueue")
                error("measurementEngine:MissingFprintfQueue", "workerTaskMain_ requires parallel.pool.DataQueue relay.");
            end
            if isempty(workerEventQueue) || ~isa(workerEventQueue, "parallel.pool.DataQueue")
                error("measurementEngine:MissingWorkerEventQueue", "workerTaskMain_ requires parallel.pool.DataQueue event relay.");
            end
            if ~isa(fcn, "function_handle")
                error("measurementEngine:InvalidWorkerSpawnFcn", "workerTaskMain_ expects a function_handle.");
            end

            requestedBy = string(requestedBy);
            if strlength(requestedBy) == 0
                requestedBy = "instrument";
            end
            rootPath = experimentContext.getExperimentRootPath();
            if strlength(rootPath) > 0
                experimentContext.setExperimentRootPath(rootPath);
            end
            experimentContext.setFprintfRelay(workerFprintfQueue, requestedBy);
            experimentContext.setScanStopRelay(@(message) send(workerEventQueue, struct( ...
                "type", "scanStopRequest", "requestedBy", requestedBy, "message", string(message))));
            stopRelayCleanup = onCleanup(@() experimentContext.setScanStopRelay([]));

            if nargout > 0
                [varargout{1:nargout}] = fcn(varargin{:});
            else
                fcn(varargin{:});
            end
            clear stopRelayCleanup;
        end
    end
end

