classdef virtualInstrument_SDG2042X_mixed < virtualInstrumentInterface
    % Coordinate mixed DDS and optional native-pure updates on one CASCADE pair.
    % Keep requireSetCheck=true. One set-check grounds both pots, applies and
    % checks all changed generators, requests master resync, waits settleSeconds,
    % then restores both pots to 1 kOhm. Upload/resync failures hold both at ground.
    % Reads report the last batch completed through this virtual instrument.
    % An empty potChannelNames array explicitly disables grounding.

    properties
        settleSeconds (1, 1) double {mustBeFinite, mustBeNonnegative} = 5
    end

    properties (SetAccess = immutable)
        waveformChannelName (1, 1) string
        pureSettingsChannelName (1, 1) string
        resyncChannelName (1, 1) string
        potChannelNames (:, 1) string
    end

    properties (Access = private)
        targetWaveform (289, 1) double
        appliedWaveform (289, 1) double
        targetPureSettings (7, 1) double = zeros(7, 1)
        appliedPureSettings (7, 1) double = zeros(7, 1)
        updatePending (1, 1) logical = false
    end

    methods
        function obj = virtualInstrument_SDG2042X_mixed(address, masterRackProxy, options)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
                masterRackProxy (1, 1) instrumentRackProxy
                options.waveformChannelName (1, 1) string = "SDG2042X_mixed_raw_waveform"
                options.pureSettingsChannelName (1, 1) string = ""
                options.resyncChannelName (1, 1) string = "SDG2042X_mixed_raw_resync"
                options.potChannelNames (:, 1) string = ["R_pot1"; "R_pot2"]
                options.settleSeconds (1, 1) double {mustBeFinite, mustBeNonnegative} = 5
            end
            obj@virtualInstrumentInterface(address, masterRackProxy);
            if ~ismember(numel(options.potChannelNames), [0 2])
                error("SDG2042X:InvalidGroundingChannels", ...
                    "Provide two pot channels, or an empty string array to explicitly disable grounding.");
            end
            obj.waveformChannelName = options.waveformChannelName;
            obj.pureSettingsChannelName = options.pureSettingsChannelName;
            obj.resyncChannelName = options.resyncChannelName;
            obj.potChannelNames = options.potChannelNames;
            obj.settleSeconds = options.settleSeconds;
            masterRackProxy.assertChannelsExist([obj.waveformChannelName; obj.resyncChannelName; obj.potChannelNames]);
            obj.targetWaveform = masterRackProxy.rackGet(obj.waveformChannelName);
            obj.appliedWaveform = obj.targetWaveform;
            for tone = 1:72
                obj.addChannel("amplitude_" + tone);
                obj.addChannel("phase_" + tone);
                obj.addChannel("frequency_" + tone);
                obj.addChannel("on_" + tone);
            end
            obj.addChannel("global_phase_offset");
            obj.addChannel("waveform", 289);
            obj.addChannel("enabled", 72);
            obj.addChannel("resync");
            if strlength(obj.pureSettingsChannelName) > 0
                masterRackProxy.assertChannelsExist(obj.pureSettingsChannelName);
                obj.targetPureSettings = masterRackProxy.rackGet(obj.pureSettingsChannelName);
                obj.appliedPureSettings = obj.targetPureSettings;
                for channel = 1:2
                    obj.addChannel("pure_amplitude_" + channel);
                    obj.addChannel("pure_phase_" + channel);
                    obj.addChannel("pure_frequency_" + channel);
                end
                obj.addChannel("pure_global_phase_offset");
                obj.addChannel("pure_settings", 7);
            end
        end
    end

    methods (Access = ?instrumentInterface)
        function values = getReadChannelHelper(obj, channelIndex)
            if channelIndex <= 289
                values = obj.appliedWaveform(channelIndex);
            elseif channelIndex == 290
                values = obj.appliedWaveform;
            elseif channelIndex == 291
                values = obj.appliedWaveform(4:4:288);
            elseif channelIndex == 292
                values = double(~obj.updatePending);
            elseif channelIndex <= 299
                values = obj.appliedPureSettings(channelIndex - 292);
            else
                values = obj.appliedPureSettings;
            end
        end

        function setWriteChannelHelper(obj, channelIndex, values)
            if channelIndex == 292
                if ~isreal(values) || values ~= 1
                    error("SDG2042X:InvalidResync", "Set resync to 1 to request master synchronization.");
                end
                obj.updatePending = true;
                return;
            elseif channelIndex > 292
                updated = obj.targetPureSettings;
                if channelIndex == 300
                    updated = values;
                else
                    updated(channelIndex - 292) = values;
                end
                instrument_SDG2042X_pure.validateSettings(updated);
                obj.updatePending = obj.updatePending || ~isequal(updated, obj.targetPureSettings);
                obj.targetPureSettings = updated;
                return;
            end
            updated = obj.targetWaveform;
            if channelIndex <= 289
                updated(channelIndex) = values;
            elseif channelIndex == 290
                updated = values;
            else
                updated(4:4:288) = values;
            end
            if ~isreal(updated) || any(~isfinite(updated)) || any(updated(1:4:288) < 0) ...
                    || any(updated(3:4:288) < 0) || any(~ismember(updated(4:4:288), [0 1]))
                error("SDG2042X:InvalidWaveform", ...
                    "Tone values must be finite and real, amplitudes/frequencies nonnegative, and on values 0 or 1.");
            end
            obj.updatePending = obj.updatePending || ~isequal(updated, obj.targetWaveform);
            obj.targetWaveform = updated;
        end

        function TF = setCheckChannelHelper(obj, channelIndex, expected)
            if obj.updatePending
                proxy = obj.getMasterRackProxy();
                if ~isempty(obj.potChannelNames)
                    proxy.rackSet(obj.potChannelNames, [0; 0]);
                end
                % Reconcile both targets, including any partial previous failure.
                % Raw drivers skip programming outputs that are already applied.
                channels = obj.waveformChannelName;
                targets = obj.targetWaveform;
                if strlength(obj.pureSettingsChannelName) > 0
                    channels(end+1, 1) = obj.pureSettingsChannelName;
                    targets = [targets; obj.targetPureSettings];
                end
                proxy.rackSet(channels, targets);
                if ~isequal(proxy.rackGet(channels), targets)
                    error("SDG2042X:ProtectedUpdateIncomplete", ...
                        "The raw generators did not apply their targets; protection was not released.");
                end
                proxy.rackSet(obj.resyncChannelName, 1);
                if proxy.rackGet(obj.resyncChannelName) ~= 1
                    error("SDG2042X:ResyncIncomplete", "Master resync did not complete; protection was not released.");
                end
                pause(obj.settleSeconds);
                if ~isempty(obj.potChannelNames)
                    proxy.rackSet(obj.potChannelNames, [1000; 1000]);
                end
                obj.appliedWaveform = obj.targetWaveform;
                obj.appliedPureSettings = obj.targetPureSettings;
                obj.updatePending = false;
            end
            TF = isequal(obj.getReadChannelHelper(channelIndex), expected);
        end

        function TF = setWriteRequiresCommandInterval(~, ~, ~)
            TF = false;
        end
    end
end
