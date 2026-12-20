--------------------------------------------------------------------------------
-- HTML5 <fieldset> & <legend> Form Grouping Elements
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "fieldset"):lower()
        style.display = style.display or "block"
        if lbl == "fieldset" then
            libstyle.setpadding(style, 10, 10, 10, 10)
            libstyle.setborders(style, 1, 1, 1, 1)
            libstyle.setmargins(style, 0, 8, 0, 8)
            libstyle.checkmargins(g, style)
        else -- legend
            style["font-weight"] = style["font-weight"] or "bold"
            libstyle.setmargins(style, 0, 0, 0, 6)
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.defaultclose(g, style, xml)
    end,
}
