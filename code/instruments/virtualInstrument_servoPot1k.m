classdef virtualInstrument_servoPot1k < virtualInstrumentInterface
    % Nominal linear 0..1000 ohm calibration; resistance is inferred from position.
    properties (SetAccess = immutable, GetAccess = private)
        positionChannelName (1, 1) string
        tickAt0Ohm (1, 1) double
        tickAtMaxOhm (1, 1) double
    end
    methods
        function obj = virtualInstrument_servoPot1k(address, masterRackProxy, options)
            arguments
                address (1, 1) string
                masterRackProxy (1, 1) instrumentRackProxy
                options.positionChannelName (1, 1) string {mustBeNonzeroLengthText}
                options.tickAt0Ohm (1, 1) double {mustBeInteger, mustBeInRange(options.tickAt0Ohm, 0, 4095)} = 3420
                options.tickAtMaxOhm (1, 1) double {mustBeInteger, mustBeInRange(options.tickAtMaxOhm, 0, 4095)} = 150
            end
            obj@virtualInstrumentInterface(address, masterRackProxy);
            if options.tickAt0Ohm == options.tickAtMaxOhm
                error("servoPot1k:InvalidCalibration", "The two calibration ticks must differ.");
            end
            masterRackProxy.assertChannelsExist(options.positionChannelName);
            obj.positionChannelName = options.positionChannelName;
            obj.tickAt0Ohm = options.tickAt0Ohm;
            obj.tickAtMaxOhm = options.tickAtMaxOhm;
            % One tick includes rounding of a requested resistance to servo ticks.
            obj.addChannel("resistance_ohm", setTolerances = 1000 / abs(obj.tickAtMaxOhm - obj.tickAt0Ohm));
        end
    end
    methods (Access = ?instrumentInterface)
        function value = getReadChannelHelper(obj, ~)
            position = obj.getMasterRackProxy().rackGet(obj.positionChannelName);
            value = 1000 * (position * 4096 / 360 - obj.tickAt0Ohm) / (obj.tickAtMaxOhm - obj.tickAt0Ohm);
        end
        function setWriteChannelHelper(obj, ~, value)
            if ~isfinite(value) || value < 0 || value > 1000
                error("servoPot1k:InvalidResistance", "Resistance must be finite and within 0..1000 ohm.");
            end
            tick = round(obj.tickAt0Ohm + value / 1000 * (obj.tickAtMaxOhm - obj.tickAt0Ohm));
            obj.getMasterRackProxy().rackSetWrite(obj.positionChannelName, tick * 360 / 4096);
        end
        function TF = setCheckChannelHelper(obj, channelIndex, target)
            TF = obj.getMasterRackProxy().rackSetCheck(obj.positionChannelName) ...
                && abs(obj.getReadChannelHelper(channelIndex) - target) <= obj.setTolerances{channelIndex};
        end
    end
end
