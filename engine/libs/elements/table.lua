local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        libstyle.setmargins(style, 0, 6, 0, 6)
        libstyle.setpadding(style, 8, 0, 8, 0)
        libstyle.setborders(style, 17, 5, 17, 5)
        libstyle.checkmargins(g, style)
        style.display = style.display or "table"
        local element = common.elementopen(g, style, xml)
        element.table = {}
    end,

    closed = function(g, style, xml)
        local telement = xml and xml.eid and layout.getelement(xml.eid) or nil
        if telement and telement.table then
            local columns = {}
            for _, row in ipairs(telement.table) do
                for col, td in ipairs(row) do
                    columns[col] = math.max(columns[col] or 0, td.size or 0)
                end
            end
            local table_left = telement.pos.left
            local total_w = 0
            for _, row in ipairs(telement.table) do
                local x = table_left
                for col, td in ipairs(row) do
                    local element = layout.getelement(td.eid)
                    local width = columns[col] or 0
                    if element then
                        element.pos.left = x
                        element.width = width
                        layout.updateelement(td.eid, element)
                    end
                    x = x + width + 12
                end
                if x - table_left > total_w then total_w = x - table_left end
            end
            if total_w > (telement.width or 0) then
                telement.width = total_w
            end
        end
        common.defaultclose(g, style, xml)
    end,
}
