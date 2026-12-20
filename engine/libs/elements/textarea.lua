--------------------------------------------------------------------------------
-- HTML5 <textarea> Multi-Line Form Control
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        local attribs = xml.xarg or {}
        local rows = tonumber(attribs.rows) or 4
        local cols = tonumber(attribs.cols) or 32
        style.display = style.display or "inline-block"
        style.textsize = style.textsize or libstyle.FONT_SIZES.p
        libstyle.setpadding(style, 6, 4, 6, 4)
        libstyle.setborders(style, 1, 1, 1, 1)
        if not style.explicit_width then
            style.width = cols * (style.textsize * 0.58)
        end
        if not style.explicit_height then
            style.height = rows * (style.textsize * 1.35) + 8
        end
        common.elementopen(g, style, xml)
        layout.addinputtextobject(g, style, {
            value       = attribs.value or (type(xml[1]) == "string" and xml[1]) or "",
            placeholder = attribs.placeholder or "",
            multiline   = true,
        })
        g.cursor.left = g.cursor.left + style.width
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
