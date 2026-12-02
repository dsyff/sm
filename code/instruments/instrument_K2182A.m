classdef instrument_K2182A < instrumentInterface
    % Keithley 2182A, channel 1. Each V_measure read triggers one DC voltage reading (V).

    properties (SetAccess = immutable)
        voltageRange_V (1, 1) double
        nplc (1, 1) double
    end

    methods
        function obj = instrument_K2182A(address, options)
            arguments
                address (1, 1) string
                options.voltageRange_V (1, 1) double {mustBeMember(options.voltageRange_V, [0.01 0.1 1 10 100])} = 0.1
                options.nplc (1, 1) double {mustBeInRange(options.nplc, 0.01, 60)} = 5
            end
            obj@instrumentInterface();
            obj.address = address;
            h = visadev(address);
            configureTerminator(h, "LF");
            obj.communicationHandle = h;
            id = strip(writeread(h, "*IDN?"));
            % The 2017 joint manual uses MODEL 2182 and the 2022 manual uses MODEL 2182A.
            if isempty(regexpi(id, "^KEITHLEY[^,]*,\s*MODEL\s+2182A?\s*,", "once"))
                error("instrument_K2182A:WrongModel", "Expected a Keithley 2182A at %s. Received %s.", address, id);
            end

            obj.voltageRange_V = options.voltageRange_V;
            obj.nplc = options.nplc;
            obj.configureDC();
            obj.addChannel("V_measure");
        end

        function reset(obj)
            writeline(obj.communicationHandle, "*RST");
            obj.configureDC();
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end
    end

    methods (Access = private)
        function configureDC(obj)
            h = obj.communicationHandle;
            writeline(h, ":INIT:CONT OFF;:ABOR");
            writeline(h, ":SENS:VOLT:DELT OFF;:SENS:VOLT:RAT OFF;:SENS:HOLD:STAT OFF;:CALC:STAT OFF");
            writeline(h, ":SENS:FUNC 'VOLT:DC';:SENS:CHAN 1;:SENS:VOLT:CHAN1:REF:STAT OFF");
            writeline(h, sprintf(":SENS:VOLT:CHAN1:RANG %.12g;:SENS:VOLT:NPLC %.12g;:SENS:VOLT:CHAN1:DFIL OFF", ...
                obj.voltageRange_V, obj.nplc));
            writeline(h, ":TRIG:SOUR IMM;:TRIG:DEL 0;:TRIG:COUN 1;:SAMP:COUN 1;:FORM:DATA ASC;:FORM:ELEM READ");
            reply = strip(writeread(h, ":SYST:ERR?"));
            if str2double(extractBefore(reply, ",")) ~= 0
                error("instrument_K2182A:Setup", "2182A setup failed at %s. %s", obj.address, reply);
            end
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(obj, ~)
            writeline(obj.communicationHandle, ":READ?");
        end

        function value = getReadChannelHelper(obj, ~)
            reply = strip(readline(obj.communicationHandle));
            value = str2double(reply);
            if contains(reply, ",") || ~isreal(value) || ~isfinite(value)
                error("instrument_K2182A:InvalidResponse", "Expected one DC voltage. Received %s.", reply);
            end
            if abs(value) >= 9.9e37
                error("instrument_K2182A:Overrange", "2182A channel 1 is overrange. Check the voltage range and sense wiring.");
            end
        end
    end
end
