--------------------------------------------------------------------------------
-- HTML5 Table Structural Sections: <thead>, <tbody>, <tfoot>, <caption>, <colgroup>, <col>
--------------------------------------------------------------------------------
local common = require("engine.libs.elements-common")

return {
    opened = function(g, style, xml)
        local lbl = (xml.label or "tbody"):lower()
        if lbl == "colgroup" or lbl == "col" then
            style.display = "none"
        elseif lbl == "thead" then
            style["font-weight"] = style["font-weight"] or "bold"
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}
