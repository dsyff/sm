classdef instrument_LS336 < instrumentInterface
    % Lake Shore Model 336. Only the C-Mag He-3 insert shares Output 1.

    properties (Constant, Access = private)
        temperatureInputs = ["A", "B", "C", "D"];
    end

    properties (SetAccess = immutable)
        cMagHe3 (1,1) logical
    end

    properties
        % Operator declaration for the manually wired C-Mag Output 1.
        confirmedHeater (1,1) string {mustBeMember(confirmedHeater, ["", "sample", "pump"])} = "";
        outputOneStabilitySeconds (1,1) double {mustBeFinite, mustBeNonnegative} = 60;
    end

    properties (Access = private)
        stableSince = [];
        lastPoll = [];
    end

    methods
        function obj = instrument_LS336(address, options)
            arguments
                address (1,1) string
                options.cMagHe3 (1,1) logical = false
            end
            obj@instrumentInterface();
            handle = visadev(address);
            handle.Timeout = 1;
            configureTerminator(handle, "LF");

            obj.address = address;
            obj.communicationHandle = handle;
            obj.setTimeout = hours(2);
            obj.setInterval = seconds(10);
            obj.cMagHe3 = options.cMagHe3;

            for k = 1:4
                channel = "T_" + obj.temperatureInputs(k);
                if ~obj.cMagHe3 || k == 2
                    obj.addChannel(channel, setTolerances = 0.1);
                elseif k == 3
                    obj.addChannel(channel); % Condenser thermometer only
                else
                    obj.addChannel(channel, setTolerances = 0.05);
                end
            end
        end

        function flush(obj)
            flush(obj.communicationHandle);
        end

        function cooldown(obj)
            obj.setOutputOneAndTwo(0);
        end

        function warmup(obj)
            obj.setOutputOneAndTwo(300);
        end
    end

    methods (Access = ?instrumentInterface)
        function getWriteChannelHelper(obj, channelIndex)
            handle = obj.communicationHandle;
            if visastatus(handle)
                flush(handle);
            end
            writeline(handle, "KRDG? " + obj.temperatureInputs(channelIndex));
        end

        function getValues = getReadChannelHelper(obj, ~)
            getValues = obj.readNumericResponse();
        end

        function setWriteChannelHelper(obj, channelIndex, target_K)
            validateattributes(target_K, {'double'}, {'real', 'finite', 'nonnegative'});
            if ~obj.cMagHe3 || channelIndex == 2
                writeline(obj.communicationHandle, sprintf("SETP %d,%.12g", channelIndex, target_K));
            elseif channelIndex == 3
                error("instrument_LS336:CondenserReadOnly", ...
                    "The C-Mag He-3 condenser thermometer (Input C) is read-only.");
            else
                obj.setOutputOne(channelIndex, target_K);
            end
        end

        function TF = setCheckChannelHelper(obj, channelIndex, target_K)
            tolerance_K = obj.setTolerances{channelIndex};
            if ~obj.cMagHe3 || (channelIndex ~= 1 && channelIndex ~= 4)
                if target_K == 0
                    readback = obj.readNumericResponse("SETP? " + channelIndex);
                else
                    readback = obj.getChannel(obj.channelTable.channels(channelIndex));
                end
                TF = abs(readback - target_K) <= tolerance_K;
                return;
            end

            % Rack checks can run back to back. Keep the worker responsive between polls.
            TF = false;
            if ~isempty(obj.lastPoll) && toc(obj.lastPoll) < seconds(obj.setInterval)
                pause(0.05);
                return;
            end
            previous = obj.stableSince;
            obj.stableSince = []; % A failed query must also break the dwell.
            inBand = obj.outputOneInBand(channelIndex, target_K, tolerance_K);
            if target_K == 0
                TF = inBand;
            elseif inBand
                if isempty(previous)
                    previous = tic;
                end
                obj.stableSince = previous;
                TF = toc(previous) >= obj.outputOneStabilitySeconds;
            end
            if ~TF
                obj.lastPoll = tic;
            end
        end
    end

    methods (Access = ?virtualInstrument_LS336He3)
        % Non-channel device verification shared by normal SET checks and the
        % He-3 cycle, which has its own tolerance and dwell time.
        function [mode, temperature_K] = verifyOutputOne(obj, channelIndex, target_K)
            input = obj.temperatureInputs(channelIndex);
            settings = obj.readNumericResponse("OUTMODE? 1", 3);
            mode = settings(1);
            if settings(2) ~= channelIndex || ~(mode == 1 || (mode == 2 && input == "A"))
                error("instrument_LS336:OutputOneInput", ...
                    "Output 1 requires PID on %s (Zone also allowed on A). Found mode %g, input %g.", ...
                    input, mode, settings(2));
            end
            sensor = obj.readNumericResponse("INTYPE? " + input, 5);
            if sensor(5) ~= 1
                error("instrument_LS336:ControlUnits", "Select kelvin for Input %s.", input);
            end
            temperature_K = NaN;
            if target_K == 0
                return;
            end

            if (input == "A" && obj.confirmedHeater ~= "sample") || ...
                    (input == "D" && obj.confirmedHeater ~= "pump")
                error("instrument_LS336:HeaterConfirmation", ...
                    "Check the Output 1 cable and set confirmedHeater to ""sample"" for A or ""pump"" for D.");
            end

            % Both interchangeable heaters are rated 15 W at 25 ohms (insert manual, p. 4).
            heater = obj.readNumericResponse("HTRSET? 1", 4);
            userLimit = heater(2) == 0 && heater(3) >= 0.1 && heater(3) <= sqrt(15 / 25);
            if heater(1) ~= 1 || ~(heater(2) == 1 || userLimit)
                error("instrument_LS336:OutputOneHeaterRating", ...
                    "Output 1 requires 25 ohms and the 0.707 A preset or a user limit of 0.100 to 0.774 A.");
            end
            temperature_K = obj.readNumericResponse("KRDG? " + input);
            status = obj.readNumericResponse("RDGST? " + input);
            if status ~= 0 || temperature_K < 0
                error("instrument_LS336:InvalidControlReading", ...
                    "Invalid Input %s reading (%g K, RDGST %g).", input, temperature_K, status);
            end
            limit_K = obj.readNumericResponse("TLIMIT? " + input);
            if limit_K ~= 0 && max(target_K, temperature_K) >= limit_K
                error("instrument_LS336:TemperatureLimit", ...
                    "Input %s or its target reaches the configured limit of %g K.", input, limit_K);
            end
        end

        function TF = outputOneInBand(obj, channelIndex, target_K, tolerance_K)
            [mode, temperature_K] = obj.verifyOutputOne(channelIndex, target_K);
            ramping = obj.checkSetpoint(target_K, 0);
            if target_K == 0
                TF = ~ramping;
                return;
            end
            range = obj.readNumericResponse("RANGE? 1");
            if ~ismember(range, 0:3) || (range == 0 && ~(mode == 2 && ramping))
                error("instrument_LS336:HeaterRangeOff", "Expected Output 1 to be heating. RANGE? returned %g.", range);
            end
            if channelIndex == 4 && range ~= 2 + (target_K > 30)
                error("instrument_LS336:PumpRangeChanged", "The sorption heater range changed during control.");
            end
            TF = ~ramping && temperature_K >= target_K - tolerance_K && temperature_K <= target_K + tolerance_K;
        end
    end

    methods (Access = private)
        function setOutputOneAndTwo(obj, target_K)
            if obj.cMagHe3
                if target_K ~= 0
                    error("instrument_LS336:He3WarmupDisabled", ...
                        "Automated warmup is disabled for the C-Mag He-3 insert. Follow the insert warmup procedure.");
                end
                mode = obj.readNumericResponse("OUTMODE? 1", 3);
                inputIndex = mode(2);
                if ~ismember(inputIndex, [1 4])
                    error("instrument_LS336:OutputOneInput", "Expected Output 1 on Input A or D.");
                end
                obj.setOutputOne(inputIndex, 0);
            else
                writeline(obj.communicationHandle, sprintf("SETP 1,%g", target_K));
            end
            writeline(obj.communicationHandle, sprintf("SETP 2,%g", target_K));
        end

        function setOutputOne(obj, channelIndex, target_K)
            obj.stableSince = [];
            obj.lastPoll = [];
            if visastatus(obj.communicationHandle)
                flush(obj.communicationHandle);
            end
            if channelIndex == 4 && target_K == 0
                % Allow shutdown even after a sensor fault. Never switch off a reassigned output.
                settings = obj.readNumericResponse("OUTMODE? 1", 3);
                if settings(2) ~= 4
                    error("instrument_LS336:OutputOneInput", ...
                        "Output 1 no longer uses Input D. Check the heater at the controller.");
                end
                obj.setRange(0);
            end
            mode = obj.verifyOutputOne(channelIndex, target_K);
            if mode == 2
                current_K = obj.readNumericResponse("SETP? 1");
                ramp = obj.readNumericResponse("RAMP? 1", 2);
                path = target_K;
                if ramp(1) == 1 && ramp(2) > 0
                    path = [current_K, target_K];
                end
                lower_K = -Inf;
                for k = 1:10
                    zone = obj.readNumericResponse("ZONE? 1," + k, 8);
                    upper_K = zone(1);
                    if upper_K == 0
                        break;
                    end
                    if upper_K <= lower_K || upper_K < 0
                        error("instrument_LS336:SampleZoneBounds", "Invalid upper bound in Output 1 Zone %d.", k);
                    end
                    if upper_K >= min(path) && lower_K < max(path) && ~ismember(zone(7), [0 1])
                        error("instrument_LS336:SampleZoneInput", "Output 1 Zone %d must use A or Default.", k);
                    end
                    if target_K > 0 && lower_K < target_K && target_K <= upper_K
                        range = zone(6);
                        if lower_K < current_K && current_K <= upper_K
                            % Staying in a zone retains its live settings.
                            range = obj.readNumericResponse("RANGE? 1");
                        end
                        if ~ismember(range, 1:3)
                            error("instrument_LS336:SampleZoneHeaterRange", "Output 1 Zone %d has no active heater range.", k);
                        end
                    end
                    lower_K = upper_K;
                    if upper_K >= max(path)
                        break;
                    end
                end
                if lower_K < max(path)
                    error("instrument_LS336:SampleZoneMissing", "Output 1 zones do not cover the setpoint path.");
                end
            end

            changeRange = mode == 1 && target_K > 0;
            if changeRange
                current = obj.readNumericResponse("RANGE? 1");
                if ~ismember(current, 0:3)
                    error("instrument_LS336:UnexpectedHeaterRange", "Unexpected Output 1 range %g.", current);
                end
                requested = max(1, current);
                if channelIndex == 4
                    requested = 2 + (target_K > 30);
                end
                if current > requested
                    obj.setRange(requested);
                end
            end
            writeline(obj.communicationHandle, sprintf("SETP 1,%.12g", target_K));
            ramping = obj.checkSetpoint(target_K, 2);
            if changeRange && current < requested
                % A ramp can start from a previous sample setpoint above the
                % pump target. Do not apply more power on that downward ramp.
                if channelIndex == 4 && ramping && obj.readNumericResponse("SETP? 1") > target_K
                    error("instrument_LS336:PumpRamp", "Cannot raise pump power while ramping down from above %g K.", target_K);
                end
                if obj.verifyOutputOne(channelIndex, target_K) ~= mode
                    error("instrument_LS336:OutputModeChanged", "Output 1 left PID control before the range change.");
                end
                obj.setRange(requested);
            end
        end

        function setRange(obj, range)
            writeline(obj.communicationHandle, "RANGE 1," + range);
            pause(0.1);
            actual = obj.readNumericResponse("RANGE? 1");
            if actual ~= range
                error("instrument_LS336:HeaterRangeRejected", ...
                    "Output 1 reports range %g after requesting %d. Check the controller.", actual, range);
            end
        end

        function ramping = checkSetpoint(obj, target_K, timeoutSeconds)
            started = tic;
            while true
                ramping = obj.readNumericResponse("RAMPST? 1");
                if ~ismember(ramping, [0 1])
                    error("instrument_LS336:RampStatus", "Unexpected Output 1 ramp status %g.", ramping);
                end
                if ramping
                    return; % Verify the final setpoint when the ramp ends.
                end
                reported = obj.readNumericResponse("SETP? 1");
                if abs(reported - target_K) <= 0.01
                    return;
                end
                if toc(started) >= timeoutSeconds
                    error("instrument_LS336:SetpointReadback", ...
                        "Output 1 reports %g K after requesting %g K.", reported, target_K);
                end
                pause(0.1);
            end
        end

        function values = readNumericResponse(obj, command, count)
            if nargin >= 2
                writeline(obj.communicationHandle, command);
            end
            if nargin < 3
                count = 1;
            end
            response = strip(readline(obj.communicationHandle));
            values = str2double(split(response, ","));
            if numel(values) ~= count || ~isreal(values) || any(~isfinite(values))
                error("instrument_LS336:UnexpectedResponse", ...
                    "Expected %d numeric LS336 response fields, got '%s'.", count, response);
            end
        end
    end
end
