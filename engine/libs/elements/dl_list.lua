--------------------------------------------------------------------------------
-- HTML5 Definition Lists: <dl>, <dt>, <dd>
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "dl"):lower()
        style.display = style.display or "block"
        if lbl == "dt" then
            style["font-weight"] = style["font-weight"] or "bold"
            libstyle.setmargins(style, 0, 4, 0, 2)
        elseif lbl == "dd" then
            libstyle.setmargins(style, 24, 2, 0, 6)
        else
            libstyle.setmargins(style, 0, 6, 0, 6)
        end
        libstyle.checkmargins(g, style)
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.defaultclose(g, style, xml)
    end,
}
