--------------------------------------------------------------------------------
-- HTML5 Semantic Block Elements:
-- section, article, nav, header, footer, main, aside, figure, figcaption,
-- address, details, summary, dialog
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or ""):lower()
        if lbl == "dialog" and (not xml.xarg or xml.xarg.open == nil) then
            style.display = "none"
        else
            style.display = style.display or "block"
        end
        libstyle.checkmargins(g, style)
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.defaultclose(g, style, xml)
    end,
}
