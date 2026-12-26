--------------------------------------------------------------------------------
-- CSS Box Model Handlers: width, height, min/max, box-sizing,
-- margin, padding, border, border-width/color/style/radius
-- Guarantees strict Lua types: width/height/border-radius are always numbers,
-- and margin/padding/border are always { top, right, bottom, left } tables.
--------------------------------------------------------------------------------
local cssunits  = require("engine.libs.styles.cssunits")
local csscolors = require("engine.libs.styles.csscolors")

local function get_raw(style, prop)
    if style._css and style._css[prop] ~= nil then
        return style._css[prop]
    end
    return style[prop]
end

local function make_ctx(g, style, axis)
    local vw = (g and g.frame and g.frame.width) or 1280
    local vh = (g and g.frame and g.frame.height) or 720
    local parent_size = vw
    if axis == "y" then
        parent_size = (style.pstyle and tonumber(style.pstyle.resolved_height)) or vh
    else
        parent_size = (style.pstyle and (tonumber(style.pstyle.resolved_width) or tonumber(style.pstyle.maxwidth))) or vw
    end
    return {
        font_size      = tonumber(style.textsize) or 14.0,
        root_font_size = 16.0,
        parent_size    = parent_size,
        viewport_w     = vw,
        viewport_h     = vh,
    }
end

local function ensure_box(tbl, key)
    local cur = tbl[key]
    if type(cur) ~= "table" then
        tbl[key] = { top = 0, right = 0, bottom = 0, left = 0 }
    else
        cur.top    = tonumber(cur.top) or 0
        cur.right  = tonumber(cur.right) or 0
        cur.bottom = tonumber(cur.bottom) or 0
        cur.left   = tonumber(cur.left) or 0
    end
    return tbl[key]
end

local M = {}

M.width = {
    open_handler = function(g, style, xml)
        local raw = get_raw(style, "width")
        if type(raw) == "string" then
            local low = raw:match("^%s*(.-)%s*$"):lower()
            if low == "inherit" then
                local pw = style.pstyle and tonumber(style.pstyle.resolved_width)
                if pw and pw > 0 then
                    style.width = pw
                    style.resolved_width = pw
                    style.explicit_width = true
                elseif type(style.width) ~= "number" then
                    style.width = 0
                end
                return
            end
            local px = cssunits.resolve_length(raw, make_ctx(g, style, "x"))
            if px then
                if px < 0 then px = 0 end
                style.width = px
                style.resolved_width = px
                style.explicit_width = true
            else
                -- auto / fit-content / min-content / unknown keyword
                if type(style.width) ~= "number" then style.width = 0 end
                style.explicit_width = nil
            end
        elseif type(raw) == "number" then
            style.width = raw
            if raw > 0 then style.resolved_width = raw end
        elseif type(style.width) ~= "number" then
            style.width = 0
        end
    end,
}

M.height = {
    open_handler = function(g, style, xml)
        local raw = get_raw(style, "height")
        if type(raw) == "string" then
            local low = raw:match("^%s*(.-)%s*$"):lower()
            if low == "inherit" then
                local ph = style.pstyle and tonumber(style.pstyle.resolved_height)
                if ph and ph > 0 then
                    style.height = ph
                    style.resolved_height = ph
                    style.explicit_height = true
                elseif type(style.height) ~= "number" then
                    style.height = 0
                end
                return
            end
            local px = cssunits.resolve_length(raw, make_ctx(g, style, "y"))
            if px then
                if px < 0 then px = 0 end
                style.height = px
                style.resolved_height = px
                style.explicit_height = true
            else
                -- auto / fit-content / min-content / unknown keyword
                if type(style.height) ~= "number" then style.height = 0 end
                style.explicit_height = nil
            end
        elseif type(raw) == "number" then
            style.height = raw
            if raw > 0 then style.resolved_height = raw end
        elseif type(style.height) ~= "number" then
            style.height = 0
        end
    end,
}

M.min_width = {
    open_handler = function(g, style)
        local raw = get_raw(style, "min-width")
        local px = cssunits.resolve_length(raw, make_ctx(g, style, "x"))
        if px and px >= 0 then
            style.min_width = px
        elseif type(raw) == "string" then
            style.min_width = nil
        end
    end,
}

M.max_width = {
    open_handler = function(g, style)
        local raw = get_raw(style, "max-width")
        local px = cssunits.resolve_length(raw, make_ctx(g, style, "x"))
        if px and px >= 0 then
            style.max_width = px
            style.maxwidth = px
        elseif type(raw) == "string" then
            style.max_width = nil
        end
    end,
}

M.min_height = {
    open_handler = function(g, style)
        local raw = get_raw(style, "min-height")
        local px = cssunits.resolve_length(raw, make_ctx(g, style, "y"))
        if px and px >= 0 then
            style.min_height = px
        elseif type(raw) == "string" then
            style.min_height = nil
        end
    end,
}

