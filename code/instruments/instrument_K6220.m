classdef instrument_K6220 < instrumentInterface
    % Keithley 6220 DC source. Setup enables the output at zero current.
    % I_source (A) reads the programmed level and checks output and compliance.

    properties (SetAccess = immutable)
        currentRange_A (1, 1) double
    end

    methods
        function obj = instrument_K6220(address, options)
            arguments
                address (1, 1) string
                options.currentRange_A (1, 1) double {mustBeMember(options.currentRange_A, ...
                    [2e-9 20e-9 200e-9 2e-6 20e-6 200e-6 2e-3 20e-3 0.1])} = 200e-9
                options.compliance_V (1, 1) double {mustBeInRange(options.compliance_V, 0.1, 105)} = 0.5
            end
            obj@instrumentInterface();
            obj.address = address;
            h = visadev(address);
            configureTerminator(h, "LF");
            obj.communicationHandle = h;
            id = strip(writeread(h, "*IDN?"));
            if isempty(regexpi(id, "^KEITHLEY[^,]*,\s*MODEL\s+6220\s*,", "once"))
                error("instrument_K6220:WrongModel", "Expected a Keithley 6220 at %s. Received %s.", address, id);
            end

            obj.currentRange_A = options.currentRange_A;
            % Programming resolution, e.g. 10 pA on the 200 nA range.
            resolution_A = 10^(floor(log10(obj.currentRange_A)) - 4);
            obj.addChannel("I_source", setTolerances = resolution_A);

            writeline(h, ":SOUR:SWE:ABOR;:SOUR:CLE");
            writeline(h, sprintf(":SOUR:CURR:RANG:AUTO OFF;:SOUR:CURR:RANG %.12g;:SOUR:CURR:COMP %.12g", ...
                obj.currentRange_A, options.compliance_V));
            reply = strip(writeread(h, ":SYST:ERR?"));
            if str2double(extractBefore(reply, ",")) ~= 0
                error("instrument_K6220:Setup", "6220 setup failed at %s. %s", address, reply);
            end
            reply = strip(writeread(h, ":SOUR:CURR?;:SOUR:CURR:COMP?"));
            settings = str2double(split(reply, ";"));
            if numel(settings) ~= 2 || contains(reply, ",") || ~isreal(settings) || ...
                    settings(1) ~= 0 || ~(abs(settings(2) - options.compliance_V) <= 0.005 + eps(options.compliance_V))
                error("instrument_K6220:Setup", "Expected 0 A and %.9g V compliance before enabling output. Received %s.", ...
                    options.compliance_V, reply);
            end
            writeline(h, ":OUTP ON");
            obj.getChannel("I_source"); % Also verifies that the output interlock permits operation.
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(obj, ~)
            writeline(obj.communicationHandle, ":SOUR:CURR?;:OUTP?;:STAT:MEAS:COND?");
        end

        function value = getReadChannelHelper(obj, ~)
            reply = strip(readline(obj.communicationHandle));
            fields = str2double(split(reply, ";"));
            if numel(fields) ~= 3 || contains(reply, ",") || ~isreal(fields) || any(~isfinite(fields)) || ...
                    ~ismember(fields(2), [0 1]) || fields(3) ~= fix(fields(3)) || fields(3) < 0 || fields(3) > 65535
                error("instrument_K6220:InvalidResponse", "Invalid 6220 current/output/status reply: %s", reply);
            end
            if fields(2) == 0
                error("instrument_K6220:OutputOff", "6220 output is off. Check the output and rear interlock.");
            end
            if bitget(uint16(fields(3)), 4) % Measurement condition register bit B3.
                error("instrument_K6220:Compliance", "6220 is in voltage compliance at a setpoint of %.9g A.", fields(1));
            end
            value = fields(1);
        end

        function setWriteChannelHelper(obj, ~, value)
            if ~isreal(value) || ~isfinite(value) || abs(value) > obj.currentRange_A
                error("instrument_K6220:CurrentRange", "Current must be within +/-%.9g A.", obj.currentRange_A);
            end
            writeline(obj.communicationHandle, sprintf(":SOUR:CURR %.12g", value));
        end
    end
end
