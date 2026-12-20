--------------------------------------------------------------------------------
-- CSS Typography Handlers: text-decoration, text-transform, letter-spacing,
-- word-spacing, white-space, text-overflow
--------------------------------------------------------------------------------
local bit = rawget(_G, "bit") or require("bit")
local cssunits = require("engine.libs.styles.cssunits")

local M = {}

M.text_decoration = {
    open_handler = function(g, style)
        local raw = style["text-decoration"]
        if type(raw) ~= "string" then return end
        local low = raw:lower()
        style.fontstyle = style.fontstyle or 0
        if low:find("underline", 1, true) then
            style.fontstyle = bit.bor(style.fontstyle, 2)
        elseif low:find("line-through", 1, true) then
            style.fontstyle = bit.bor(style.fontstyle, 4)
        elseif low:find("none", 1, true) then
            style.fontstyle = bit.band(style.fontstyle, bit.bnot(6))
        end
    end,
}

M.text_transform = {
    open_handler = function(g, style)
        local raw = style["text-transform"]
        if type(raw) == "string" then
            style.text_transform = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.letter_spacing = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["letter-spacing"], { font_size = style.textsize or 14 })
        if px then style.letter_spacing = px end
    end,
}

M.word_spacing = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["word-spacing"], { font_size = style.textsize or 14 })
        if px then style.word_spacing = px end
    end,
}

M.white_space = {
    open_handler = function(g, style)
        local raw = style["white-space"]
        if type(raw) == "string" then
            style.white_space = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.text_overflow = {
    open_handler = function(g, style)
        local raw = style["text-overflow"]
        if type(raw) == "string" then
            style.text_overflow = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

return M
