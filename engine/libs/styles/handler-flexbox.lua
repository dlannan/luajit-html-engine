--------------------------------------------------------------------------------
-- CSS Flexbox Property Handlers
-- Supports: flex, flex-direction, flex-wrap, flex-flow, justify-content,
--           align-items, align-content, align-self, flex-grow, flex-shrink,
--           flex-basis, order, gap, row-gap, column-gap
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

local function ensure_flex(style)
    style.flex_cfg = style.flex_cfg or {
        direction       = "row",
        wrap            = "nowrap",
        justify_content = "flex-start",
        align_items     = "stretch",
        align_content   = "stretch",
        align_self      = "auto",
        grow            = 0,
        shrink          = 1,
        basis           = "auto",
        order           = 0,
        row_gap         = 0,
        column_gap      = 0,
    }
    return style.flex_cfg
end

local M = {}

M.flex_direction = {
    open_handler = function(g, style)
        local v = style["flex-direction"]
        if type(v) == "string" then
            ensure_flex(style).direction = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.flex_wrap = {
    open_handler = function(g, style)
        local v = style["flex-wrap"]
        if type(v) == "string" then
            ensure_flex(style).wrap = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.flex_flow = {
    open_handler = function(g, style)
        local v = style["flex-flow"]
        if type(v) == "string" then
            local fc = ensure_flex(style)
            for tok in v:lower():gmatch("%S+") do
                if tok == "row" or tok == "row-reverse" or tok == "column" or tok == "column-reverse" then
                    fc.direction = tok
                elseif tok == "nowrap" or tok == "wrap" or tok == "wrap-reverse" then
                    fc.wrap = tok
                end
            end
        end
    end,
}

M.justify_content = {
    open_handler = function(g, style)
        local v = style["justify-content"]
        if type(v) == "string" then
            ensure_flex(style).justify_content = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.align_items = {
    open_handler = function(g, style)
        local v = style["align-items"]
        if type(v) == "string" then
            ensure_flex(style).align_items = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.align_content = {
    open_handler = function(g, style)
        local v = style["align-content"]
        if type(v) == "string" then
            ensure_flex(style).align_content = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.align_self = {
    open_handler = function(g, style)
        local v = style["align-self"]
        if type(v) == "string" then
            ensure_flex(style).align_self = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.flex_grow = {
    open_handler = function(g, style)
        local n = tonumber(style["flex-grow"])
        if n then ensure_flex(style).grow = n end
    end,
}

M.flex_shrink = {
    open_handler = function(g, style)
        local n = tonumber(style["flex-shrink"])
        if n then ensure_flex(style).shrink = n end
    end,
}

M.flex_basis = {
    open_handler = function(g, style)
        local raw = style["flex-basis"]
        if type(raw) == "string" then
            local fc = ensure_flex(style)
            if raw:match("^%s*auto%s*$") then
                fc.basis = "auto"
            else
                fc.basis = cssunits.resolve_length(raw, { font_size = style.textsize or 14 }) or "auto"
            end
        end
    end,
}

M.flex = {
    open_handler = function(g, style)
        local raw = style["flex"]
        if type(raw) ~= "string" then return end
        local fc = ensure_flex(style)
        local low = raw:match("^%s*(.-)%s*$"):lower()
        if low == "none" then
            fc.grow = 0; fc.shrink = 0; fc.basis = "auto"
        elseif low == "auto" then
            fc.grow = 1; fc.shrink = 1; fc.basis = "auto"
        elseif low == "initial" then
            fc.grow = 0; fc.shrink = 1; fc.basis = "auto"
        else
            local parts = cssunits.split_values(low)
            if #parts == 1 then
                local n = tonumber(parts[1])
                if n then
                    fc.grow = n; fc.shrink = 1; fc.basis = 0
                else
                    fc.basis = cssunits.resolve_length(parts[1], { font_size = style.textsize or 14 }) or "auto"
                end
            elseif #parts == 2 then
                fc.grow = tonumber(parts[1]) or 0
                local n2 = tonumber(parts[2])
                if n2 then fc.shrink = n2
                else fc.basis = cssunits.resolve_length(parts[2], { font_size = style.textsize or 14 }) or "auto" end
            elseif #parts >= 3 then
                fc.grow   = tonumber(parts[1]) or 0
                fc.shrink = tonumber(parts[2]) or 1
                fc.basis  = (parts[3] == "auto") and "auto" or (cssunits.resolve_length(parts[3], { font_size = style.textsize or 14 }) or 0)
            end
        end
    end,
}

M.order = {
    open_handler = function(g, style)
        local n = tonumber(style["order"])
        if n then ensure_flex(style).order = n end
    end,
}

M.gap = {
    open_handler = function(g, style)
        local raw = style["gap"]
        if type(raw) ~= "string" then return end
        local parts = cssunits.split_values(raw)
        local ctx = { font_size = style.textsize or 14 }
        local fc = ensure_flex(style)
        local r = cssunits.resolve_length(parts[1], ctx) or 0
        local c = parts[2] and (cssunits.resolve_length(parts[2], ctx) or r) or r
        fc.row_gap = r
        fc.column_gap = c
        style.gap = { row = r, column = c }
    end,
}

M.row_gap = {
    open_handler = function(g, style)
        local r = cssunits.resolve_length(style["row-gap"], { font_size = style.textsize or 14 }) or 0
        ensure_flex(style).row_gap = r
        style.gap = style.gap or { row = 0, column = 0 }
        style.gap.row = r
    end,
}

M.column_gap = {
    open_handler = function(g, style)
        local c = cssunits.resolve_length(style["column-gap"], { font_size = style.textsize or 14 }) or 0
        ensure_flex(style).column_gap = c
        style.gap = style.gap or { row = 0, column = 0 }
        style.gap.column = c
    end,
}

return M
