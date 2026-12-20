--------------------------------------------------------------------------------
-- HTML5 <select>, <option>, <optgroup> Dropdown Form Control
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "select"):lower()
        if lbl == "option" or lbl == "optgroup" then
            style.display = "none"
            style.notextprocess = true
            common.elementopen(g, style, xml)
            return
        end
        style.display = style.display or "inline-block"
        style.textsize = style.textsize or libstyle.FONT_SIZES.p
        libstyle.setpadding(style, 6, 4, 20, 4)
        libstyle.setborders(style, 1, 1, 1, 1)
        style.width  = style.explicit_width and style.width or 160
        style.height = style.explicit_height and style.height or (style.textsize + 12)

        -- Extract currently selected option label
        local selected_text = ""
        for i = 1, #xml do
            local child = xml[i]
            if type(child) == "table" and child.label == "option" then
                local txt = (type(child[1]) == "string" and child[1]) or (child.xarg and child.xarg.value) or ""
                if selected_text == "" or (child.xarg and child.xarg.selected ~= nil) then
                    selected_text = txt
                end
            end
        end

        common.elementopen(g, style, xml)
        layout.addselectobject(g, style, selected_text)
        g.cursor.left = g.cursor.left + style.width
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
