classdef instrument_SDG2042X_pure < instrumentInterface
    % Two native SINE outputs. No ARB samples or amplitude multiplier.
    % amplitude_N is HiZ Vpp; zero disables that output. frequency_N is Hz.
    % setWrite caches targets; setCheck applies all pending changes together.
    % Reads report the last successfully applied settings, not live BSWV data.
    % The coordinating virtual instrument owns master resync after updates.

    properties (Access = private)
        targetSettings (7, 1) double = [0; 0; 1; 0; 0; 1; 0]
        appliedSettings (7, 1) double = nan(7, 1)
        updatePending (1, 1) logical = false
        outputNeedsReapply (1, 2) logical = [false false]
    end

    methods
        function obj = instrument_SDG2042X_pure(address, options)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
                options.internalTimebase (1, 1) logical = true
            end
            obj@instrumentInterface();
            obj.writeCommandInterval = seconds(5);
            obj.address = address;
            obj.communicationHandle = visadev(address);
            configureTerminator(obj.communicationHandle, "LF");
            for channel = 1:2
                obj.addChannel("amplitude_" + channel);
                obj.addChannel("phase_" + channel);
                obj.addChannel("frequency_" + channel);
            end
            obj.addChannel("global_phase_offset");
            obj.addChannel("settings", 7); % [A1; phase1; f1; A2; phase2; f2; globalPhase]

            h = obj.communicationHandle;
            writeline(h, "*RST");
            pause(0.5);
            if options.internalTimebase
                source = "INT";
                mode = "MASTER";
            else
                source = "EXT";
                mode = "SLAVE";
            end
            for channel = 1:2
                prefix = "C" + channel;
                writeline(h, prefix + ":OUTP OFF");
                writeline(h, prefix + ":ROSC:SOUR " + source);
                writeline(h, prefix + ":OUTP LOAD,HZ");
            end
            obj.setWriteChannel("settings", obj.targetSettings);
            if ~obj.setCheckChannel("settings")
                error("SDG2042X:InitializationFailed", "Pure outputs did not reach their initial OFF state.");
            end
            writeline(h, "CASCADE STATE,OFF");
            pause(0.05);
            writeline(h, "CASCADE STATE,ON,MODE," + mode);
            pause(2);
        end
    end

    methods (Static)
        function validateSettings(settings)
            % Shared by the raw driver and its virtual coordinator before I/O.
            amplitude = settings([1 4]);
            frequency = settings([3 6]);
            maxAmplitude = 20 - 10 * (frequency > 20e6);
            if ~isreal(settings) || any(~isfinite(settings)) || ...
                    any(frequency < 1e-6 | frequency > 40e6) || ...
                    any(amplitude < 0 | amplitude > maxAmplitude | (amplitude > 0 & amplitude < 0.002))
                error("SDG2042X:InvalidPureSettings", ...
                    "Require finite real settings, 1 uHz..40 MHz, and amplitude 0 (OFF) or 2 mVpp..20 Vpp HiZ (10 Vpp above 20 MHz).");
            end
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(~, ~)
        end

        function values = getReadChannelHelper(obj, channelIndex)
            if channelIndex == 8
                values = obj.appliedSettings;
            else
                values = obj.appliedSettings(channelIndex);
            end
        end

        function setWriteChannelHelper(obj, channelIndex, values)
            updated = obj.targetSettings;
            if channelIndex == 8
                updated = values;
            else
                updated(channelIndex) = values;
            end
            obj.validateSettings(updated);
            obj.targetSettings = updated;
            obj.updatePending = true;
        end

        function TF = setWriteRequiresCommandInterval(~, ~, ~)
            TF = false;
        end

        function TF = setCheckRequiresCommandInterval(obj, ~, ~)
            TF = obj.updatePending;
        end

        function TF = setCheckChannelHelper(obj, channelIndex, expected)
            if obj.updatePending
                changed = obj.outputNeedsReapply | ...
                    any(reshape(obj.targetSettings(1:6) ~= obj.appliedSettings(1:6), 3, 2), 1);
                if obj.targetSettings(7) ~= obj.appliedSettings(7)
                    changed(:) = true;
                end
                h = obj.communicationHandle;
                for channel = find(changed)
                    first = 3 * (channel - 1) + 1;
                    amplitude = obj.targetSettings(first);
                    phase = mod(mod(obj.targetSettings(first + 1), 360) + mod(obj.targetSettings(7), 360), 360);
                    frequency = obj.targetSettings(first + 2);
                    prefix = "C" + channel;
                    obj.outputNeedsReapply(channel) = true; % Cleared only after successful checks.
                    writeline(h, prefix + ":OUTP OFF");
                    % Native SINE cannot have zero amplitude: leave its output OFF.
                    writeline(h, sprintf("%s:BSWV WVTP,SINE,FRQ,%.12g,AMP,%.12g,OFST,0,PHSE,%.12g", ...
                        prefix, frequency, max(amplitude, 0.002), phase));
                    if amplitude > 0
                        writeline(h, prefix + ":OUTP ON");
                    end
                end
                for channel = 1:2
                    prefix = "C" + channel;
                    writeline(h, prefix + ":OUTP?");
                    reply = strtrim(string(readline(h)));
                    state = regexp(reply, "^" + prefix + ":OUTP (ON|OFF)(?:,|$)", "tokens", "once");
                    if isempty(state)
                        error("SDG2042X:InvalidOutputReply", "Unexpected output reply: %s", reply);
                    end
                    if (string(state{1}) == "ON") ~= (obj.targetSettings(3 * channel - 2) > 0)
                        TF = false;
                        return;
                    end
                end
                obj.appliedSettings = obj.targetSettings;
                obj.outputNeedsReapply(:) = false;
                obj.updatePending = false;
            end
            TF = isequal(obj.getReadChannelHelper(channelIndex), expected);
        end
    end
end

