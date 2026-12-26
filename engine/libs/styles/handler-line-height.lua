--------------------------------------------------------------------------------
-- CSS line-height handler
-- Always resolves `style.linesize` to a finite positive Lua number.
-- Supports: normal, inherit, initial, unitless multipliers (1.5), percentages
-- (120%), and CSS lengths (px, em, rem, pt, vw, vh, calc()).
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

return {
    open_handler = function(g, style, xml)
        local raw = (style._css and style._css["line-height"]) or style["line-height"]
        local fs  = tonumber(style.textsize) or 14.0
        local default_lh = (fs > 0) and (fs * 1.25) or 16.0

        if raw == nil then
            if type(style.linesize) ~= "number" then
                style.linesize = default_lh
            end
            return
        end

        if type(raw) == "number" then
            if raw > 0 and raw <= 4 then
                style.linesize = raw * ((fs > 0) and fs or 14.0)
            elseif raw > 0 then
                style.linesize = raw
            else
                style.linesize = default_lh
            end
            return
        end

        if type(raw) ~= "string" then
            style.linesize = default_lh
            return
        end

        local s = raw:match("^%s*(.-)%s*$"):lower()
        if s == "" or s == "normal" or s == "initial" or s == "unset" or s == "auto" then
            style.linesize = default_lh
            return
        end

        if s == "inherit" then
            local plh = style.pstyle and tonumber(style.pstyle.linesize)
            style.linesize = (plh and plh > 0) and plh or default_lh
            return
        end

        -- Pure unitless multiplier (e.g. "1.5", "2", "1.2")
        if s:match("^%d*%.?%d+$") then
            local mult = tonumber(s)
            if mult and mult > 0 then
                style.linesize = mult * ((fs > 0) and fs or 14.0)
            else
                style.linesize = default_lh
            end
            return
        end

        local px = cssunits.resolve_length(s, {
            font_size      = (fs > 0) and fs or 14.0,
            root_font_size = 16.0,
            parent_size    = (fs > 0) and fs or 14.0,
            viewport_w     = (g and g.frame and g.frame.width) or 1280,
            viewport_h     = (g and g.frame and g.frame.height) or 720,
        })
        if px and px > 0 then
            style.linesize = px
        else
            style.linesize = default_lh
        end
    end,
}
