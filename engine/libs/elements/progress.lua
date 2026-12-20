--------------------------------------------------------------------------------
-- HTML5 <progress> & <meter> Bar Indicator Elements
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        local attribs = xml.xarg or {}
        local val = tonumber(attribs.value) or 0
        local maxv = tonumber(attribs.max) or 100
        local ratio = (maxv > 0) and math.max(0, math.min(1, val / maxv)) or 0
        style.display = style.display or "inline-block"
        style.width  = style.explicit_width and style.width or 160
        style.height = style.explicit_height and style.height or 14
        common.elementopen(g, style, xml)
        layout.addprogressobject(g, style, ratio, xml.label)
        g.cursor.left = g.cursor.left + style.width
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
