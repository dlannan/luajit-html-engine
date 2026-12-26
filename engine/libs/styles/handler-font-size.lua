--------------------------------------------------------------------------------
-- CSS font-size handler supporting px, em, rem, pt, %, vw, vh, calc(),
-- named keywords (xx-small..xxx-large), smaller, larger, inherit, initial
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

local NAMED_SIZES = {
    ["xx-small"]  = 9,  ["x-small"]  = 10, ["small"]     = 13,
    ["medium"]    = 16, ["large"]    = 18, ["x-large"]   = 24,
    ["xx-large"]  = 32, ["xxx-large"] = 48,
}

return {
    open_handler = function(g, style, xml)
        local raw = (style._css and style._css["font-size"]) or style["font-size"]
        if type(raw) == "number" then
            if raw >= 0 then style.textsize = raw end
            return
        end
        if type(raw) ~= "string" then return end
        local low = raw:match("^%s*(.-)%s*$"):lower()
        local parent_fs = (style.pstyle and tonumber(style.pstyle.textsize)) or 14.0
        if parent_fs <= 0 then parent_fs = 14.0 end

        if NAMED_SIZES[low] then
            style.textsize = NAMED_SIZES[low]
            return
        elseif low == "smaller" then
            style.textsize = math.max(8, parent_fs * 0.833)
            return
        elseif low == "larger" then
            style.textsize = parent_fs * 1.2
            return
        elseif low == "inherit" then
            style.textsize = parent_fs
            return
        elseif low == "initial" or low == "unset" then
            style.textsize = 16.0
            return
        end

        local ctx = {
            font_size      = parent_fs,
            root_font_size = 16.0,
            parent_size    = parent_fs,
            viewport_w     = g and g.frame and g.frame.width or 1280,
            viewport_h     = g and g.frame and g.frame.height or 720,
        }
        local px = cssunits.resolve_length(raw, ctx)
        if px and px >= 0 then
            style.textsize = px
        end
    end,
}
