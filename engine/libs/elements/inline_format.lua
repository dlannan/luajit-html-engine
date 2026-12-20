--------------------------------------------------------------------------------
-- HTML5 Inline Semantic Formatting:
-- small, mark, sub, sup, del, ins, abbr, cite, q, time, var
--------------------------------------------------------------------------------
local bit      = rawget(_G, "bit") or require("bit")
local common   = require("engine.libs.elements-common")
local csscolors = require("engine.libs.styles.csscolors")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "span"):lower()
        style.display = style.display or "inline"
        style.fontstyle = style.fontstyle or 0
        if lbl == "small" or lbl == "sub" or lbl == "sup" then
            style.textsize = (style.textsize or 14) * 0.8
        elseif lbl == "mark" then
            style["background-color"] = style["background-color"] or csscolors.rgba_color("#fef08a")
        elseif lbl == "del" then
            style.fontstyle = bit.bor(style.fontstyle, 4)
        elseif lbl == "ins" then
            style.fontstyle = bit.bor(style.fontstyle, 2)
        elseif lbl == "cite" or lbl == "var" then
            style.fontstyle = bit.bor(style.fontstyle, 1)
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
