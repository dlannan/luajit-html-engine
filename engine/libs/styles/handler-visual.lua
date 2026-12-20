--------------------------------------------------------------------------------
-- CSS Visual & Effect Handlers: background shorthand, background-image/repeat/size,
-- opacity, visibility, overflow/overflow-x/overflow-y, box-shadow, text-shadow,
-- cursor, transform, transition, animation, filter
--------------------------------------------------------------------------------
local csscolors = require("engine.libs.styles.csscolors")
local cssunits  = require("engine.libs.styles.cssunits")

local M = {}

M.background = {
    open_handler = function(g, style)
        local raw = style["background"]
        if type(raw) ~= "string" then return end
        local tokens = cssunits.split_values(raw)
        for _, tok in ipairs(tokens) do
            local url = tok:match("^url%((.-)%)$")
            if url then
                style.background_image = url:gsub("[\"']", "")
            else
                local col = csscolors.rgba_color(tok, style["color"])
                if col then
                    style["background-color"] = col
                end
            end
        end
    end,
}

M.background_image = {
    open_handler = function(g, style)
        local raw = style["background-image"]
        if type(raw) == "string" then
            local url = raw:match("url%((.-)%)")
            style.background_image = url and url:gsub("[\"']", "") or raw
        end
    end,
}

M.background_repeat = {
    open_handler = function(g, style)
        if type(style["background-repeat"]) == "string" then
            style.background_repeat = style["background-repeat"]:lower()
        end
    end,
}

M.background_size = {
    open_handler = function(g, style)
        if type(style["background-size"]) == "string" then
            style.background_size = style["background-size"]:lower()
        end
    end,
}

M.opacity = {
    open_handler = function(g, style)
        local n = tonumber(style["opacity"])
        if n then
            if n < 0 then n = 0 elseif n > 1 then n = 1 end
            style.opacity = n
        end
    end,
}

M.visibility = {
    open_handler = function(g, style)
        if type(style["visibility"]) == "string" then
            style.visibility = style["visibility"]:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.overflow = {
    open_handler = function(g, style)
        if type(style["overflow"]) == "string" then
            local v = style["overflow"]:match("^%s*(.-)%s*$"):lower()
            style.overflow = v
            style.overflow_x = v
            style.overflow_y = v
        end
    end,
}

M.overflow_x = {
    open_handler = function(g, style)
        if type(style["overflow-x"]) == "string" then
            style.overflow_x = style["overflow-x"]:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.overflow_y = {
    open_handler = function(g, style)
        if type(style["overflow-y"]) == "string" then
            style.overflow_y = style["overflow-y"]:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.box_shadow = {
    open_handler = function(g, style)
        local raw = style["box-shadow"]
        if type(raw) ~= "string" or raw:match("^%s*none%s*$") then
            style.box_shadow = nil
            return
        end
        local tokens = cssunits.split_values(raw)
        local nums = {}
        local col = { r = 0, g = 0, b = 0, a = 64 }
        local inset = false
        for _, tok in ipairs(tokens) do
            if tok:lower() == "inset" then
                inset = true
            else
                local c = csscolors.rgba_color(tok)
                if c then
                    col = c
                else
                    local px = cssunits.resolve_length(tok, { font_size = style.textsize or 14 })
                    if px then table.insert(nums, px) end
                end
            end
        end
        style.box_shadow = {
            x      = nums[1] or 0,
            y      = nums[2] or 2,
            blur   = nums[3] or 4,
            spread = nums[4] or 0,
            color  = col,
            inset  = inset,
        }
    end,
}

M.text_shadow = {
    open_handler = function(g, style)
        if type(style["text-shadow"]) == "string" and style["text-shadow"] ~= "none" then
            style.text_shadow = style["text-shadow"]
        end
    end,
}

M.cursor = {
    open_handler = function(g, style)
        if type(style["cursor"]) == "string" then
            style.cursor_style = style["cursor"]:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.transform = {
    open_handler = function(g, style)
        local raw = style["transform"]
        if type(raw) ~= "string" or raw == "none" then return end
        local tf = { tx = 0, ty = 0, sx = 1, sy = 1, rot = 0 }
        local tx, ty = raw:match("translate%(([^,]+),([^%)]+)%)")
        if tx then
            tf.tx = cssunits.resolve_length(tx, { font_size = style.textsize or 14 }) or 0
            tf.ty = cssunits.resolve_length(ty, { font_size = style.textsize or 14 }) or 0
        end
        local rot = raw:match("rotate%((%-?%d*%.?%d+)deg%)")
        if rot then tf.rot = math.rad(tonumber(rot) or 0) end
        local sc = raw:match("scale%((%-?%d*%.?%d+)%)")
        if sc then tf.sx = tonumber(sc) or 1; tf.sy = tf.sx end
        style.transform_parsed = tf
    end,
}

M.transition = {
    open_handler = function(g, style)
        if type(style["transition"]) == "string" then
            style.transition_raw = style["transition"]
        end
    end,
}

M.animation = {
    open_handler = function(g, style)
        if type(style["animation"]) == "string" then
            style.animation_raw = style["animation"]
        end
    end,
}

M.filter = {
    open_handler = function(g, style)
        if type(style["filter"]) == "string" then
            style.filter_raw = style["filter"]
        end
    end,
}

return M
