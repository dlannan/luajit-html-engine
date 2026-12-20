local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")

--------------------------------------------------------------------------------
-- Lists - <li> items inside <ul> and <ol>
--------------------------------------------------------------------------------
return {
    opened = function(g, style, xml)
        if style.list and style.pstyle and style.pstyle.list then
            style.margin.left = (style.margin.left or 0) + (style.pstyle.list.depth or 1) * (style.textsize or 14)
            if style.list.ltype == "ordered" then
                style.pstyle.list.index = (style.pstyle.list.index or 1) + 1
            end
        end
        if libstyle.is_linebox_open(g) then
            libstyle.flush_linebox(g, style)
        else
            common.stepline(g, style)
        end
        g.cursor.left = g.frame.left + (style.margin.left or 0)
        g.cursor.element_left = g.cursor.left
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
