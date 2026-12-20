--------------------------------------------------------------------------------
-- CSS display handler supporting block, inline, inline-block, flex, inline-flex,
-- grid, inline-grid, table, table-row, table-cell, list-item, none
--------------------------------------------------------------------------------
local VALID_DISPLAY = {
    ["block"] = true, ["inline"] = true, ["inline-block"] = true,
    ["flex"] = true, ["inline-flex"] = true,
    ["grid"] = true, ["inline-grid"] = true,
    ["table"] = true, ["table-row"] = true, ["table-cell"] = true,
    ["table-header-group"] = true, ["table-row-group"] = true, ["table-footer-group"] = true,
    ["list-item"] = true, ["none"] = true, ["contents"] = true,
}

return {
    open_handler = function(g, style, xml)
        local d = style["display"]
        if type(d) == "string" then
            d = d:match("^%s*(.-)%s*$"):lower()
            if VALID_DISPLAY[d] then
                style.display = d
            end
        end
    end,
}
