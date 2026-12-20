local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        style.fontweight = 1
        local parent_rows = style.pstyle and style.pstyle.elementid and layout.getelement(style.pstyle.elementid) or nil
        local element = common.elementopen(g, style, xml)
        if parent_rows and parent_rows.rows then
            table.insert(parent_rows.rows, { eid = xml.eid, size = 0 })
            element.rowid = #parent_rows.rows
        end
    end,

    closed = function(g, style, xml)
        local element = style.elementid and layout.getelement(style.elementid) or nil
        if element then
            local obj = layout.getelementdim(element.id)
            if obj then
                element.width  = obj.maxX - obj.minX
                element.height = obj.maxY - obj.minY
            end
            local parent = style.pstyle and style.pstyle.elementid and layout.getelement(style.pstyle.elementid) or nil
            if parent and parent.rows and element.rowid and parent.rows[element.rowid] then
                parent.rows[element.rowid].size = element.width
            end
        end
        style.fontweight = nil
    end,
}
