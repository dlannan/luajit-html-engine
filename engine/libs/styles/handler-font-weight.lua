--------------------------------------------------------------------------------
-- CSS font-weight handler (bold/bolder/normal/lighter + 100..900 numeric weights)
--------------------------------------------------------------------------------
return {
    open_handler = function(g, style, xml)
        local weight = (style._css and style._css["font-weight"]) or style["font-weight"]
        if type(weight) == "number" then
            style.fontweight = (weight >= 600) and 1 or 0
            return
        end
        if type(weight) ~= "string" then return end
        local low = weight:match("^%s*(.-)%s*$"):lower()
        local num = tonumber(low)
        if num then
            style.fontweight = (num >= 600) and 1 or 0
        elseif low == "bold" or low == "bolder" then
            style.fontweight = 1
        elseif low == "normal" or low == "lighter" or low == "initial" then
            style.fontweight = 0
        elseif low == "italic" then
            style.fontstyle = 1
        end
    end,
}
