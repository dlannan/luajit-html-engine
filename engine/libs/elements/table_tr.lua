local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

local function find_ancestor_table(style)
    local eid = style and style.pstyle and style.pstyle.elementid or nil
    while eid do
        local el = layout.getelement(eid)
        if not el then break end
        if el.table then return el end
        eid = el.pid
    end
    return nil
end

return {
    opened = function(g, style, xml)
        local parent_table = find_ancestor_table(style)
        local tr = common.elementopen(g, style, xml)
        tr.rows = {}
        if parent_table then
            table.insert(parent_table.table, tr.rows)
            parent_table.table_rows = parent_table.table_rows or {}
            table.insert(parent_table.table_rows, tr)
        end
    end,

    closed = function(g, style, xml)
        local element = style.elementid and layout.getelement(style.elementid) or nil
        if element then
            local obj = layout.getelementdim(element.id)
            if obj then
                element.width  = math.max(element.width or 0, obj.maxX - element.pos.left)
                element.height = math.max(element.height or 0, obj.maxY - element.pos.top)
            end
            layout.updateelement(element.id, element, true)
            if style.pstyle and element.height > (style.pstyle.linesize or 0) then
                style.pstyle.linesize = element.height
            end
        end
        common.stepline(g, style)
    end,
}
