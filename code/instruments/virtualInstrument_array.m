classdef virtualInstrument_array < virtualInstrumentInterface
    % Write-only, 1-based index into arbitrary setpoints for a rack channel.
    % Out-of-range integer indices do nothing. Sweep 1..numel(values) with
    % numel(values) points and no ramp on index; destination limits still apply.

    properties
        setChannelName (1, 1) string
    end

    properties (SetAccess = private)
        values (:, 1) double = zeros(0, 1)
    end

    properties (Access = private)
        pendingChannelName (1, 1) string = ""
    end

    methods
        function obj = virtualInstrument_array(address, masterRackProxy, options)
            arguments
                address (1, 1) string {mustBeNonzeroLengthText}
                masterRackProxy (1, 1) instrumentRackProxy
                options.setChannelName (1, 1) string {mustBeNonzeroLengthText}
                options.values double = []
            end
            obj@virtualInstrumentInterface(address, masterRackProxy);
            obj.setChannelName = options.setChannelName;
            obj.setValues(options.values);
            obj.addChannel("index");
        end

        function set.setChannelName(obj, name)
            arguments
                obj
                name (1, 1) string {mustBeNonzeroLengthText}
            end
            obj.getMasterRackProxy().assertChannelsExist(name);
            obj.setChannelName = name;
        end

        function setValues(obj, values)
            arguments
                obj
                values double {mustBeReal, mustBeFinite}
            end
            if ~isempty(values) && ~isvector(values)
                error("virtualInstrument_array:InvalidValues", "Values must be a numeric row or column vector.");
            end
            obj.values = values(:);
        end
    end

    methods (Access = ?instrumentInterface)
        function value = getReadChannelHelper(~, ~) %#ok<STOUT> Write-only channel always errors.
            error("virtualInstrument_array:GetUnsupported", "The index channel is write-only.");
        end

        function setWriteChannelHelper(obj, ~, index)
            if ~isreal(index) || ~isfinite(index) || index ~= fix(index)
                error("virtualInstrument_array:InvalidIndex", "Index must be a finite real integer.");
            end
            obj.pendingChannelName = "";
            if index < 1 || index > numel(obj.values)
                return;
            end
            obj.getMasterRackProxy().rackSetWrite(obj.setChannelName, obj.values(index));
            obj.pendingChannelName = obj.setChannelName;
        end

        function TF = setCheckChannelHelper(obj, ~, ~)
            TF = strlength(obj.pendingChannelName) == 0 || ...
                obj.getMasterRackProxy().rackSetCheck(obj.pendingChannelName);
        end
    end
end
