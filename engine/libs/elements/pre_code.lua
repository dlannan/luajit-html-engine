--------------------------------------------------------------------------------
-- HTML5 Preformatted & Monospace Elements: <pre>, <code>, <kbd>, <samp>
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "code"):lower()
        style["font-family"] = style["font-family"] or "monospace"
        if lbl == "pre" then
            style.display = style.display or "block"
            style.white_space = style.white_space or "pre"
            libstyle.setpadding(style, 8, 8, 8, 8)
            libstyle.setmargins(style, 0, 8, 0, 8)
            libstyle.checkmargins(g, style)
        else
            style.display = style.display or "inline"
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        local lbl = (xml.label or "code"):lower()
        if lbl == "pre" then
            common.defaultclose(g, style, xml)
        else
            common.elementclose(g, style, xml)
        end
    end,
}
