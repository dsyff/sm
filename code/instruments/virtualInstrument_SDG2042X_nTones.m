classdef virtualInstrument_SDG2042X_nTones < virtualInstrumentInterface
    % Sweep the enabled prefix of mixed tones 3..72, leaving tones 1 and 2 alone.
    % n_tones=2 enables tones 3 and 4 and disables tones 5..72.

    properties (SetAccess = immutable)
        toneOnChannelNames (70, 1) string
    end

    methods
        function obj = virtualInstrument_SDG2042X_nTones(address, masterRackProxy, options)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
                masterRackProxy (1, 1) instrumentRackProxy
                options.toneOnChannelNames (70, 1) string = "mix_on_" + (3:72).'
            end
            obj@virtualInstrumentInterface(address, masterRackProxy);
            obj.toneOnChannelNames = options.toneOnChannelNames;
            masterRackProxy.assertChannelsExist(obj.toneOnChannelNames);
            obj.addChannel("n_tones");
        end
    end

    methods (Access = ?instrumentInterface)
        function value = getReadChannelHelper(obj, ~)
            value = sum(obj.getMasterRackProxy().rackGet(obj.toneOnChannelNames));
        end

        function setWriteChannelHelper(obj, ~, value)
            if ~isreal(value) || ~isfinite(value) || value ~= fix(value) || value < 0 || value > 70
                error("SDG2042X:InvalidToneCount", "n_tones must be an integer from 0 to 70.");
            end
            obj.getMasterRackProxy().rackSetWrite(obj.toneOnChannelNames, double((1:70).' <= value));
        end

        function TF = setCheckChannelHelper(obj, ~, ~)
            TF = obj.getMasterRackProxy().rackSetCheck(obj.toneOnChannelNames);
        end
    end
end
