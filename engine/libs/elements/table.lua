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
        element.table_rows = {}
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
            local max_bottom = telement.pos.top
            for ridx, row in ipairs(telement.table) do
                local x = table_left
                local row_h = 0
                local row_top = nil
                for col, td in ipairs(row) do
                    local element = layout.getelement(td.eid)
                    local width = columns[col] or 0
                    if element then
                        element.pos.left = x
                        element.width = width
                        layout.updateelement(td.eid, element, true)
                        if not row_top or element.pos.top < row_top then row_top = element.pos.top end
                        if (element.height or 0) > row_h then row_h = element.height or 0 end
                    end
                    x = x + width + 12
                end
                local row_w = math.max(0, x - table_left - 12)
                if row_w > total_w then total_w = row_w end
                local tr_el = telement.table_rows and telement.table_rows[ridx] or nil
                if tr_el then
                    tr_el.pos.left = table_left
                    if row_top then tr_el.pos.top = row_top end
                    tr_el.width  = math.max(tr_el.width or 0, row_w)
                    tr_el.height = math.max(tr_el.height or 0, row_h)
                    layout.updateelement(tr_el.id, tr_el, true)
                    local rb = tr_el.pos.top + tr_el.height
                    if rb > max_bottom then max_bottom = rb end
                end
            end
            if total_w > (telement.width or 0) then
                telement.width = total_w
            end
            if max_bottom > telement.pos.top + (telement.height or 0) then
                telement.height = max_bottom - telement.pos.top
            end
            layout.updateelement(telement.id, telement, true)
        end
        common.defaultclose(g, style, xml)
    end,
}
