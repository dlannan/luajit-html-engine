--------------------------------------------------------------------------------
-- CSS Box Model Handlers: width, height, min/max, box-sizing,
-- margin, padding, border, border-width/color/style/radius
--------------------------------------------------------------------------------
local cssunits  = require("engine.libs.styles.cssunits")
local csscolors = require("engine.libs.styles.csscolors")

local function make_ctx(g, style, axis)
    local vw = (g and g.frame and g.frame.width) or 1280
    local vh = (g and g.frame and g.frame.height) or 720
    local parent_size = vw
    if axis == "y" then
        parent_size = (style.pstyle and style.pstyle.resolved_height) or vh
    else
        parent_size = (style.pstyle and (style.pstyle.resolved_width or style.pstyle.maxwidth)) or vw
    end
    return {
        font_size      = style.textsize or 14.0,
        root_font_size = 16.0,
        parent_size    = parent_size,
        viewport_w     = vw,
        viewport_h     = vh,
    }
end

local function ensure_box(tbl, key)
    if type(tbl[key]) ~= "table" then
        tbl[key] = { top = 0, right = 0, bottom = 0, left = 0 }
    end
    return tbl[key]
end

local M = {}

M.width = {
    open_handler = function(g, style, xml)
        local raw = style["width"]
        if type(raw) == "string" then
            local px = cssunits.resolve_length(raw, make_ctx(g, style, "x"))
            if px then
                style.width = px
                style.resolved_width = px
                style.explicit_width = true
            end
        elseif type(raw) == "number" and raw > 0 then
            style.resolved_width = raw
        end
    end,
}

M.height = {
    open_handler = function(g, style, xml)
        local raw = style["height"]
        if type(raw) == "string" then
            local px = cssunits.resolve_length(raw, make_ctx(g, style, "y"))
            if px then
                style.height = px
                style.resolved_height = px
                style.explicit_height = true
            end
        elseif type(raw) == "number" and raw > 0 then
            style.resolved_height = raw
        end
    end,
}

M.min_width = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["min-width"], make_ctx(g, style, "x"))
        if px then style.min_width = px end
    end,
}

M.max_width = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["max-width"], make_ctx(g, style, "x"))
        if px then
            style.max_width = px
            style.maxwidth = px
        end
    end,
}

M.min_height = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["min-height"], make_ctx(g, style, "y"))
        if px then style.min_height = px end
    end,
}

M.max_height = {
    open_handler = function(g, style)
        local px = cssunits.resolve_length(style["max-height"], make_ctx(g, style, "y"))
        if px then style.max_height = px end
    end,
}

M.box_sizing = {
    open_handler = function(g, style)
        local v = style["box-sizing"]
        if type(v) == "string" then
            style.box_sizing = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.margin = {
    open_handler = function(g, style)
        local raw = style["margin"]
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.margin_auto = {
                left  = (box.left == "auto"),
                right = (box.right == "auto"),
            }
            style.margin = {
                top    = (box.top == "auto") and 0 or box.top,
                right  = (box.right == "auto") and 0 or box.right,
                bottom = (box.bottom == "auto") and 0 or box.bottom,
                left   = (box.left == "auto") and 0 or box.left,
            }
        end
    end,
}

local function make_side_handler(box_key, side)
    return {
        open_handler = function(g, style)
            local prop = box_key .. "-" .. side
            local raw = style[prop]
            if raw == nil then return end
            local box = ensure_box(style, box_key)
            if type(raw) == "string" and raw:match("^%s*auto%s*$") then
                if box_key == "margin" then
                    style.margin_auto = style.margin_auto or {}
                    style.margin_auto[side] = true
                end
                box[side] = 0
            else
                local axis = (side == "top" or side == "bottom") and "y" or "x"
                local px = cssunits.resolve_length(raw, make_ctx(g, style, axis))
                if px then box[side] = px end
            end
        end,
    }
end

M.margin_top    = make_side_handler("margin", "top")
M.margin_right  = make_side_handler("margin", "right")
M.margin_bottom = make_side_handler("margin", "bottom")
M.margin_left   = make_side_handler("margin", "left")

M.padding = {
    open_handler = function(g, style)
        local raw = style["padding"]
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.padding = {
                top    = (box.top == "auto") and 0 or box.top,
                right  = (box.right == "auto") and 0 or box.right,
                bottom = (box.bottom == "auto") and 0 or box.bottom,
                left   = (box.left == "auto") and 0 or box.left,
            }
        end
    end,
}

M.padding_top    = make_side_handler("padding", "top")
M.padding_right  = make_side_handler("padding", "right")
M.padding_bottom = make_side_handler("padding", "bottom")
M.padding_left   = make_side_handler("padding", "left")

M.border = {
    open_handler = function(g, style)
        local raw = style["border"]
        if type(raw) == "string" then
            local b = cssunits.parse_border_shorthand(raw, make_ctx(g, style, "x"))
            style.border = { top = b.width, right = b.width, bottom = b.width, left = b.width }
            style.border_style = b.style
            if b.style ~= "none" and b.style ~= "hidden" and (b.width or 0) > 0 then style.has_css_border = true end
            if b.color then style.border_color = b.color end
        end
    end,
}

local function make_border_side(side)
    return {
        open_handler = function(g, style)
            local raw = style["border-" .. side]
            if type(raw) == "string" then
                local b = cssunits.parse_border_shorthand(raw, make_ctx(g, style, "x"))
                local box = ensure_box(style, "border")
                box[side] = b.width
                style.border_style = b.style
            if b.style ~= "none" and b.style ~= "hidden" and (b.width or 0) > 0 then style.has_css_border = true end
                if b.color then style.border_color = b.color end
            end
        end,
    }
end

M.border_top    = make_border_side("top")
M.border_right  = make_border_side("right")
M.border_bottom = make_border_side("bottom")
M.border_left   = make_border_side("left")

M.border_width = {
    open_handler = function(g, style)
        local raw = style["border-width"]
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.border = {
                top    = tonumber(box.top) or 0,
                right  = tonumber(box.right) or 0,
                bottom = tonumber(box.bottom) or 0,
                left   = tonumber(box.left) or 0,
            }
            if (style.border.top + style.border.right + style.border.bottom + style.border.left) > 0 then
                style.has_css_border = true
            end
        end
    end,
}

M.border_color = {
    open_handler = function(g, style)
        local col = csscolors.rgba_color(style["border-color"], style["color"])
        if col then style.border_color = col end
    end,
}

M.border_style = {
    open_handler = function(g, style)
        local s = style["border-style"]
        if type(s) == "string" then
            style.border_style = s:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.border_radius = {
    open_handler = function(g, style)
        local raw = style["border-radius"]
        if type(raw) == "string" then
            local px = cssunits.resolve_length(raw:match("^%s*(%S+)"), make_ctx(g, style, "x"))
            style["border-radius"] = px or 0
        end
    end,
}

return M
