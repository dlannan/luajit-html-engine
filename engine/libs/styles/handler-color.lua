--------------------------------------------------------------------------------
-- CSS color handler (always resolves to RGBA table or nil, never leaves a string)
--------------------------------------------------------------------------------
local csscolors = require("engine.libs.styles.csscolors")

return {
    open_handler = function(g, style, xml)
        local raw = (style._css and style._css["color"]) or style["color"]
        if type(raw) == "string" then
            local low = raw:match("^%s*(.-)%s*$"):lower()
            if low == "inherit" or low == "currentcolor" then
                local pcol = style.pstyle and style.pstyle.color
                style.color = (type(pcol) == "table") and pcol or nil
            elseif low == "initial" or low == "unset" then
                style.color = csscolors.rgba_color("#000000")
            else
                style.color = csscolors.rgba_color(raw) or style.color
            end
        elseif type(raw) == "table" then
            style.color = raw
        end
        if type(style.color) ~= "table" then style.color = nil end
    end,
}
