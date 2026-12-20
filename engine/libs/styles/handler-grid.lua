--------------------------------------------------------------------------------
-- CSS Grid Property Handlers
-- Supports: grid-template-columns, grid-template-rows, grid-column, grid-row,
--           justify-items, place-items
--------------------------------------------------------------------------------
local function ensure_grid(style)
    style.grid_cfg = style.grid_cfg or {
        template_columns = nil,
        template_rows    = nil,
        column           = nil,
        row              = nil,
        justify_items    = "stretch",
    }
    return style.grid_cfg
end

local M = {}

M.grid_template_columns = {
    open_handler = function(g, style)
        if type(style["grid-template-columns"]) == "string" then
            ensure_grid(style).template_columns = style["grid-template-columns"]
        end
    end,
}

M.grid_template_rows = {
    open_handler = function(g, style)
        if type(style["grid-template-rows"]) == "string" then
            ensure_grid(style).template_rows = style["grid-template-rows"]
        end
    end,
}

M.grid_column = {
    open_handler = function(g, style)
        if type(style["grid-column"]) == "string" then
            ensure_grid(style).column = style["grid-column"]
        end
    end,
}

M.grid_row = {
    open_handler = function(g, style)
        if type(style["grid-row"]) == "string" then
            ensure_grid(style).row = style["grid-row"]
        end
    end,
}

M.justify_items = {
    open_handler = function(g, style)
        if type(style["justify-items"]) == "string" then
            ensure_grid(style).justify_items = style["justify-items"]:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

return M
