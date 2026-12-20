--------------------------------------------------------------------------------
-- Inline <span> container element
--------------------------------------------------------------------------------
local common = require("engine.libs.elements-common")

return {
    opened = function(g, style, xml)
        style.display = style.display or "inline"
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
