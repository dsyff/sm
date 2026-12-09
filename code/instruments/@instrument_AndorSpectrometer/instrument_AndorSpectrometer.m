classdef instrument_AndorSpectrometer < instrumentInterface
    % Andor CCD's that are supported by Andor SDK2 in full vertical binning mode
    % Supports indexed access to the spectrum captured from the CCD.
    % Setting the "pixel_index" channel stores the requested index. Getting
    % "counts_single", "counts_double", or "counts_triple" returns the
    % corresponding pixel counts. Repeated requests for the same index trigger
    % a fresh acquisition sized to the requested channel.
    
    properties (Constant, Access = private)
        % SDK indices are camera-dependent; cameraInfo reports the corresponding values.
        DEFAULT_VSSpeed = int32(1);
        DEFAULT_HSSPEED = int32(0);
        DEFAULT_PREAMP_GAIN = int32(1);
        DEFAULT_OUTAMP_TYPE = int32(0);
        %more settings
        DEFAULT_AD_CHANNEL = int32(0);
        % DEFAULT_VSAMPLITUDE retained for reference; VSAmplitude is not actively configured
        % DEFAULT_VSAMPLITUDE = int32(0);
        DEFAULT_EXPOSURE = 0.1; % seconds
        DEFAULT_TRIGGER_MODE = int32(0); % Internal trigger
        STATUS_POLL_DELAY = 0.05; % matlab pause in loop waiting for acquisition
        
        % Andor SDK constants. do not change
        READ_MODE_FVB = int32(0);       % Full vertical binning
        READ_MODE_IMAGE = int32(4);     % Full image readout
        ACQ_MODE_SINGLE_SCAN = int32(1);

        DRV_SUCCESS = int32(20002);
        TEMP_STATUS_MIN = int32(20034);
        TEMP_STATUS_MAX = int32(20042);
        DRV_IDLE = int32(20073);
        
        PIXELMODE_8_BIT = uint32(1);
        PIXELMODE_14_BIT = uint32(2);
        PIXELMODE_16_BIT = uint32(4);
        PIXELMODE_32_BIT = uint32(8);
        PIXELMODE_COLOR_SHIFT = uint32(16);
        ATSPECTROGRAPH_LIB_ALIAS = "atspectrograph_lib";
    end
    
    properties (Access = private)
        exposureTime (1, 1) double = instrument_AndorSpectrometer.DEFAULT_EXPOSURE;
        currentIndex (1, 1) double = 1;
        requestedMask logical = [];
        spectrumData_1 double = [];
        spectrumData_2 double = [];
        spectrumData_3 double = [];
        wavelengthData double = [];
        pixelCount (1, 1) uint32 = 0;
        pendingCounts double = NaN;
        pendingWavelength double = NaN;
        currentTemperature double = NaN;
        lastTemperatureStatus int32 = int32(0);
        currentCenterWavelength double = NaN;
        currentGrating (1, 1) double = NaN;
        spectrographDevice (1, 1) int32 = int32(0);
        spectrographInitialized (1, 1) logical = false;
        needsAcquisition (1, 1) logical = true;
        cachedAcquisitionCount (1, 1) double = 0;
        lastAcquisitionTime (1, 1) datetime = NaT
        cameraHandles int32 = int32.empty(1, 0);
        cameraConfigured logical = false(1, 0);
        cameraIndex (1, 1) double = 0;
        temperatureTargets double = [];
        currentOutputPort (1, 1) double = NaN;
        cameraCapabilities
    end
    
    properties (Access = public)
        minTimeBetweenAcquisitions_s (1, 1) double = 300;
    end
    
    properties (GetAccess = public, SetAccess = private)
        xPixels (1, 1) uint32 = 0;
        yPixels (1, 1) uint32 = 0;
        bitDepth (1, 1) uint32 = 0; % bit depth of ADC of chosen channel
        preAmpGainMax (1, 1) uint32 = 0;
        vsSpeedMax (1, 1) uint32 = 0;
        hsSpeedMax (1, 1) uint32 = 0;
        % vsAmplitudeMax (1, 1) uint32 = 0;  % VSAmplitude limits currently unused
        pixelModeColorValue (1, 1) uint32 = 0;
        pixelSizeX (1, 1) double = NaN;
        pixelSizeY (1, 1) double = NaN;
        spectrographGratingCount (1, 1) int32 = int32(0);
        cameraSerialNumber (1, 1) double = NaN;
        cameraName (1, 1) string = "";
        availableCameras table = table();
        temperatureRange_C (1, 2) double = [NaN NaN]; % SDK limits, not air-cooling limits
    end
    
    methods
        
        function obj = instrument_AndorSpectrometer(address, options)
            arguments
                address (1, 1) string = "AndorSpectrometer";
                options.cameraSerialNumber (1, 1) double = NaN;
            end
            
            obj@instrumentInterface();
            
            obj.address = address;
            experimentContext.print("instrument_AndorSpectrometer: Loading cameras and spectrograph...");
            try
                requestedSerial = options.cameraSerialNumber;
                dllDir = fullfile(fileparts(which(class(obj))), "dlls");
                for name = ["ATMCD64CS.dll", "atmcd64d.dll", "atspectrograph.dll", "libusb0.dll", "ftd2xx.dll"]
                    if ~isfile(fullfile(dllDir, name))
                        error("instrument_AndorSpectrometer:MissingDependency", "Missing Andor dependency: %s", fullfile(dllDir, name));
                    end
                end
                setenv("PATH", dllDir + ";" + string(getenv("PATH")));
                NET.addAssembly(fullfile(dllDir, "ATMCD64CS.dll"));
                obj.communicationHandle = ATMCD64CS.AndorSDK();
                handle = obj.communicationHandle;
                [ret, count] = handle.GetAvailableCameras(int32(0));
                obj.checkCCDStatus(ret, "GetAvailableCameras");
                if count == 0
                    error("instrument_AndorSpectrometer:NoCameras", "No SDK2 cameras detected. Check power, USB drivers and other camera applications.");
                end
                serials = zeros(double(count), 1);
                names = strings(double(count), 1);
                for k = 1:double(count)
                    [ret, cameraHandle] = handle.GetCameraHandle(int32(k - 1), int32(0));
                    obj.checkCCDStatus(ret, "GetCameraHandle");
                    obj.checkCCDStatus(handle.SetCurrentCamera(cameraHandle), "SetCurrentCamera");
                    obj.checkCCDStatus(handle.Initialize(char(dllDir)), "Initialize");
                    obj.cameraHandles(end + 1) = cameraHandle; % Track each successful initialization for cleanup.
                    [ret, serial] = handle.GetCameraSerialNumber(int32(0));
                    obj.checkCCDStatus(ret, "GetCameraSerialNumber");
                    [ret, name] = handle.GetHeadModel(blanks(260));
                    obj.checkCCDStatus(ret, "GetHeadModel");
                    serials(k) = double(serial);
                    names(k) = strtrim(string(name));
                end
                obj.availableCameras = table(serials, names, VariableNames = ["serialNumber", "name"]);
                obj.cameraConfigured = false(1, double(count));
                obj.temperatureTargets = nan(1, double(count));
                if isnan(requestedSerial)
                    if count ~= 1
                        error("instrument_AndorSpectrometer:CameraSelectionRequired", ...
                            "Multiple cameras detected (%s). Supply cameraSerialNumber in the constructor.", join(string(serials), ", "));
                    end
                    requestedSerial = serials(1);
                end
                obj.selectCamera(requestedSerial);
                obj.initializeSpectrograph();
            catch initializationError
                obj.shutdownSpectrograph();
                obj.shutdownCamera();
                rethrow(initializationError);
            end
            experimentContext.print("instrument_AndorSpectrometer: Startup complete—temperature, wavelength, and grating channels ready.");
            obj.addChannel("temperature_C", setTolerances = 2);
            obj.addChannel("exposure_time");
            obj.addChannel("center_wavelength_nm", setTolerances = 1E-2);
            obj.addChannel("grating");
            obj.addChannel("pixel_index");
            obj.addChannel("wavelength_nm");
            obj.addChannel("counts_single");
            obj.addChannel("counts_double", uint64(2));
            obj.addChannel("counts_triple", uint64(3));
            obj.addChannel("camera_serial");
            obj.addChannel("camera_output_port"); % 0 direct, 1 side
            
        end
        
        function delete(obj)
            obj.shutdownCamera();
            obj.shutdownSpectrograph();
        end
        
        function flush(~)
            % No buffered commands to flush
        end
        
        function image = acquireImage(obj)
            % ACQUIREIMAGE captures a full 2D frame from the detector.
            % Returns double precision matrix sized [yPixels, xPixels].
            
            obj.selectSDKCamera();
            if ~bitand(uint32(obj.cameraCapabilities.ulReadModes), uint32(1))
                error("instrument_AndorSpectrometer:ImageModeUnavailable", "Camera %g does not support full-image readout.", obj.cameraSerialNumber);
            end
            handle = obj.communicationHandle;
            
            obj.checkCCDStatus(handle.SetReadMode(obj.READ_MODE_IMAGE), "SetReadModeImage");
            cleanupReadMode = onCleanup(@() obj.checkCCDStatus(handle.SetReadMode(obj.READ_MODE_FVB), "SetReadMode"));
            
            obj.checkCCDStatus(handle.SetImage(int32(1), int32(1), int32(1), int32(obj.xPixels), int32(1), int32(obj.yPixels)), "SetImage");
            obj.checkCCDStatus(handle.StartAcquisition(), "StartAcquisitionImage");
            obj.waitForAcquisitionCompletion(handle, "GetStatusImage");
            
            totalPixels = double(obj.xPixels) * double(obj.yPixels);
            buffer = NET.createArray("System.Int32", totalPixels);
            ret = handle.GetAcquiredData(buffer, uint32(totalPixels));
            obj.checkCCDStatus(ret, "GetAcquiredDataImage");
            
            image = reshape(double(buffer), [double(obj.xPixels), double(obj.yPixels)]).';
            
            obj.checkForSaturation(image, "Image");
            
            obj.invalidateSpectrumCache();
            clear cleanupReadMode; % ensures read mode reset before returning
        end

        function info = currentGratingInfo(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            gratingIndex = obj.currentGrating;

            linesPerMm = single(0);
            blazeBuffer = blanks(64);
            homeFlag = int32(0);
            offsetFlag = int32(0);

            [ret, linesPerMm, blazeBuffer, homeFlag, offsetFlag] = calllib(libAlias, ...
                'ATSpectrographGetGratingInfo', obj.spectrographDevice, gratingIndex, linesPerMm, blazeBuffer, int32(numel(blazeBuffer)), homeFlag, offsetFlag);
            obj.checkSpectrographStatus(ret, "ATSpectrographGetGratingInfo");

            blazeText = strtrim(blazeBuffer(blazeBuffer ~= 0));

            info = struct();
            info.index = gratingIndex;
            info.lines_per_mm = double(linesPerMm);
            info.blaze = blazeText;
            info.home = logical(homeFlag);
            info.offset = double(offsetFlag);

            experimentContext.print("instrument_AndorSpectrometer: Grating %d -> lines/mm: %.3f, blaze: %s, home: %d, offset: %.0f", ...
                info.index, info.lines_per_mm, blazeText, info.home, info.offset);
        end

        function info = cameraInfo(obj)
            % Plain MATLAB data can be returned through engine.evalOnEngine.
            obj.selectSDKCamera();
            obj.getWriteChannelHelper(1);
            obj.refreshExposureTime();
            [ret, coolerOn] = obj.communicationHandle.IsCoolerOn(int32(0));
            obj.checkCCDStatus(ret, "IsCoolerOn");
            obj.getWriteChannelHelper(11);
            info = struct("serialNumber", obj.cameraSerialNumber, "name", obj.cameraName, ...
                "availableCameras", obj.availableCameras, "xPixels", obj.xPixels, "yPixels", obj.yPixels, ...
                "pixelSize_um", [obj.pixelSizeX obj.pixelSizeY], "bitDepth", obj.bitDepth, ...
                "temperature_C", obj.currentTemperature, "temperatureStatusCode", obj.lastTemperatureStatus, ...
                "temperatureTargetCommanded_C", obj.temperatureTargets(obj.cameraIndex), ...
                "temperatureRange_C", obj.temperatureRange_C, "coolerOn", logical(coolerOn), ...
                "exposure_s", obj.exposureTime, "outputPort", obj.currentOutputPort, ...
                "readMode", "full vertical binning", "acquisitionMode", "single scan", "triggerMode", "internal", ...
                "adChannel", obj.DEFAULT_AD_CHANNEL, "outputAmplifier", obj.DEFAULT_OUTAMP_TYPE, ...
                "preAmpGainIndex", NaN, "preAmpGain", NaN, "horizontalSpeedIndex", NaN, ...
                "horizontalSpeed_MHz", NaN, "verticalSpeedIndex", NaN, "verticalSpeed_us", NaN);
            if bitand(uint32(obj.cameraCapabilities.ulSetFunctions), uint32(512))
                [ret, gain] = obj.communicationHandle.GetPreAmpGain(obj.DEFAULT_PREAMP_GAIN, single(0));
                obj.checkCCDStatus(ret, "GetPreAmpGain");
                info.preAmpGainIndex = obj.DEFAULT_PREAMP_GAIN;
                info.preAmpGain = double(gain);
            end
            if bitand(uint32(obj.cameraCapabilities.ulSetFunctions), uint32(2))
                [ret, speed] = obj.communicationHandle.GetHSSpeed(obj.DEFAULT_AD_CHANNEL, obj.DEFAULT_OUTAMP_TYPE, obj.DEFAULT_HSSPEED, single(0));
                obj.checkCCDStatus(ret, "GetHSSpeed");
                info.horizontalSpeedIndex = obj.DEFAULT_HSSPEED;
                info.horizontalSpeed_MHz = double(speed);
            end
            if bitand(uint32(obj.cameraCapabilities.ulSetFunctions), uint32(1))
                [ret, speed] = obj.communicationHandle.GetVSSpeed(obj.DEFAULT_VSSpeed, single(0));
                obj.checkCCDStatus(ret, "GetVSSpeed");
                info.verticalSpeedIndex = obj.DEFAULT_VSSpeed;
                info.verticalSpeed_us = double(speed);
            end
            if nargout == 0
                experimentContext.print("%s", formattedDisplayText(info));
                experimentContext.print("Available cameras:\n%s", formattedDisplayText(obj.availableCameras));
                experimentContext.print("Camera/port selection is independent. Readout indices describe this driver's applied settings; NaN means not configured. Temperature range is the SDK range, not guaranteed air cooling.");
            end
        end

        function ccdCounts = flushCCD(obj)
            ccdCounts = [];
            handle = obj.communicationHandle;
            if isempty(handle)
                error("instrument_AndorSpectrometer:FlushCCDUnavailable", ...
                    "Cannot flush the CCD because the camera communication handle is unavailable.");
            end

        end

    end
    
    methods (Access = ?instrumentInterface)
        
        function getWriteChannelHelper(obj, channelIndex)
            obj.selectSDKCamera();
            switch channelIndex
                case 1 % temperature_C
                    handle = obj.communicationHandle;
                    temperature = int32(0);
                    [ret, temperature] = handle.GetTemperature(temperature);
                    obj.lastTemperatureStatus = ret;
                    if ret ~= obj.DRV_SUCCESS && ~(ret >= obj.TEMP_STATUS_MIN && ret <= obj.TEMP_STATUS_MAX)
                        obj.checkCCDStatus(ret, "GetTemperature");
                    end
                    obj.currentTemperature = double(temperature);
                case 2 % exposure_time
                    obj.refreshExposureTime();
                case 3 % center_wavelength_nm
                    obj.refreshSpectrographCenterWavelength();
                case 4 % grating
                    obj.refreshSpectrographGrating();
                case 5 % pixel_index
                    % Nothing required before returning the current index
                case 6 % wavelength_nm
                    obj.ensureWavelengthCache();
                    obj.pendingWavelength = obj.wavelengthData(obj.currentIndex);
                case 7 % counts_single
                    obj.prepareCountsForChannel(1);
                case 8 % counts_double
                    obj.prepareCountsForChannel(2);
                case 9 % counts_triple
                    obj.prepareCountsForChannel(3);
                case 10 % camera_serial
                    [ret, serial] = obj.communicationHandle.GetCameraSerialNumber(int32(0));
                    obj.checkCCDStatus(ret, "GetCameraSerialNumber");
                    obj.cameraSerialNumber = double(serial);
                case 11 % camera_output_port
                    [ret, port] = calllib(obj.ATSPECTROGRAPH_LIB_ALIAS, "ATSpectrographGetFlipperMirror", ...
                        obj.spectrographDevice, "OUTPUT_FLIPPER", int32(0));
                    obj.checkSpectrographStatus(ret, "ATSpectrographGetFlipperMirror");
                    portIndex = find(["DIRECT", "SIDE"] == string(port));
                    if ~isscalar(portIndex)
                        error("instrument_AndorSpectrometer:OutputPort", "Unexpected output port returned by the spectrograph: %s.", string(port));
                    end
                    if obj.currentOutputPort ~= portIndex - 1
                        obj.wavelengthData = [];
                        obj.invalidateSpectrumCache();
                    end
                    obj.currentOutputPort = portIndex - 1;
            end
        end
        
        function getValues = getReadChannelHelper(obj, channelIndex)
            switch channelIndex
                case 1 % temperature_C
                    getValues = obj.currentTemperature;
                case 2 % exposure_time
                    getValues = obj.exposureTime;
                case 3 % center_wavelength_nm
                    getValues = obj.currentCenterWavelength;
                case 4 % grating
                    getValues = obj.currentGrating;
                case 5 % pixel_index
                    getValues = obj.currentIndex;
                case 6 % wavelength_nm
                    getValues = obj.pendingWavelength;
                    obj.pendingWavelength = NaN;
                case {7, 8, 9} % counts_single/counts_double/counts_triple
                    getValues = obj.pendingCounts;
                    obj.pendingCounts = NaN;
                case 10
                    getValues = obj.cameraSerialNumber;
                case 11
                    getValues = obj.currentOutputPort;
            end
        end
        
        function setWriteChannelHelper(obj, channelIndex, setValues)
            obj.selectSDKCamera();
            switch channelIndex
                case 1 % temperature_C
                    targetTemperature = setValues(1);
                    if ~isfinite(targetTemperature) || targetTemperature < obj.temperatureRange_C(1) || targetTemperature > obj.temperatureRange_C(2)
                        error("instrument_AndorSpectrometer:TemperatureRange", "Camera %g accepts temperature setpoints in [%g, %g] C (SDK limits).", ...
                            obj.cameraSerialNumber, obj.temperatureRange_C(1), obj.temperatureRange_C(2));
                    end
                    handle = obj.communicationHandle;
                    targetTemperatureInt = int32(round(targetTemperature));
                    obj.checkCCDStatus(handle.SetTemperature(targetTemperatureInt), "SetTemperature");
                    obj.temperatureTargets(obj.cameraIndex) = double(targetTemperatureInt);
                    obj.checkCCDStatus(handle.CoolerON(), "CoolerON");
                    obj.currentTemperature = NaN;
                    obj.lastTemperatureStatus = int32(0);
                    obj.invalidateSpectrumCache();
                case 2 % exposure_time
                    newExposure = setValues(1);
                    assert(newExposure > 0, "instrument_AndorSpectrometer:InvalidExposure", ...
                        "Exposure time must be positive.");
                    obj.exposureTime = newExposure;
                    handle = obj.communicationHandle;
                    obj.checkCCDStatus(handle.SetExposureTime(obj.exposureTime), "SetExposureTime");
                    obj.invalidateSpectrumCache();
                case 3 % center_wavelength_nm
                    newCenter = setValues(1);
                    isValidCenter = isscalar(newCenter) && isfinite(newCenter) && newCenter > 0;
                    assert(isValidCenter, ...
                        "instrument_AndorSpectrometer:InvalidCenterWavelength", ...
                        "Center wavelength must be a positive, finite scalar value in nanometers.");
                    libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
                    obj.checkSpectrographStatus(calllib(libAlias, 'ATSpectrographSetWavelength', obj.spectrographDevice, single(newCenter)), "ATSpectrographSetWavelength");
                    obj.currentCenterWavelength = newCenter;
                    obj.invalidateSpectrumCache();
                    obj.updateWavelengthCache();
                case 4 % grating
                    newGrating = setValues(1);
                    assert(newGrating == round(newGrating), ...
                        "instrument_AndorSpectrometer:InvalidGrating", ...
                        "Grating index must be an integer value.");
                    candidate = int32(newGrating);
                    obj.validateSpectrographGrating(candidate);
                    libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
                    obj.checkSpectrographStatus(calllib(libAlias, 'ATSpectrographSetGrating', obj.spectrographDevice, candidate), "ATSpectrographSetGrating");
                    obj.currentGrating = double(candidate);
                    obj.invalidateSpectrumCache();
                    obj.updateWavelengthCache();
                case 5 % pixel_index
                    idx = setValues(1);
                    assert(idx == round(idx), ...
                        "instrument_AndorSpectrometer:InvalidIndex", ...
                        "Pixel index must be an integer value.");
                    assert(idx >= 1 && idx <= obj.pixelCount, ...
                        "instrument_AndorSpectrometer:InvalidIndex", ...
                        "Pixel index must be between 1 and %d.", obj.pixelCount);
                    obj.prepareCounts(idx);
                case 10 % camera_serial
                    obj.selectCamera(setValues(1));
                case 11 % camera_output_port
                    port = setValues(1);
                    if ~ismember(port, [0 1])
                        error("instrument_AndorSpectrometer:OutputPort", "camera_output_port must be 0 (direct) or 1 (side).");
                    end
                    ports = ["DIRECT", "SIDE"];
                    obj.checkSpectrographStatus(calllib(obj.ATSPECTROGRAPH_LIB_ALIAS, "ATSpectrographSetFlipperMirror", ...
                        obj.spectrographDevice, "OUTPUT_FLIPPER", ports(port + 1)), "ATSpectrographSetFlipperMirror");
                    obj.currentOutputPort = port;
                    obj.invalidateSpectrumCache();
                    obj.updateWavelengthCache();
                otherwise
                    setWriteChannelHelper@instrumentInterface(obj, channelIndex, setValues);
            end
        end
        
    end
    
    methods (Access = private)
        function selectSDKCamera(obj)
            obj.checkCCDStatus(obj.communicationHandle.SetCurrentCamera(obj.cameraHandles(obj.cameraIndex)), "SetCurrentCamera");
        end

        function selectCamera(obj, serial)
            index = find(obj.availableCameras.serialNumber == serial);
            if ~isscalar(index)
                error("instrument_AndorSpectrometer:UnknownCamera", "Camera serial %g is not uniquely present. Available serials: %s.", ...
                    serial, join(string(obj.availableCameras.serialNumber), ", "));
            end
            if obj.cameraIndex > 0
                obj.selectSDKCamera();
                [ret, status] = obj.communicationHandle.GetStatus(int32(0));
                obj.checkCCDStatus(ret, "GetStatus");
                if status ~= obj.DRV_IDLE
                    error("instrument_AndorSpectrometer:CameraBusy", "Finish acquisition before changing camera.");
                end
            end
            obj.cameraIndex = index;
            obj.cameraSerialNumber = serial;
            obj.cameraName = obj.availableCameras.name(index);
            obj.selectSDKCamera();
            obj.initializeCamera();
            obj.currentIndex = 1;
            obj.currentTemperature = NaN;
            obj.lastTemperatureStatus = int32(0);
            obj.lastAcquisitionTime = NaT;
            if obj.spectrographInitialized
                obj.pushSpectrographPixelGeometry();
                obj.updateWavelengthCache();
            end
        end

        function initializeCamera(obj)
            handle = obj.communicationHandle;
            capabilitiesType = handle.GetType().Assembly.GetType("ATMCD64CS.AndorSDK+AndorCapabilities");
            capabilities = System.Activator.CreateInstance(capabilitiesType);
            capabilities.ulSize = uint32(System.Runtime.InteropServices.Marshal.SizeOf(capabilities));
            [ret, capabilities] = handle.GetCapabilities(capabilities);
            obj.checkCCDStatus(ret, "GetCapabilities");
            obj.cameraCapabilities = capabilities;
            if ~bitand(uint32(capabilities.ulReadModes), uint32(8))
                error("instrument_AndorSpectrometer:ReadModeUnavailable", "Camera %g does not support full vertical binning.", obj.cameraSerialNumber);
            end
            obj.pixelModeColorValue = bitshift(uint32(capabilities.ulPixelMode), -16);
            if obj.pixelModeColorValue ~= 0
                error("instrument_AndorSpectrometer:ColorCamera", "Spectrum acquisition requires a monochrome camera.");
            end
            [ret, detectorX, detectorY] = handle.GetDetector(int32(0), int32(0));
            obj.checkCCDStatus(ret, "GetDetector");
            obj.xPixels = uint32(detectorX);
            obj.yPixels = uint32(detectorY);
            obj.pixelCount = obj.xPixels;
            [ret, xSize, ySize] = handle.GetPixelSize(single(0), single(0));
            obj.checkCCDStatus(ret, "GetPixelSize");
            obj.pixelSizeX = double(xSize);
            obj.pixelSizeY = double(ySize);
            [ret, minTemperature, maxTemperature] = handle.GetTemperatureRange(int32(0), int32(0));
            obj.checkCCDStatus(ret, "GetTemperatureRange");
            obj.temperatureRange_C = double([minTemperature maxTemperature]);
            [ret, bits] = handle.GetBitDepth(obj.DEFAULT_AD_CHANNEL, int32(0));
            obj.checkCCDStatus(ret, "GetBitDepth");
            obj.bitDepth = uint32(bits);
            obj.vsSpeedMax = uint32(0);
            obj.hsSpeedMax = uint32(0);
            obj.preAmpGainMax = uint32(0);
            if ~obj.cameraConfigured(obj.cameraIndex)
                obj.checkCCDStatus(handle.SetReadMode(obj.READ_MODE_FVB), "SetReadMode");
                obj.checkCCDStatus(handle.SetAcquisitionMode(obj.ACQ_MODE_SINGLE_SCAN), "SetAcquisitionMode");
                obj.checkCCDStatus(handle.SetTriggerMode(obj.DEFAULT_TRIGGER_MODE), "SetTriggerMode");
                obj.checkCCDStatus(handle.SetExposureTime(obj.DEFAULT_EXPOSURE), "SetExposureTime");
                obj.checkCCDStatus(handle.SetADChannel(obj.DEFAULT_AD_CHANNEL), "SetADChannel");
            end
            if bitand(uint32(capabilities.ulSetFunctions), uint32(1)) % vertical readout
                [ret, count] = handle.GetNumberVSSpeeds(int32(0));
                obj.checkCCDStatus(ret, "GetNumberVSSpeeds");
                obj.vsSpeedMax = uint32(count - 1);
                if ~obj.cameraConfigured(obj.cameraIndex)
                    obj.checkCCDStatus(handle.SetVSSpeed(obj.DEFAULT_VSSpeed), "SetVSSpeed");
                end
            end
            if bitand(uint32(capabilities.ulSetFunctions), uint32(2)) % horizontal readout
                [ret, count] = handle.GetNumberHSSpeeds(obj.DEFAULT_AD_CHANNEL, obj.DEFAULT_OUTAMP_TYPE, int32(0));
                obj.checkCCDStatus(ret, "GetNumberHSSpeeds");
                obj.hsSpeedMax = uint32(count - 1);
                if ~obj.cameraConfigured(obj.cameraIndex)
                    obj.checkCCDStatus(handle.SetHSSpeed(obj.DEFAULT_OUTAMP_TYPE, obj.DEFAULT_HSSPEED), "SetHSSpeed");
                end
            end
            if bitand(uint32(capabilities.ulSetFunctions), uint32(512)) % preamp gain
                [ret, count] = handle.GetNumberPreAmpGains(int32(0));
                obj.checkCCDStatus(ret, "GetNumberPreAmpGains");
                obj.preAmpGainMax = uint32(count - 1);
                if ~obj.cameraConfigured(obj.cameraIndex)
                    obj.checkCCDStatus(handle.SetPreAmpGain(obj.DEFAULT_PREAMP_GAIN), "SetPreAmpGain");
                end
            end
            obj.cameraConfigured(obj.cameraIndex) = true;
            obj.refreshExposureTime();
            obj.requestedMask = false(obj.pixelCount, 1);
            obj.spectrumData_1 = nan(obj.pixelCount, 1);
            obj.spectrumData_2 = nan(obj.pixelCount, 1);
            obj.spectrumData_3 = nan(obj.pixelCount, 1);
            obj.wavelengthData = [];
            obj.invalidateSpectrumCache();
            % Do not choose a temperature or enable cooling until temperature_C is set.
        end

        function refreshExposureTime(obj)
            handle = obj.communicationHandle;
            if isempty(handle)
                error("instrument_AndorSpectrometer:CameraHandleUnavailable", ...
                    "Cannot refresh exposure time because the camera communication handle is unavailable.");
            end

            [ret, exposureSeconds, ~, ~] = handle.GetAcquisitionTimings(single(0), single(0), single(0));
            obj.checkCCDStatus(ret, "GetAcquisitionTimings");
            obj.exposureTime = double(exposureSeconds);
        end

        function initializeSpectrograph(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            headerPath = obj.getSpectrographHeaderPath();
            dllPath = obj.getSpectrographDllPath();
            if ~isfile(dllPath)
                error("instrument_AndorSpectrometer:MissingSpectrographDll", ...
                    "ATSpectrograph DLL was not found at %s.", dllPath);
            end

            experimentContext.print("instrument_AndorSpectrometer: Loading ATSpectrograph DLL and probing devices...");
            if ~libisloaded(libAlias)
                [~, ~] = loadlibrary(dllPath, headerPath, 'alias', char(libAlias));
            end

            status = calllib(libAlias, 'ATSpectrographInitialize', '');
            obj.checkSpectrographStatus(status, "ATSpectrographInitialize");
            obj.spectrographInitialized = true;

            [status, deviceCount] = calllib(libAlias, 'ATSpectrographGetNumberDevices', int32(0));
            obj.checkSpectrographStatus(status, "ATSpectrographGetNumberDevices");
            deviceCount = double(deviceCount);
            if deviceCount <= 0
                error("instrument_AndorSpectrometer:SpectrographUnavailable", ...
                    "No ATSpectrograph devices detected by the SDK.");
            end

            experimentContext.print("instrument_AndorSpectrometer: Spectrograph online; reading grating and wavelength settings...");
            obj.spectrographDevice = int32(0);
            obj.executeSpectrographProbe();
        end
        
        function shutdownCamera(obj)
            for cameraHandle = obj.cameraHandles
                try
                    obj.checkCCDStatus(obj.communicationHandle.SetCurrentCamera(cameraHandle), "SetCurrentCamera");
                    obj.checkCCDStatus(obj.communicationHandle.ShutDown(), "ShutDown");
                catch shutError
                    warning("instrument_AndorSpectrometer:shutdown", "%s", shutError.message);
                end
            end
            obj.cameraHandles = int32.empty(1, 0);
            obj.communicationHandle = [];
        end

        function wavelength = querySpectrographWavelength(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;

            detectorPixelCount = double(obj.pixelCount);
            if detectorPixelCount <= 0
                error("instrument_AndorSpectrometer:WavelengthQueryFailed", ...
                    "Pixel count cache is invalid (value %d).", detectorPixelCount);
            end

            requestedPixelCount = int32(detectorPixelCount);
            calibrationBuffer = zeros(detectorPixelCount, 1, 'single');
            [ret, calibrationBuffer] = calllib(libAlias, 'ATSpectrographGetCalibration', obj.spectrographDevice, calibrationBuffer, requestedPixelCount);
            obj.checkSpectrographStatus(ret, "ATSpectrographGetCalibration");
            wavelength = double(calibrationBuffer(:)); 

            if numel(wavelength) ~= detectorPixelCount
                error("instrument_AndorSpectrometer:WavelengthSizeMismatch", ...
                    "Expected %.0f wavelength samples but received %.0f.", detectorPixelCount, numel(wavelength));
            end
        end

        function shutdownSpectrograph(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            if obj.spectrographInitialized && libisloaded(libAlias)
                try
                    status = calllib(libAlias, 'ATSpectrographClose');
                    statusStr = char(status);
                    if ~strcmp(statusStr, "ATSPECTROGRAPH_SUCCESS")
                        warning("instrument_AndorSpectrometer:SpectrographClose", ...
                            "ATSpectrographClose returned status %s.", statusStr);
                    end
                catch closeError
                    warning("instrument_AndorSpectrometer:SpectrographClose", ...
                        "ATSpectrographClose raised an error: %s", closeError.message);
                end
            end
            obj.spectrographInitialized = false;
            obj.currentCenterWavelength = NaN;
            obj.currentGrating = NaN;
            obj.spectrographGratingCount = int32(0);
        end

        function headerPath = getSpectrographHeaderPath(obj)
            classFile = which(class(obj));
            if isempty(classFile)
                error("instrument_AndorSpectrometer:HeaderLookupFailed", ...
                    "Unable to locate instrument_AndorSpectrometer class file for header lookup.");
            end
            headerPath = fullfile(fileparts(classFile), "atspectrograph.h");
            if ~isfile(headerPath)
                error("instrument_AndorSpectrometer:MissingSpectrographHeader", ...
                    "atspectrograph.h was not found at %s.", headerPath);
            end
        end

        function dllPath = getSpectrographDllPath(obj)
            dllPath = fullfile(fileparts(which(class(obj))), "dlls", "atspectrograph.dll");
        end

        function checkSpectrographStatus(~, statusCharArray, actionName)
            if nargin < 3
                actionName = "";
            end
            if strcmp(statusCharArray, "ATSPECTROGRAPH_SUCCESS")
                return;
            end

            error("instrument_AndorSpectrometer:SpectrographError", ...
                "%s failed with status %s.", actionName, statusCharArray);
        end

        function pushSpectrographPixelGeometry(obj)
            if obj.pixelCount == 0
                error("instrument_AndorSpectrometer:PixelGeometryUnset", ...
                    "Cannot push spectrograph pixel geometry because the detector reported zero pixels.");
            end
            if ~isfinite(obj.pixelSizeX) || obj.pixelSizeX <= 0
                error("instrument_AndorSpectrometer:PixelGeometryInvalidSize", ...
                    "Cannot push spectrograph pixel geometry because the pixel width %.3g is not positive and finite.", obj.pixelSizeX);
            end
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            obj.checkSpectrographStatus(calllib(libAlias, 'ATSpectrographSetPixelWidth', obj.spectrographDevice, single(obj.pixelSizeX)), "ATSpectrographSetPixelWidth");
            obj.checkSpectrographStatus(calllib(libAlias, 'ATSpectrographSetNumberPixels', obj.spectrographDevice, int32(obj.pixelCount)), "ATSpectrographSetNumberPixels");
        end

        function refreshSpectrographCenterWavelength(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            [ret, wavelengthValue] = calllib(libAlias, 'ATSpectrographGetWavelength', obj.spectrographDevice, single(0));
            obj.checkSpectrographStatus(ret, "ATSpectrographGetWavelength");
            obj.currentCenterWavelength = double(wavelengthValue);
        end

        function refreshSpectrographGrating(obj)
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            [ret, gratingValue] = calllib(libAlias, 'ATSpectrographGetGrating', obj.spectrographDevice, int32(0));
            obj.checkSpectrographStatus(ret, "ATSpectrographGetGrating");
            obj.currentGrating = double(gratingValue);
        end

        function executeSpectrographProbe(obj)
            obj.pushSpectrographPixelGeometry();
            obj.querySpectrographGratingCount();
            obj.refreshSpectrographGrating();
            obj.refreshSpectrographCenterWavelength();
            obj.updateWavelengthCache();
        end

        function querySpectrographGratingCount(obj)
            if obj.spectrographGratingCount ~= 0
                return;
            end
            libAlias = instrument_AndorSpectrometer.ATSPECTROGRAPH_LIB_ALIAS;
            [ret, gratingCount] = calllib(libAlias, 'ATSpectrographGetNumberGratings', obj.spectrographDevice, int32(0));
            obj.checkSpectrographStatus(ret, "ATSpectrographGetNumberGratings");
            obj.spectrographGratingCount = int32(gratingCount);
        end

        function updateWavelengthCache(obj)
            wavelengths = obj.querySpectrographWavelength();
            if ~isempty(wavelengths) && ~iscolumn(wavelengths)
                wavelengths = reshape(wavelengths, [], 1);
            end
            obj.wavelengthData = wavelengths;
        end

        function ensureWavelengthCache(obj)
            if isempty(obj.wavelengthData) || numel(obj.wavelengthData) ~= double(obj.pixelCount)
                obj.updateWavelengthCache();
            end
        end

        function validateSpectrographGrating(obj, candidate)
            obj.querySpectrographGratingCount();
            if obj.spectrographGratingCount <= 0
                error("instrument_AndorSpectrometer:NoGratings", ...
                    "Spectrograph reports zero available gratings.");
            end

            minIndex = 1;
            maxIndex = double(obj.spectrographGratingCount);

            candidateValue = double(candidate);
            if candidateValue < minIndex || candidateValue > maxIndex
                error("instrument_AndorSpectrometer:InvalidGrating", ...
                    "Grating index must be between %d and %d.", int32(minIndex), int32(maxIndex));
            end
        end

        function prepareCounts(obj, idx)
            if idx < 1 || idx > obj.pixelCount
                error("instrument_AndorSpectrometer:IndexOutOfRange", "Current index %d is outside detector range 1:%d.", idx, obj.pixelCount);
            end

            obj.currentIndex = idx;
            if isempty(obj.requestedMask)
                obj.requestedMask = false(obj.pixelCount, 1);
            end

            if obj.requestedMask(idx)
                obj.invalidateSpectrumCache();
            end

            if isempty(obj.spectrumData_1) || numel(obj.spectrumData_1) ~= obj.pixelCount
                obj.invalidateSpectrumCache();
            end
        end
        
        function prepareCountsForChannel(obj, acquisitionCount)
            if isempty(obj.currentIndex) || obj.currentIndex < 1 || obj.currentIndex > obj.pixelCount
                error("instrument_AndorSpectrometer:IndexUnset", ...
                    "Pixel index must be set before requesting counts.");
            end

            if isempty(obj.requestedMask)
                obj.requestedMask = false(obj.pixelCount, 1);
            end

            acquisitionCount = min(max(round(acquisitionCount), 1), 3);

            obj.ensureWavelengthCache();
            obj.ensureSpectrumAvailability(acquisitionCount);

            if obj.needsAcquisition || obj.cachedAcquisitionCount < acquisitionCount
                obj.acquireSpectrum(acquisitionCount);
            end

            obj.pendingCounts = obj.extractCounts(acquisitionCount);
            obj.pendingWavelength = obj.wavelengthData(obj.currentIndex);
            obj.requestedMask(obj.currentIndex) = true;
        end

        function ensureSpectrumAvailability(obj, requiredCount)
            if nargin < 2 || isempty(requiredCount)
                requiredCount = 1;
            end
            requiredCount = min(max(round(requiredCount), 1), 3);

            baseInvalid = obj.needsAcquisition ...
                || isempty(obj.spectrumData_1) || numel(obj.spectrumData_1) ~= obj.pixelCount;

            if requiredCount >= 2
                baseInvalid = baseInvalid || isempty(obj.spectrumData_2) || numel(obj.spectrumData_2) ~= obj.pixelCount;
            end
            if requiredCount >= 3
                baseInvalid = baseInvalid || isempty(obj.spectrumData_3) || numel(obj.spectrumData_3) ~= obj.pixelCount;
            end

            if baseInvalid
                obj.invalidateSpectrumCache();
                return;
            end

            if requiredCount > obj.cachedAcquisitionCount
                obj.needsAcquisition = true;
            end
        end

        function acquireSpectrum(obj, acquisitionCount)
            if nargin < 2 || isempty(acquisitionCount)
                acquisitionCount = 1;
            end
            acquisitionCount = min(max(round(acquisitionCount), 1), 3);

            handle = obj.communicationHandle;
            for scanIndex = 1:acquisitionCount
                if ~isnat(obj.lastAcquisitionTime)
                    elapsed_s = seconds(datetime("now") - obj.lastAcquisitionTime);
                    if elapsed_s < obj.minTimeBetweenAcquisitions_s
                        pause(obj.minTimeBetweenAcquisitions_s - elapsed_s);
                    end
                end

                obj.checkCCDStatus(handle.StartAcquisition(), "StartAcquisition");
                obj.waitForAcquisitionCompletion(handle, "GetStatus", 1);
                obj.lastAcquisitionTime = datetime("now");
                
                buffer = NET.createArray("System.Int32", obj.pixelCount);
                ret = handle.GetAcquiredData(buffer, uint32(obj.pixelCount));
                obj.checkCCDStatus(ret, "GetAcquiredData");
                
                data = double(buffer);
                if ~iscolumn(data)
                    data = reshape(data, [], 1);
                end

                switch scanIndex
                    case 1
                        obj.spectrumData_1 = data;
                    case 2
                        obj.spectrumData_2 = data;
                    otherwise
                        obj.spectrumData_3 = data;
                end
                obj.checkForSaturation(data, "Spectrum", 1);
            end

            if acquisitionCount < 2 && ~isempty(obj.spectrumData_2)
                obj.spectrumData_2(:) = NaN;
            end
            if acquisitionCount < 3 && ~isempty(obj.spectrumData_3)
                obj.spectrumData_3(:) = NaN;
            end

            obj.ensureWavelengthCache();
            obj.requestedMask = false(obj.pixelCount, 1);
            obj.needsAcquisition = false;
            obj.cachedAcquisitionCount = acquisitionCount;
            obj.pendingCounts = NaN;
            obj.pendingWavelength = NaN;
            
            try
                handle.FreeInternalMemory();
            catch
                % Some SDK versions do not require explicit cleanup; ignore failures.
            end
        end

        function waitForAcquisitionCompletion(obj, handle, actionLabel, acquisitionCount)
            if nargin < 3 || isempty(actionLabel)
                actionLabel = "GetStatus";
            end
            if nargin < 4 || isempty(acquisitionCount)
                acquisitionCount = 1;
            end

            totalDelay = obj.exposureTime * max(acquisitionCount, 1);
            if totalDelay > 0
                pause(totalDelay);
            end

            while true
                statusCode = int32(0);
                [ret, statusCode] = handle.GetStatus(statusCode);
                obj.checkCCDStatus(ret, char(actionLabel));
                if statusCode == obj.DRV_IDLE
                    break;
                end
                pause(obj.STATUS_POLL_DELAY);
            end
        end
        
        function checkCCDStatus(obj, statusCode, actionName)
            if nargin < 3
                actionName = "";
            end
            actionName = string(actionName);
            if statusCode == obj.DRV_SUCCESS
                return;
            end
            
            error("instrument_AndorSpectrometer:CCDError", ...
                "CCD Error: %s failed with status code %d.", actionName, statusCode);
        end
        
        function invalidateSpectrumCache(obj)
            if ~isempty(obj.spectrumData_1)
                obj.spectrumData_1(:) = NaN;
            end
            if ~isempty(obj.spectrumData_2)
                obj.spectrumData_2(:) = NaN;
            end
            if ~isempty(obj.spectrumData_3)
                obj.spectrumData_3(:) = NaN;
            end
            if ~isempty(obj.requestedMask)
                obj.requestedMask(:) = false;
            end
            obj.pendingCounts = NaN;
            obj.pendingWavelength = NaN;
            obj.needsAcquisition = true;
            obj.cachedAcquisitionCount = 0;
        end

        function restoreExposureTime(obj, exposureTime)
            handle = obj.communicationHandle;
            if isempty(handle)
                obj.exposureTime = exposureTime;
                obj.invalidateSpectrumCache();
                return;
            end

            if ~isequaln(obj.exposureTime, exposureTime)
                obj.checkCCDStatus(handle.SetExposureTime(exposureTime), "SetExposureTimeRestore");
            end
            obj.exposureTime = exposureTime;
            obj.invalidateSpectrumCache();
        end

        function counts = extractCounts(obj, acquisitionCount)
            acquisitionCount = min(max(round(acquisitionCount), 1), 3);
            idx = obj.currentIndex;
            switch acquisitionCount
                case 1
                    counts = obj.spectrumData_1(idx);
                case 2
                    counts = [
                        obj.spectrumData_1(idx);
                        obj.spectrumData_2(idx)
                        ];
                otherwise
                    counts = [
                        obj.spectrumData_1(idx);
                        obj.spectrumData_2(idx);
                        obj.spectrumData_3(idx)
                        ];
            end
        end

        function bits = deriveBitsPerPixel(obj, pixelModeBits)
            bits = obj.bitDepth;
            
            if nargin >= 2 && ~isempty(pixelModeBits)
                pixelModeBits = uint32(pixelModeBits);
                masks = [
                    obj.PIXELMODE_32_BIT;
                    obj.PIXELMODE_16_BIT;
                    obj.PIXELMODE_14_BIT;
                    obj.PIXELMODE_8_BIT
                    ];
                values = uint32([32, 16, 14, 8]);
                
                for k = 1:numel(masks)
                    if bitand(pixelModeBits, masks(k)) ~= 0
                        bits = values(k);
                        return;
                    end
                end
            end
        end
        
        function checkForSaturation(obj, data, context, acquisitionCount)
            if nargin < 4 || isempty(acquisitionCount)
                acquisitionCount = 1;
            end
            if obj.bitDepth == 0
                return;
            end
            
            accumulationCount = max(acquisitionCount, 1);

            dataPerAccumulation = data ./ accumulationCount;
            saturationLevel = double(2.^double(obj.bitDepth) - 1);
            if any(dataPerAccumulation(:) >= saturationLevel)
                experimentContext.print("instrument_AndorSpectrometer: %s acquisition reached the ADC limit (>= %.0f). Consider reducing exposure or gain.", ...
                    context, saturationLevel);
            end
        end
    end
end
