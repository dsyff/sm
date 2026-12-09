function watchScanFigure_(fig, notice)
    % R2025a+ delivers asynchronous drawing errors to the figure's web canvas.
    if isMATLABReleaseOlderThan("R2025a")
        return;
    end
    canvas = fig.getCanvas();
    previous = canvas.ErrorCallback;
    if iscell(previous) && ~isempty(previous) && isequal(previous{1}, @sceneError)
        previous = previous{end};
        canvas.ErrorCallback = previous;
    end
    if strlength(notice) > 0
        canvas.ErrorCallback = {@sceneError, fig, notice, previous};
    end
end

function sceneError(source, event, fig, notice, previous)
    err = event.Error;
    if ~strcmp(err.ID, "MATLAB:handle_graphics:Canvas:RenderingException") || ...
            ~contains(err.Message, "Could not find node") || ...
            ~contains(err.Message, ["replaceChild", "replaceCamera", "reparentChildren"])
        hgfeval(previous, source, event);
        return;
    end
    if isgraphics(fig, "figure") && ~isappdata(fig, "smSceneFailed")
        setappdata(fig, "smSceneFailed", true);
        fig.Name = "[Plot unavailable] " + string(fig.Name);
        experimentContext.print("%s (%s)", notice, err.Message);
    end
end
