classdef virtualInstrument_LS336He3 < virtualInstrumentInterface
    % C-Mag He-3 sorption cycle. Run explicitly with recondenseHe3().

    properties (Access = private)
        cycleActive = false;
    end

    methods
        function obj = virtualInstrument_LS336He3(address, masterRackProxy)
            obj@virtualInstrumentInterface(address, masterRackProxy);
            masterRackProxy.assertChannelsExist("T_SORP");
            obj.addChannel("cycleActive");
        end

        function recondenseHe3(obj)
            rack = obj.getMasterRackProxy();
            % Even an immediate rack write is clipped to the current software
            % limits. A positive lower limit would turn shutdown into heating.
            target_K = 40;
            channel = rack.assertChannelsExist("T_SORP");
            if channel.channels ~= "T_D" || channel.softwareMins{1} > 0 || ...
                    channel.softwareMaxs{1} < target_K || isfinite(channel.rampRates{1})
                error("virtualInstrument_LS336He3:PumpChannel", ...
                    "T_SORP must map to T_D, allow 0 and 40 K, and have no software ramp.");
            end
            % Only the controller can verify feedback assignment, limits and
            % the active ramp. All temperature writes go through the rack.
            controller = rack.getReviewedInstrumentHandleForNonChannelMethod( ...
                channel.instrumentFriendlyNames, "instrument_LS336", "He-3 heater and feedback verification");
            if ~controller.cMagHe3 || obj.cycleActive
                error("virtualInstrument_LS336He3:Unavailable", ...
                    "Recondensation requires the C-Mag He-3 setup and no active cycle.");
            end

            tolerance_K = 0.2;
            dwellSeconds = 30;
            timeout = seconds(controller.setTimeout);
            interval = seconds(controller.setInterval);
            validateattributes([timeout, interval], {'double'}, {'finite', 'positive'});
            interval = min(interval, 10);
            controller.verifyOutputOne(4, target_K);

            obj.cycleActive = true;
            cleanup = onCleanup(@() obj.stopHeating());
            rack.rackSetWrite("T_SORP", target_K);
            started = tic;
            stable = [];
            while true
                inBand = controller.outputOneInBand(4, target_K, tolerance_K);
                remaining = timeout - toc(started);
                if remaining <= 0
                    error("virtualInstrument_LS336He3:WarmupTimeout", ...
                        "The pump did not stabilize at 40 K within %g minutes.", timeout / 60);
                end
                if ~inBand
                    stable = [];
                elseif isempty(stable)
                    stable = tic;
                elseif toc(stable) >= dwellSeconds
                    break;
                end
                pause(min(interval, remaining));
            end

            experimentContext.print("He-3 pump stable at 40 K. Starting the 60-minute hold.");
            held = tic;
            for elapsedMinutes = 10:10:60
                while toc(held) < elapsedMinutes * 60
                    pause(max(0, min(interval, elapsedMinutes * 60 - toc(held))));
                    if ~controller.outputOneInBand(4, target_K, tolerance_K)
                        error("virtualInstrument_LS336He3:HoldInterrupted", ...
                            "The pump left the 40 +/- 0.2 K band or began ramping during the hold.");
                    end
                end
                experimentContext.print("He-3 recondense: %d/60 min elapsed.", elapsedMinutes);
            end
            obj.stopHeating(); % Propagate a shutdown failure to the caller on normal completion.
        end
    end

    methods (Access = ?instrumentInterface)
        function value = getReadChannelHelper(obj, ~)
            value = double(obj.cycleActive);
        end
    end

    methods (Access = private)
        function stopHeating(obj)
            if obj.cycleActive
                obj.cycleActive = false;
                obj.getMasterRackProxy().rackSetWriteImmediate("T_SORP", 0);
            end
        end
    end
end
