classdef instrument_TM620 < instrumentInterface
    % Model TM-620 temperature monitor.

    properties (Access = private)
        subchannels = ["A", "B"];
    end

    methods
        function obj = instrument_TM620(address)
            obj@instrumentInterface();
            handle = serialport(address, 9600, Timeout = 1);
            % The monitor accepts CR and returns lines terminated by CR/LF.
            configureTerminator(handle, "LF", "CR");

            obj.address = address;
            obj.communicationHandle = handle;

            obj.addChannel("MEAS_A");
            obj.addChannel("MEAS_B");
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(obj, channelIndex)
            handle = obj.communicationHandle;
            command = "MEAS? " + obj.subchannels(channelIndex);

            flush(handle, "input");
            writeline(handle, command);
        end

        function getValues = getReadChannelHelper(obj, channelIndex)
            handle = obj.communicationHandle;
            subchannel = obj.subchannels(channelIndex);
            command = "MEAS? " + subchannel;
            % Accept the documented reply and the channel-prefixed variant.
            pattern = "^(?:" + subchannel + "\s*:\s*)?" + ...
                "([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[Ee][+-]?\d+)?)\s*K$";

            % USB serial can echo the command before sending the data line.
            for lineIndex = 1:6
                response = readline(handle);
                if isempty(response)
                    break;
                end
                response = strip(response);
                if response == "" || strcmpi(response, command)
                    continue;
                end

                tokens = regexp(response, pattern, "tokens", "once");
                if isempty(tokens)
                    error("instrument_TM620:UnexpectedResponse", ...
                        "Expected TM620 %s temperature in K after '%s', got '%s'.", ...
                        subchannel, command, response);
                end

                getValues = str2double(tokens{1});
                return;
            end

            error("instrument_TM620:NoMeasurement", ...
                "No TM620 %s temperature received after '%s'. Check COM settings and monitor mode.", ...
                subchannel, command);
        end
    end
end
