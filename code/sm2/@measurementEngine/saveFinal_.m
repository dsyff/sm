function [figHandle, pngSaved] = saveFinal_(obj, filename, scanForSave, data, plotState, tempFile)
    arguments
        obj
        filename (1, 1) string {mustBeNonzeroLengthText}
        scanForSave (1, 1) struct
        data (1, :) cell
        plotState (1, 1) struct
        tempFile (1, 1) string
    end
    figHandle = plotState.figHandle;
    pngSaved = false;
    closeDialogShown = false;
    if ~isempty(figHandle) && ishandle(figHandle)
        set(figHandle, "CloseRequestFcn", @onCloseWhileSaving);
    end

    savePayload = struct();
    savePayload.scan = scanForSave;
    savePayload.data = data;
    try
        save(filename, "-struct", "savePayload");
    catch ME
        restoreCloseCallback_(figHandle);
        if tempFile ~= "" && isfile(tempFile)
            experimentContext.print("Final MAT save failed. The last checkpoint is at %s.", tempFile);
        end
        rethrow(ME);
    end
    try
        [scanPath, scanName] = fileparts(filename);
        scanFile = fullfile(scanPath, scanName + "_scan.mat");
        scanPayload = struct();
        scanPayload.scan = scanForSave;
        save(scanFile, "-struct", "scanPayload");
    catch
    end
    if tempFile ~= "" && isfile(tempFile)
        delete(tempFile);
    end

    % PNG + PPT + FIG mirror legacy smrun behavior.
    if isfield(scanForSave, "finishError") || ~isgraphics(figHandle, "figure")
        return;
    end
    if ~isappdata(figHandle, "smSceneFailed")
        drawnow;
    end
    rebuild = isappdata(figHandle, "smSceneFailed");
    if ~rebuild
        try
            % Flush partial heatmap rows and preserve an empty new sweep after a reset.
            for k = 1:numel(plotState.handles)
                trace = plotState.handles(k);
                if plotState.yLoop(k) > 0
                    z = plotState.twoDData{k};
                    set(trace, CData=z, AlphaData=~isnan(z));
                    continue;
                end
                x = getappdata(trace, "smSweepX");
                [~, acquired] = getpoints(trace);
                y = nan(size(x));
                y(1:numel(acquired)) = acquired;
                line(trace.Parent, x, y, "Color", trace.Color, "LineStyle", trace.LineStyle, ...
                    "LineWidth", trace.LineWidth, "Marker", trace.Marker, "MarkerSize", trace.MarkerSize, ...
                    "MarkerEdgeColor", trace.MarkerEdgeColor, "MarkerFaceColor", trace.MarkerFaceColor, ...
                    "DisplayName", trace.DisplayName, "Visible", trace.Visible);
                delete(trace);
            end
            drawnow;
            rebuild = isappdata(figHandle, "smSceneFailed");
        catch ME
            experimentContext.print("Rebuilding the final plot from %s (%s).", filename, ME.message);
            rebuild = true;
        end
    end
    if rebuild
        % Data is on disk. Rebuild once on a fresh canvas, including partial scans.
        try
            figNum = figHandle.Number;
            delete(figHandle);
            figHandle = figure(figNum);
            obj.activeScanFigure = figHandle;
            set(figHandle, "HandleVisibility", "on", "CloseRequestFcn", @onCloseWhileSaving);
            measurementEngine.watchScanFigure_(figHandle, "Final plot unavailable. The scan MAT file is saved.");
            smplot(filename, "figure", figNum);
            drawnow;
        catch ME
            experimentContext.print("Could not rebuild the final plot for %s: %s", filename, ME.message);
            if isgraphics(figHandle, "figure"), delete(figHandle); end
            return;
        end
        if isappdata(figHandle, "smSceneFailed")
            delete(figHandle);
            return;
        end
    end

    [pptEnabled, pptFile] = smpptGetState();
    [figpath, figname] = fileparts(filename);
    if isempty(figname)
        figstring = filename;
    elseif isempty(figpath)
        figstring = figname;
    else
        figstring = fullfile(figpath, figname);
    end

    try
        exportFig = figure(Visible = "off", WindowStyle = "normal");
        exportCleanup = onCleanup(@() delete(exportFig));
        measurementEngine.watchScanFigure_(exportFig, "Figure export unavailable. The scan MAT file is saved.");
        copyobj(figHandle.Children, exportFig);
        try
            exportFig.Colormap = figHandle.Colormap;
        catch
        end
        try
            ax = findall(exportFig, "Type", "axes");
            for axIdx = 1:numel(ax)
                try
                    if isprop(ax(axIdx), "Toolbar") && ~isempty(ax(axIdx).Toolbar)
                        ax(axIdx).Toolbar.Visible = "off";
                    end
                catch
                end
                try
                    disableDefaultInteractivity(ax(axIdx));
                catch
                end
            end
        catch
        end
    catch
        clear exportCleanup
        exportFig = figHandle;
    end

    pngFile = sprintf("%s.png", figstring);
    forcePptSlideWidth = false;
    drawnow;
    if isappdata(exportFig, "smSceneFailed")
        restoreCloseCallback_(figHandle);
        return;
    end
    try
        if ~isMATLABReleaseOlderThan("R2025a") && pptEnabled
            % Export at a fixed pixel size for PPT. Width is fixed; height is
            % slightly taller so the inserted image fills more of the slide.
            exportWidthPx = 2560;
            exportHeightPx = 1300;
            try
                exportFig.Units = "pixels";
                exportFig.Position(3:4) = [exportWidthPx, exportHeightPx];
            catch
            end
            exportgraphics(exportFig, pngFile, ...
                Units = "pixels", Width = exportWidthPx, Height = exportHeightPx, ...
                Padding = "tight", PreserveAspectRatio = "on");
        elseif isMATLABReleaseOlderThan("R2025a")
            exportFig.Visible = "on";
            exportFig.WindowState = "maximized";
            drawnow;
            forcePptSlideWidth = true;
            exportgraphics(exportFig, pngFile);
        else
            exportgraphics(exportFig, pngFile, Resolution = 300, Padding = "tight");
        end
        drawnow;
        pngSaved = ~isappdata(exportFig, "smSceneFailed") && isfile(pngFile);
    catch
    end
    if isappdata(exportFig, "smSceneFailed")
        restoreCloseCallback_(figHandle);
        return;
    end

    % Save PowerPoint if enabled
    try
        if pptEnabled
            pptFile = string(pptFile);
            if strlength(pptFile) == 0
                % no file
            elseif ~pngSaved
                % no png
            else
                text_data = struct();
                [~, name_only, ext] = fileparts(filename);
                text_data.title = char(name_only + ext);
                headerLines = strings(0, 1);
                if isfield(scanForSave, "duration") && isduration(scanForSave.duration) && isfinite(seconds(scanForSave.duration))
                    headerLines(end+1) = "duration: " + string(scanForSave.duration);
                end
                statusText = "INCOMPLETE";
                if isfield(scanForSave, "isComplete") && logical(scanForSave.isComplete)
                    statusText = "COMPLETE";
                end
                headerLines(end+1) = "status: " + statusText;
                if ~isempty(headerLines)
                    text_data.header = char(strjoin(headerLines, newline));
                else
                    text_data.header = '';
                end
                if isfield(scanForSave, "consts")
                    text_data.consts = scanForSave.consts;
                else
                    text_data.consts = [];
                end
                if isfield(scanForSave, "finish")
                    text_data.finish = scanForSave.finish;
                else
                    text_data.finish = [];
                end
                if isfield(scanForSave, "comments") && ~isempty(scanForSave.comments)
                    if iscell(scanForSave.comments)
                        text_data.body = char(scanForSave.comments{:});
                    elseif ischar(scanForSave.comments)
                        text_data.body = scanForSave.comments;
                    else
                        text_data.body = char(scanForSave.comments);
                    end
                else
                    text_data.body = '';
                end
                [pptPath, pptName, pptExt] = fileparts(pptFile);
                if strlength(pptExt) == 0
                    pptExt = ".ppt";
                end
                if strlength(pptPath) == 0
                    rootPath = experimentContext.getExperimentRootPath();
                    if strlength(rootPath) == 0
                        rootPath = string(pwd);
                    end
                    pptFile = fullfile(rootPath, pptName + pptExt);
                else
                    pptFile = fullfile(pptPath, pptName + pptExt);
                end

                text_data.imagePath = pngFile;
                text_data.forceSlideWidth = forcePptSlideWidth;
                smsaveppt(char(pptFile), text_data);
            end
        end
    catch
    end

    try
        originalVisible = exportFig.Visible;
        restoreVisible = onCleanup(@() set(exportFig, "Visible", originalVisible));
        exportFig.Visible = "on";
        savefig(exportFig, figstring);
    catch
    end
    clear restoreVisible

    clear exportCleanup

    restoreCloseCallback_(figHandle);

    function onCloseWhileSaving(~, ~)
        if closeDialogShown
            return;
        end
        closeDialogShown = true;
        msgbox("Scan finished. Saving data, please wait.", "Saving", "help");
    end

end

function restoreCloseCallback_(figHandle)
try
    if ishandle(figHandle)
        set(figHandle, "CloseRequestFcn", "closereq");
    end
catch
end
end
