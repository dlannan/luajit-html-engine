--------------------------------------------------------------------------------
-- HTML5 <hr> Horizontal Rule Element
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        style.display = style.display or "block"
        libstyle.setmargins(style, 0, 8, 0, 8)
        style.height = tonumber(style.height) or 2
        if not style.explicit_width then
            style.width = (g.frame and g.frame.width or 600) - (style.margin.left or 0) - (style.margin.right or 0)
        end
        local element = common.elementopen(g, style, xml)
        layout.addhrobject(g, style, xml)
        g.cursor.top = g.cursor.top + style.height + (style.margin.bottom or 8)
        g.cursor.left = g.frame.left
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
