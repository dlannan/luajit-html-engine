--------------------------------------------------------------------------------
-- CSS font-size handler supporting px, em, rem, pt, %, vw, vh, named keywords
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

local NAMED_SIZES = {
    ["xx-small"] = 9,  ["x-small"] = 10, ["small"] = 13,
    ["medium"]   = 16, ["large"]   = 18, ["x-large"] = 24, ["xx-large"] = 32,
}

return {
    open_handler = function(g, style, xml)
        local raw = style["font-size"]
        if type(raw) == "number" then
            style.textsize = raw
            return
        end
        if type(raw) ~= "string" then return end
        local low = raw:match("^%s*(.-)%s*$"):lower()
        if NAMED_SIZES[low] then
            style.textsize = NAMED_SIZES[low]
            return
        end
        local parent_fs = (style.pstyle and style.pstyle.textsize) or 14.0
        local ctx = {
            font_size      = parent_fs,
            root_font_size = 16.0,
            parent_size    = parent_fs,
            viewport_w     = g and g.frame and g.frame.width or 1280,
            viewport_h     = g and g.frame and g.frame.height or 720,
        }
        local px = cssunits.resolve_length(raw, ctx)
        if px and px > 0 then
            style.textsize = px
        end
    end,
}
