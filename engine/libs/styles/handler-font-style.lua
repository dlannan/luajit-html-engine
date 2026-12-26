--------------------------------------------------------------------------------
-- CSS font-style handler (italic/oblique/normal)
--------------------------------------------------------------------------------
return {
    open_handler = function(g, style, xml)
        local raw = (style._css and style._css["font-style"]) or style["font-style"]
        if type(raw) ~= "string" then return end
        local low = raw:match("^%s*(.-)%s*$"):lower()
        if low == "italic" or low:sub(1, 7) == "oblique" then
            style.fontstyle = 1
        elseif low == "normal" or low == "initial" then
            style.fontstyle = 0
        end
    end,
}
