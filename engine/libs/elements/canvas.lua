--------------------------------------------------------------------------------
-- HTML5 <canvas> 2D Drawing Surface Element (backed by Sokol GP command queue)
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        local attribs = xml.xarg or {}
        style.display = style.display or "inline-block"
        style.width   = style.explicit_width and style.width or tonumber(attribs.width) or 300
        style.height  = style.explicit_height and style.height or tonumber(attribs.height) or 150
        style.notextprocess = true
        local element = common.elementopen(g, style, xml)
        element.canvas_cmds = xml.canvas_cmds or {}
        layout.addcanvasobject(g, style, element.canvas_cmds)
        g.cursor.left = g.cursor.left + style.width
        libstyle.update_linebox_height(g, style.height)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
