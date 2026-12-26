local common    = require("engine.libs.elements-common")
local libstyle  = require("engine.libs.elements-style")

return {
    opened = function(g, style, xml)
        local plist = style.pstyle and style.pstyle.list
        local depth = plist and plist.depth or 0
        style.list     = { ltype = "unordered", index = "•", depth = depth + 1 }
        style.linesize = style.textsize
        style.margin   = libstyle.getmargin(style, libstyle.TEXT_CONST.NONE, 0)
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.defaultclose(g, style, xml)
    end,
}
