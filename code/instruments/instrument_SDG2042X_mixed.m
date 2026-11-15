classdef instrument_SDG2042X_mixed < instrumentInterface
    % SDG2042X mixed multi-tone uploader using DDS (ARB frequency) mode.
    %
    % This is an alternative to instrument_SDG2042X_mixed_TARB (TARB sample-rate mode).
    % The waveform is still uploaded as an ARB via :WVDT ... WAVEDATA, but the
    % output is configured using :BSWV FRQ,<fundamentalHz> (DDS-mode style),
    % matching the approach in temp/SDG2042X/SDG2042X_test.m.
    %
    % Channels (setWrite records targets; reads return last applied values):
    % - amplitude_1..72 (Vpp), phase_1..72 (deg), frequency_1..72 (Hz)
    % - on_1..72 (0/1; disabling a tone preserves its other settings)
    % - global_phase_offset (deg)
    % - waveform: [A1; phase1; f1; on1; ...; A72; phase72; f72; on72; globalPhase]
    % - enabled: all 72 on/off values
    % - resync: set 1 to resynchronize the master; get 1 when no request is pending
    %
    % One setCheck uploads all pending target changes together.

    properties (Access = private)
        targetToneSettings (72, 4) double = [zeros(72, 3), ones(72, 1)];
        currentHardwareToneSettings (72, 4) double = [zeros(72, 3), ones(72, 1)];
        targetGlobalPhaseOffsetDeg (1, 1) double = 0;
        currentHardwareGlobalPhaseOffsetDeg (1, 1) double = 0;
        targetStateNeedsHardwareCheck (1, 1) logical = false;
        resyncPending (1, 1) logical = false;
        waveformNeedsReapply (1, 1) logical = false;

        waveformName (1, 1) string = "DDS_MIX";
    end

    properties (Constant, Access = private)
        arbAmplitudeMultiplier (1, 1) double = 2;
        maxTones (1, 1) double = 72;
    end

    properties (SetAccess = immutable, GetAccess = private)
        waveformArraySize (1, 1) double
        uploadFundamentalFrequencyHz (1, 1) double
        internalTimebase (1, 1) logical
    end

    methods
        function obj = instrument_SDG2042X_mixed(address, NameValueArgs)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
                NameValueArgs.waveformArraySize (1, 1) double {mustBePositive, mustBeInteger} = 2e5
                NameValueArgs.uploadFundamentalFrequencyHz (1, 1) double {mustBePositive} = 1
                NameValueArgs.internalTimebase (1, 1) logical = true
            end
            obj@instrumentInterface();
            obj.writeCommandInterval = seconds(5);

            obj.waveformArraySize = double(NameValueArgs.waveformArraySize);
            obj.uploadFundamentalFrequencyHz = NameValueArgs.uploadFundamentalFrequencyHz;
            obj.internalTimebase = NameValueArgs.internalTimebase;

            handle = visadev(address);
            configureTerminator(handle, "LF");

            obj.address = address;
            obj.communicationHandle = handle;

            for sineIndex = 1:obj.maxTones
                obj.addChannel(string(sprintf("amplitude_%d", sineIndex)));
                obj.addChannel(string(sprintf("phase_%d", sineIndex)));
                obj.addChannel(string(sprintf("frequency_%d", sineIndex)));
                obj.addChannel("on_" + string(sineIndex));
            end
            obj.addChannel("global_phase_offset");
            obj.addChannel("waveform", 4 * obj.maxTones + 1);
            obj.addChannel("enabled", obj.maxTones);
            obj.addChannel("resync");

            obj.initializeInstrument();
        end

        function cascadeResyncOnMaster(obj)
            % Force a CASCADE re-handshake by cycling CASCADE state.
            %
            % Siglent application notes indicate that after changing CASCADE settings
            % (e.g., SLAVE delay), a "Sync Devices" action is required on the MASTER
            % to apply new settings. In practice, toggling CASCADE OFF->ON on the
            % master achieves this in a fully-remote workflow.
            %
            % Only a master can execute this action; the virtual instrument coordinates it.
            if ~obj.internalTimebase
                error("SDG2042X:NotMaster", "Resync must be requested on the CASCADE master.");
            end
            handle = obj.communicationHandle;

            writeline(handle, "CASCADE STATE,OFF,MODE,MASTER");
            pause(0.05);
            writeline(handle, "CASCADE STATE,ON,MODE,MASTER");
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(~, ~)
            % Cached-only instrument: no I/O.
        end

        function getValues = getReadChannelHelper(obj, channelIndex)
            if channelIndex <= 4 * obj.maxTones
                idx0 = channelIndex - 1;
                groupIdx = floor(idx0 / 4) + 1;
                typeIdx = mod(idx0, 4) + 1;
                getValues = obj.currentHardwareToneSettings(groupIdx, typeIdx);
                return;
            end

            switch channelIndex - 4 * obj.maxTones
                case 1
                    getValues = obj.currentHardwareGlobalPhaseOffsetDeg;
                case 2
                    getValues = [reshape(obj.currentHardwareToneSettings.', [], 1); obj.currentHardwareGlobalPhaseOffsetDeg];
                case 3
                    getValues = obj.currentHardwareToneSettings(:, 4);
                case 4
                    getValues = double(~obj.resyncPending);
            end
        end

        function setWriteChannelHelper(obj, channelIndex, setValues)
            if any(~isfinite(setValues)) || ~isreal(setValues)
                error("SDG2042X:InvalidSettings", "Tone settings must be finite real numbers.");
            end
            if channelIndex <= 4 * obj.maxTones
                idx0 = channelIndex - 1;
                groupIdx = floor(idx0 / 4) + 1;
                typeIdx = mod(idx0, 4) + 1;
                if (any(typeIdx == [1 3]) && setValues < 0) || ...
                        (typeIdx == 4 && ~any(setValues == [0 1]))
                    error("SDG2042X:InvalidSettings", "Amplitude and frequency must be nonnegative; on must be 0 or 1.");
                end
                obj.targetToneSettings(groupIdx, typeIdx) = setValues;
            else
                switch channelIndex - 4 * obj.maxTones
                    case 1
                        obj.targetGlobalPhaseOffsetDeg = setValues;
                    case 2
                        tones = reshape(setValues(1:end-1), 4, []).';
                        if any(tones(:, [1 3]) < 0, "all") || any(~ismember(tones(:, 4), [0 1]))
                            error("SDG2042X:InvalidSettings", "Amplitude and frequency must be nonnegative; on must be 0 or 1.");
                        end
                        obj.targetToneSettings = tones;
                        obj.targetGlobalPhaseOffsetDeg = setValues(end);
                    case 3
                        if any(~ismember(setValues, [0 1]))
                            error("SDG2042X:InvalidSettings", "Enabled values must be 0 or 1.");
                        end
                        obj.targetToneSettings(:, 4) = setValues;
                    case 4
                        if setValues ~= 1
                            error("SDG2042X:InvalidResync", "Set resync to 1 to request master synchronization.");
                        end
                        obj.resyncPending = true;
                end
            end
            obj.targetStateNeedsHardwareCheck = true;
        end

        function TF = setWriteRequiresCommandInterval(~, ~, ~)
            TF = false;
        end

        function TF = setCheckRequiresCommandInterval(obj, ~, ~)
            TF = obj.targetStateNeedsHardwareCheck;
        end

        function TF = setCheckChannelHelper(obj, channelIndex, channelLastSetValues)
            if obj.targetStateNeedsHardwareCheck
                waveformPending = obj.waveformNeedsReapply || obj.hasPendingWaveform();
                if waveformPending
                    obj.waveformNeedsReapply = true; % Partial I/O must be reapplied even after a target rollback.
                    obj.uploadMixedWaveformDDS();
                end
                if obj.resyncPending && channelIndex == 4 * obj.maxTones + 4
                    obj.cascadeResyncOnMaster();
                end
                if ~obj.areOutputsOn()
                    TF = false;
                    return;
                end
                if waveformPending
                    obj.currentHardwareToneSettings = obj.targetToneSettings;
                    obj.currentHardwareGlobalPhaseOffsetDeg = obj.targetGlobalPhaseOffsetDeg;
                    obj.waveformNeedsReapply = false;
                end
                if channelIndex == 4 * obj.maxTones + 4
                    obj.resyncPending = false;
                end
                obj.targetStateNeedsHardwareCheck = obj.resyncPending;
            end

            TF = isequal(obj.getReadChannelHelper(channelIndex), channelLastSetValues);
        end
    end

    methods (Access = private)
        function TF = hasPendingWaveform(obj)
            TF = ~isequal(obj.targetToneSettings, obj.currentHardwareToneSettings) ...
                || obj.targetGlobalPhaseOffsetDeg ~= obj.currentHardwareGlobalPhaseOffsetDeg;
        end

        function TF = areOutputsOn(obj)
            handle = obj.communicationHandle;
            if isempty(handle)
                TF = false;
                return;
            end

            TF = obj.queryChannelOutputOn("C1") && obj.queryChannelOutputOn("C2");
        end

        function TF = queryChannelOutputOn(obj, channelPrefix)
            handle = obj.communicationHandle;
            writeline(handle, channelPrefix + ":OUTP?");
            resp = strtrim(string(readline(handle)));
            respUpper = upper(resp);
            TF = contains(respUpper, "ON") && ~contains(respUpper, "OFF");
        end

        function initializeInstrument(obj)
            % Reset, perform static DDS configuration, then upload the initial waveform.
            handle = obj.communicationHandle;
            if isempty(handle)
                return;
            end

            writeline(handle, "*RST");
            pause(0.5);

            obj.configureDDSStatic();

            % Mixed mode uses shared waveform but requires CH2 polarity inverted.
            obj.setMixedChannelPolaritiesStatic();

            % Use the standard upload path for the initial upload.
            obj.uploadMixedWaveformDDS();

            % Set CASCADE master/slave after the initial waveform upload.
            % Some SDG firmwares behave more reliably when CASCADE mode is set
            % after waveform memory has been initialized by an upload.
            obj.setCascadeModeFromInternalTimebase();

            pause(2);
        end

        function uploadMixedWaveformDDS(obj)
            handle = obj.communicationHandle;
            if isempty(handle)
                error("SDG2042X communicationHandle is empty; cannot upload waveform.");
            end

            f0 = obj.uploadFundamentalFrequencyHz;
            numPoints = obj.waveformArraySize;

            % Build one-period waveform (period = 1/f0). This matches the
            % normalized construction in SDG2042X_test.m but supports f0 ~= 1.
            fs = numPoints * f0;
            t = (0:numPoints-1) ./ fs; % seconds over one period

            mixedData = zeros(1, numPoints);
            globalOffsetDeg = obj.targetGlobalPhaseOffsetDeg;
            for sineIndex = 1:obj.maxTones
                if obj.targetToneSettings(sineIndex, 4) == 0
                    continue;
                end
                ampVpp = obj.targetToneSettings(sineIndex, 1);
                phaseDeg = obj.targetToneSettings(sineIndex, 2);
                freqHz = obj.targetToneSettings(sineIndex, 3);
                phaseRad = (phaseDeg + globalOffsetDeg) * pi / 180;
                tone = (ampVpp / 2) * sin(2 * pi * freqHz * t + phaseRad);
                mixedData = mixedData + tone;
            end

            % Remove any residual numerical DC so that OFST can stay at 0 V.
            mixedData = mixedData - mean(mixedData);

            maxAbsValue = max(abs(mixedData));
            % Instrument amplitude (Vpp) defines the full-scale mapping of the DAC.
            % To reproduce the waveform in absolute volts, set AMP to 2*maxAbsValue.
            vppForInstrument = 2 * maxAbsValue;
            if maxAbsValue == 0
                vppForInstrument = 0.002;
            end
            % For reference/debugging only: actual peak-to-peak of the synthesized waveform.
            actualVpp = max(mixedData) - min(mixedData); %#ok<NASGU>

            dacFullScale = double(intmax("int16")); % 32767
            if maxAbsValue == 0
                dacScaleFactor = 0;
            else
                dacScaleFactor = dacFullScale / maxAbsValue;
            end

            dataCH1 = int16(round(mixedData * dacScaleFactor));

            % Validate/synthesize before touching the outputs.
            writeline(handle, "C1:OUTP OFF");
            writeline(handle, "C2:OUTP OFF");

            % Upload a SINGLE waveform, then reference it from both channels.
            obj.uploadWaveformBinary("C1", obj.waveformName, dataCH1);

            % Per-update configuration: only amplitude must change.
            obj.setBothChannelsAmplitudeVpp(vppForInstrument);

            % Re-select the waveform after upload so the active output refreshes.
            % Without this, the instrument can keep using the previously-cached ARB.
            writeline(handle, "C1:ARWV NAME," + obj.waveformName);
            writeline(handle, "C2:ARWV NAME," + obj.waveformName);

            writeline(handle, "C1:OUTP ON");
            writeline(handle, "C2:OUTP ON");
            % The virtual coordinator requests resync after BOTH generators finish.
        end

        function configureDDSStatic(obj)
            handle = obj.communicationHandle;
            if obj.internalTimebase
                rosc = "INT";
            else
                rosc = "EXT";
            end

            % Configure both channels identically for DDS/ARB mode.
            writeline(handle, "C1:ROSC:SOUR " + rosc);
            writeline(handle, "C2:ROSC:SOUR " + rosc);

            % Many SDG firmwares accept this to explicitly select DDS mode.
            % If a given unit does not support it, comment it out.
            writeline(handle, "C1:SRATE MODE,DDS");
            writeline(handle, "C2:SRATE MODE,DDS");

            writeline(handle, "C1:OUTP LOAD,HZ");
            writeline(handle, "C2:OUTP LOAD,HZ");

            writeline(handle, "C1:BSWV WVTP,ARB");
            writeline(handle, "C2:BSWV WVTP,ARB");

            f0 = obj.uploadFundamentalFrequencyHz;
            writeline(handle, string(sprintf("C1:BSWV FRQ,%g", f0)));
            writeline(handle, string(sprintf("C2:BSWV FRQ,%g", f0)));

            writeline(handle, "C1:BSWV OFST,0");
            writeline(handle, "C2:BSWV OFST,0");
            writeline(handle, "C1:BSWV PHSE,0");
            writeline(handle, "C2:BSWV PHSE,0");
        end

        function setCascadeModeFromInternalTimebase(obj)
            handle = obj.communicationHandle;
            if isempty(handle)
                return;
            end

            if obj.internalTimebase
                mode = "MASTER";
            else
                mode = "SLAVE";
            end

            % Cycle CASCADE state to force the new mode to take effect.
            writeline(handle, "CASCADE STATE,OFF");
            pause(0.05);
            writeline(handle, "CASCADE STATE,ON,MODE," + mode);
            pause(0.05);
        end

        function setBothChannelsAmplitudeVpp(obj, vpp)
            handle = obj.communicationHandle;
            scaledVpp = vpp * obj.arbAmplitudeMultiplier;
            writeline(handle, string(sprintf("C1:BSWV AMP,%.4f", scaledVpp)));
            writeline(handle, string(sprintf("C2:BSWV AMP,%.4f", scaledVpp)));
        end

        function setMixedChannelPolaritiesStatic(obj)
            handle = obj.communicationHandle;

            % After reset, both channels default to NOR. Mixed mode requires CH2 inverted.
            writeline(handle, "C2:OUTP PLRT,INVT");
        end


        function uploadWaveformBinary(obj, channelPrefix, waveformName, dataInt16)
            handle = obj.communicationHandle;

            dataBytes = typecast(dataInt16, "uint8");

            commandStr = channelPrefix + ":WVDT WVNM," + waveformName + ",WAVEDATA,";
            terminatorBytes = uint8(10);

            commandBytes = unicode2native(commandStr, "UTF-8");
            fullMessage = [commandBytes, dataBytes, terminatorBytes];

            maxBytes = 16 * 1024 * 1024;
            if numel(fullMessage) > maxBytes
                error("Final upload command length %d bytes exceeds 16 MB limit (%d bytes). Reduce waveformArraySize and retry.", numel(fullMessage), maxBytes);
            end

            write(handle, fullMessage, "uint8");
        end
    end
end


