--------------------------------------------------------------------------------
-- CSS background-color handler (always resolves to RGBA table or nil)
--------------------------------------------------------------------------------
local csscolors = require("engine.libs.styles.csscolors")

return {
    open_handler = function(g, style, xml)
        local raw = (style._css and style._css["background-color"]) or style["background-color"]
        if type(raw) == "string" then
            local low = raw:match("^%s*(.-)%s*$"):lower()
            if low == "transparent" or low == "none" or low == "initial" or low == "unset" then
                style["background-color"] = nil
            elseif low == "inherit" then
                local pbg = style.pstyle and style.pstyle["background-color"]
                style["background-color"] = (type(pbg) == "table") and pbg or nil
            else
                style["background-color"] = csscolors.rgba_color(raw, style.color) or nil
            end
        elseif type(raw) == "table" then
            style["background-color"] = raw
        else
            style["background-color"] = nil
        end
    end,
}