M.max_height = {
    open_handler = function(g, style)
        local raw = get_raw(style, "max-height")
        local px = cssunits.resolve_length(raw, make_ctx(g, style, "y"))
        if px and px >= 0 then
            style.max_height = px
        elseif type(raw) == "string" then
            style.max_height = nil
        end
    end,
}

M.box_sizing = {
    open_handler = function(g, style)
        local v = get_raw(style, "box-sizing")
        if type(v) == "string" then
            style.box_sizing = v:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.margin = {
    open_handler = function(g, style)
        local raw = get_raw(style, "margin")
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.margin_auto = {
                left  = (box.left == "auto"),
                right = (box.right == "auto"),
            }
            style.margin = {
                top    = (box.top == "auto") and 0 or (tonumber(box.top) or 0),
                right  = (box.right == "auto") and 0 or (tonumber(box.right) or 0),
                bottom = (box.bottom == "auto") and 0 or (tonumber(box.bottom) or 0),
                left   = (box.left == "auto") and 0 or (tonumber(box.left) or 0),
            }
        else
            ensure_box(style, "margin")
        end
    end,
}

local function make_side_handler(box_key, side)
    return {
        open_handler = function(g, style)
            local prop = box_key .. "-" .. side
            local raw = get_raw(style, prop)
            if raw == nil then return end
            local box = ensure_box(style, box_key)
            if type(raw) == "string" and raw:match("^%s*[Aa][Uu][Tt][Oo]%s*$") then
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
        local raw = get_raw(style, "padding")
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.padding = {
                top    = math.max(0, (box.top == "auto") and 0 or (tonumber(box.top) or 0)),
                right  = math.max(0, (box.right == "auto") and 0 or (tonumber(box.right) or 0)),
                bottom = math.max(0, (box.bottom == "auto") and 0 or (tonumber(box.bottom) or 0)),
                left   = math.max(0, (box.left == "auto") and 0 or (tonumber(box.left) or 0)),
            }
        else
            ensure_box(style, "padding")
        end
    end,
}

M.padding_top    = make_side_handler("padding", "top")
M.padding_right  = make_side_handler("padding", "right")
M.padding_bottom = make_side_handler("padding", "bottom")
M.padding_left   = make_side_handler("padding", "left")

M.border = {
    open_handler = function(g, style)
        local raw = get_raw(style, "border")
        if type(raw) == "string" then
            local b = cssunits.parse_border_shorthand(raw, make_ctx(g, style, "x"))
            local w = tonumber(b.width) or 0
            style.border = { top = w, right = w, bottom = w, left = w }
            style.border_style = b.style
            if b.style ~= "none" and b.style ~= "hidden" and w > 0 then
                style.has_css_border = true
            else
                style.has_css_border = nil
            end
            if b.color then style.border_color = b.color end
        else
            ensure_box(style, "border")
        end
    end,
}

local function make_border_side(side)
    return {
        open_handler = function(g, style)
            local raw = get_raw(style, "border-" .. side)
            if type(raw) == "string" then
                local b = cssunits.parse_border_shorthand(raw, make_ctx(g, style, "x"))
                local box = ensure_box(style, "border")
                local w = tonumber(b.width) or 0
                box[side] = w
                style.border_style = b.style
                if b.style ~= "none" and b.style ~= "hidden" and w > 0 then
                    style.has_css_border = true
                end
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
        local raw = get_raw(style, "border-width")
        if type(raw) == "string" then
            local box = cssunits.parse_box_shorthand(raw, make_ctx(g, style, "x"))
            style.border = {
                top    = math.max(0, tonumber(box.top) or 0),
                right  = math.max(0, tonumber(box.right) or 0),
                bottom = math.max(0, tonumber(box.bottom) or 0),
                left   = math.max(0, tonumber(box.left) or 0),
            }
            if (style.border.top + style.border.right + style.border.bottom + style.border.left) > 0 then
                style.has_css_border = true
            end
        end
    end,
}

M.border_color = {
    open_handler = function(g, style)
        local raw = get_raw(style, "border-color")
        local col = csscolors.rgba_color(raw, style.color)
        if col then style.border_color = col end
    end,
}

M.border_style = {
    open_handler = function(g, style)
        local s = get_raw(style, "border-style")
        if type(s) == "string" then
            style.border_style = s:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.border_radius = {
    open_handler = function(g, style)
        local raw = get_raw(style, "border-radius")
        if type(raw) == "string" then
            local first = raw:match("^%s*([^%s/]+)")
            local ref = math.min(
                (type(style.width) == "number" and style.width > 0) and style.width or 32,
                (type(style.height) == "number" and style.height > 0) and style.height or 32
            )
            local ctx = make_ctx(g, style, "x")
            ctx.parent_size = ref
            local px = first and cssunits.resolve_length(first, ctx) or 0
            style["border-radius"] = math.max(0, tonumber(px) or 0)
        elseif type(raw) == "number" then
            style["border-radius"] = math.max(0, raw)
        elseif type(style["border-radius"]) ~= "number" then
            style["border-radius"] = 0
        end
    end,
}

return M
