--------------------------------------------------------------------------------
-- HTML5 <select>, <option>, <optgroup> Dropdown Form Control
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

local function collect_options(node, out)
    for i = 1, #node do
        local child = node[i]
        if type(child) == "table" and child.label then
            local cl = child.label:lower()
            if cl == "option" then
                local label = (type(child[1]) == "string" and child[1]:match("^%s*(.-)%s*$"))
                           or (child.xarg and child.xarg.value) or ""
                local val = (child.xarg and child.xarg.value) or label
                table.insert(out, {
                    node     = child,
                    label    = label,
                    value    = val,
                    selected = (child.xarg and child.xarg.selected ~= nil) or false,
                })
            elseif cl == "optgroup" then
                collect_options(child, out)
            end
        end
    end
end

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
        style.width  = style.explicit_width and style.width or 180
        style.height = style.explicit_height and style.height or (style.textsize + 12)

        local options = {}
        collect_options(xml, options)
        local sel_idx = 1
        for idx, opt in ipairs(options) do
            if opt.selected then sel_idx = idx end
        end
        local selected_text = (options[sel_idx] and options[sel_idx].label) or ""
        local selected_val  = (options[sel_idx] and options[sel_idx].value) or ""
        xml.xarg = xml.xarg or {}
        xml.xarg.value = selected_val
        xml._options = options
        xml._selected_index = sel_idx
        if xml._default_selected_index == nil then xml._default_selected_index = sel_idx end

        common.elementopen(g, style, xml)
        layout.addselectobject(g, style, selected_text, options, sel_idx)
        g.cursor.left = g.cursor.left + style.width + 4
        libstyle.update_linebox_height(g, style.height + 4)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
