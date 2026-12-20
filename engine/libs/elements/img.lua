local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")
local rapi     = require("engine.libs.htmlrender-api")

return {
    opened = function(g, style, xml)
        style.etype = "img"
        local attribs = xml.xarg or {}
        if attribs.width  then style.width  = tonumber(attribs.width)  or style.width  end
        if attribs.height then style.height = tonumber(attribs.height) or style.height end
        if attribs.src then
            style.src = attribs.src
            if style.imgid == nil then
                local imgid, twidth, theight = rapi.image_load(attribs.src)
                style.imgid = imgid
                if style.width == 0 or style.width == nil then style.width = twidth or 16 end
                if style.height == 0 or style.height == nil then style.height = theight or 16 end
            end
        end
        style.display = style.display or "inline-block"
        libstyle.handle_display(g, style, xml)
        local element = layout.addelement(g, style, xml.xarg, xml)
        style.elementid = element.id
        xml.eid = element.id
        element.cursor_top = g.cursor.top
        layout.addimageobject(g, style)
    end,

    closed = function(g, style, xml)
        local element = style.elementid and layout.getelement(style.elementid) or nil
        if element then
            element.height = tonumber(style.height) or element.height
            element.width  = tonumber(style.width)  or element.width
            layout.updatetext(element.id, element)
            g.cursor.left = g.cursor.left + element.width
            g.cursor.element_left = g.cursor.left
            libstyle.update_linebox_height(g, element.height)
            if style.pstyle and element.height > (style.pstyle.linesize or 0) then
                style.pstyle.linesize = element.height
            end
        end
    end,
}
