--------------------------------------------------------------------------------
-- Non-visual Head/Metadata Elements: <meta>, <base>, <noscript>
--------------------------------------------------------------------------------
local common = require("engine.libs.elements-common")

return {
    opened = function(g, style, xml)
        style.display = "none"
        style.notextprocess = true
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
