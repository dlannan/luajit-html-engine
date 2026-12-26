--------------------------------------------------------------------------------
-- CSS font-family handler (safe against empty/non-string values)
--------------------------------------------------------------------------------
local utils = require("lua.utils")

return {
    open_handler = function(g, style, xml)
        local str = (style._css and style._css["font-family"]) or style["font-family"]
        if type(str) ~= "string" or #str == 0 then return end
        local faces = utils.csplit(str, ",")
        if faces and faces[1] then
            local face = faces[1]:gsub("[\"']", ""):match("^%s*(.-)%s*$")
            if face and #face > 0 then
                style.fontface = face
            end
        end
    end,
}
