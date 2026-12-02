classdef instrument_K6220 < instrumentInterface
    % Keithley 6220 DC source. Connecting preserves the setpoint and output state.
    % I_source (A) reads the programmed level and checks output and compliance.

    properties (SetAccess = immutable)
        currentRange_A (1, 1) double
        compliance_V (1, 1) double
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
            obj.compliance_V = options.compliance_V;
            obj.configureDC(obj.readDCSettings());
            % Programming resolution, e.g. 10 pA on the 200 nA range.
            resolution_A = 10^(floor(log10(obj.currentRange_A)) - 4);
            obj.addChannel("I_source", setTolerances = resolution_A);
        end

        function reset(obj)
            % Explicit reset zeros the current and turns the output off.
            writeline(obj.communicationHandle, "*RST");
            state = obj.readDCSettings();
            if state.current ~= 0 || state.output
                error("instrument_K6220:Reset", "6220 reset read back %.9g A and output %d. Expected 0 A and output off.", state.current, state.output);
            end
            obj.configureDC(state);
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end
    end

    methods (Access = private)
        function configureDC(obj, before)
            h = obj.communicationHandle;
            changeRange = before.range ~= obj.currentRange_A;
            % The 6220 can briefly go to zero while switching ranges.
            if changeRange && before.current ~= 0
                error("instrument_K6220:BiasedRangeChange", ...
                    "6220 has %.9g A programmed on its %.9g A range. Match currentRange_A to that range or set the current to zero before changing range.", ...
                    before.current, before.range);
            end
            complianceTolerance = 0.005 + eps(obj.compliance_V); % Half a 10 mV step.
            changeCompliance = abs(before.compliance - obj.compliance_V) > complianceTolerance;
            if ~changeRange && ~before.autoRange && ~changeCompliance
                return
            end
            if changeRange
                writeline(h, sprintf(":SOUR:CURR:RANG %.12g", obj.currentRange_A));
            elseif before.autoRange
                writeline(h, ":SOUR:CURR:RANG:AUTO OFF");
            end
            if changeCompliance
                writeline(h, sprintf(":SOUR:CURR:COMP %.12g", obj.compliance_V));
            end
            reply = strip(writeread(h, ":SYST:ERR?"));
            if str2double(extractBefore(reply, ",")) ~= 0
                error("instrument_K6220:Setup", "6220 setup failed at %s. %s", obj.address, reply);
            end
            after = obj.readDCSettings();
            if after.current ~= before.current || after.output ~= before.output || ...
                    after.range ~= obj.currentRange_A || after.autoRange || abs(after.compliance - obj.compliance_V) > complianceTolerance
                error("instrument_K6220:Setup", ...
                    "6220 setup readback at %s: %.9g A, output %d, range %.9g A, autorange %d, compliance %.9g V.", ...
                    obj.address, after.current, after.output, after.range, after.autoRange, after.compliance);
            end
        end

        function state = readDCSettings(obj)
            reply = strip(writeread(obj.communicationHandle, ...
                ":SOUR:CURR?;:OUTP?;:SOUR:CURR:RANG?;:SOUR:CURR:RANG:AUTO?;:SOUR:CURR:COMP?;:STAT:OPER:COND?"));
            fields = str2double(split(reply, ";"));
            if numel(fields) ~= 6 || contains(reply, ",") || ~isreal(fields) || any(~isfinite(fields)) || ...
                    ~all(ismember(fields([2 4]), [0 1])) || fields(3) <= 0 || fields(5) <= 0 || ...
                    fields(6) ~= fix(fields(6)) || fields(6) < 0 || fields(6) > 65535
                error("instrument_K6220:InvalidResponse", "Invalid 6220 DC settings reply: %s", reply);
            end
            if bitand(uint16(fields(6)), 8 + 32 + 64) % Sweeping, waiting for trigger, or waiting for arm.
                error("instrument_K6220:SourceBusy", "6220 is running or waiting for a trigger or arm event. Finish the sequence before DC setup.");
            end
            state = struct("current", fields(1), "output", fields(2), "range", fields(3), ...
                "autoRange", fields(4), "compliance", fields(5));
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
            reply = strip(writeread(obj.communicationHandle, ":OUTP?"));
            output = str2double(reply);
            if contains(reply, ",") || ~ismember(output, [0 1])
                error("instrument_K6220:InvalidResponse", "Invalid 6220 output state: %s", reply);
            elseif output == 0
                error("instrument_K6220:OutputOff", "6220 output is off. Enable the output before setting I_source.");
            end
            writeline(obj.communicationHandle, sprintf(":SOUR:CURR %.12g", value));
        end
    end
end
