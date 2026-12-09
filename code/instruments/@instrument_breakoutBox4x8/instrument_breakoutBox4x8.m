classdef instrument_breakoutBox4x8 < instrumentInterface
    % 4 measurement rows x 8 device contacts; firmware EBB4X8 protocol 2.
    % M1..M4: literal 0 floats; nonzero integers wrap over contacts 1..nPins.
    % M reads or sets all four destinations in one transaction.
    % Readback verifies firmware state, not physical relay continuity.
    % Unknown rows read NaN. Opening, closing and flushing preserve contacts.
    % Explicit connection changes make before break.

    properties (Access = private)
        nPins = 8;
        lastDestinations = cell(5, 1); % Acknowledged targets for M1..M4 and M.
    end

    methods
        function obj = instrument_breakoutBox4x8(address)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
            end
            obj@instrumentInterface();
            obj.address = address;
            obj.communicationHandle = serialport(address, 500000, Timeout = 1);
            configureTerminator(obj.communicationHandle, "LF");
            try
                pause(2); % Nano reset/bootloader on serial open; no hot-path delays.
                flush(obj.communicationHandle);
                writeline(obj.communicationHandle, "I");
                identity = readline(obj.communicationHandle);
                if ~isequal(identity, "EBB4X8 2")
                    error("instrument_breakoutBox4x8:Identity", ...
                        "Expected EBB4X8 protocol 2 on %s; received '%s'.", address, identity);
                end
                writeline(obj.communicationHandle, "G");
                obj.readState();
            catch exception
                delete(obj.communicationHandle);
                obj.communicationHandle = [];
                rethrow(exception);
            end
            for measurementPin = 1:4
                obj.addChannel("M" + measurementPin);
            end
            obj.addChannel("M", 4);
            obj.addChannel("nPins");
            obj.setInterval = seconds(0);
            obj.setTimeout = seconds(1);
        end

        function delete(obj)
            if ~isempty(obj.communicationHandle)
                delete(obj.communicationHandle);
            end
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end

        function resetToFloat(obj)
            % Explicitly disconnect every row; never called automatically.
            writeline(obj.communicationHandle, "F");
            if any(obj.readState() ~= 0)
                error("instrument_breakoutBox4x8:SetMismatch", "Reset did not acknowledge all rows floating.");
            end
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(obj, channelIndex)
            if channelIndex ~= 6 % nPins is a driver setting.
                writeline(obj.communicationHandle, "G");
            end
        end

        function getValues = getReadChannelHelper(obj, channelIndex)
            if channelIndex == 6
                getValues = obj.nPins;
                return;
            end
            state = obj.readState();
            if channelIndex <= 4
                getValues = state(channelIndex);
            else
                getValues = state;
            end
        end

        function setWriteChannelHelper(obj, channelIndex, setValues)
            if channelIndex == 6
                if ~isreal(setValues) || ~ismember(setValues, 1:8)
                    error("instrument_breakoutBox4x8:InvalidPinCount", "nPins must be an integer from 1 to 8.");
                end
                obj.nPins = setValues;
                return;
            end
            if ~isreal(setValues) || any(~isfinite(setValues) | ...
                    setValues ~= fix(setValues) | abs(setValues) > flintmax)
                error("instrument_breakoutBox4x8:InvalidInteger", ...
                    "Each setpoint must be a finite, exactly representable integer.");
            end
            target = double(mod(int64(setValues), int64(obj.nPins)));
            target(target == 0 & setValues ~= 0) = obj.nPins;
            if channelIndex <= 4
                command = sprintf("M%d%d", channelIndex, target);
            else
                command = sprintf("A%d%d%d%d", target);
            end
            writeline(obj.communicationHandle, command);
            state = obj.readState(); % Consume ACK even when requireSetCheck=false.
            if channelIndex <= 4
                state = state(channelIndex);
            end
            if ~isequal(state, target)
                error("instrument_breakoutBox4x8:SetMismatch", ...
                    "Firmware acknowledged a different destination after '%s'.", command);
            end
            obj.lastDestinations{channelIndex} = target;
        end

        function TF = setCheckChannelHelper(obj, channelIndex, channelLastSetValues)
            if channelIndex == 6
                TF = obj.nPins == channelLastSetValues;
                return;
            end
            state = obj.getChannelByIndex(channelIndex);
            if any(isnan(state))
                error("instrument_breakoutBox4x8:UnknownState", ...
                    "Cannot verify an unknown relay state; explicitly command the intended connection.");
            end
            TF = isequal(state, obj.lastDestinations{channelIndex}); % nPins may have changed since the write.
        end
    end

    methods (Access = private)
        function state = readState(obj)
            reply = char(readline(obj.communicationHandle));
            if numel(reply) == 2 && reply(1) == 'E' && reply(2) >= '1' && reply(2) <= '5'
                reasons = ["Malformed or unknown command", "Command buffer overflow", ...
                    "Invalid contact or row", "Relay supply is outside the allowed range", ...
                    "Shift-register readback mismatch or power failed during switching"];
                error("instrument_breakoutBox4x8:Firmware", "Firmware %s: %s.", reply, reasons(double(reply(2)) - double('0')));
            end
            if numel(reply) ~= 5 || reply(1) ~= 'S' || ...
                    any((reply(2:5) < '0' | reply(2:5) > '8') & reply(2:5) ~= '?')
                error("instrument_breakoutBox4x8:Protocol", ...
                    "Expected S followed by four destinations 0..8 or ? for unknown; received '%s'.", reply);
            end
            state = (double(reply(2:5)) - double('0')).';
            state(reply(2:5) == '?') = NaN;
        end
    end
end
