--------------------------------------------------------------------------------
-- CSS Visual & Effect Handlers: background shorthand, background-image/repeat/size,
-- opacity, visibility, overflow/overflow-x/overflow-y, box-shadow, text-shadow,
-- cursor, transform, transition, animation, filter
--------------------------------------------------------------------------------
local csscolors = require("engine.libs.styles.csscolors")
local cssunits  = require("engine.libs.styles.cssunits")

local function get_raw(style, prop)
    if style._css and style._css[prop] ~= nil then return style._css[prop] end
    return style[prop]
end

local M = {}

M.background = {
    open_handler = function(g, style)
        local raw = get_raw(style, "background")
        if type(raw) ~= "string" then return end
        local low_all = raw:match("^%s*(.-)%s*$"):lower()
        if low_all == "none" or low_all == "transparent" then
            style["background-color"] = nil
            style.background_image = nil
            return
        end
        local tokens = cssunits.split_values(raw)
        for _, tok in ipairs(tokens) do
            local url = tok:match("^url%((.-)%)$")
            if url then
                style.background_image = url:gsub("[\"']", "")
            elseif not tok:lower():find("gradient%(", 1) then
                local col = csscolors.rgba_color(tok, style.color)
                if col then
                    if col.a == 0 then
                        style["background-color"] = nil
                    else
                        style["background-color"] = col
                    end
                end
            end
        end
    end,
}

M.background_image = {
    open_handler = function(g, style)
        local raw = get_raw(style, "background-image")
        if type(raw) == "string" then
            local url = raw:match("url%((.-)%)")
            style.background_image = url and url:gsub("[\"']", "") or raw
        end
    end,
}

M.background_repeat = {
    open_handler = function(g, style)
        local raw = get_raw(style, "background-repeat")
        if type(raw) == "string" then
            style.background_repeat = raw:lower()
        end
    end,
}

M.background_size = {
    open_handler = function(g, style)
        local raw = get_raw(style, "background-size")
        if type(raw) == "string" then
            style.background_size = raw:lower()
        end
    end,
}

M.opacity = {
    open_handler = function(g, style)
        local raw = get_raw(style, "opacity")
        local n = tonumber(raw)
        if n then
            if n < 0 then n = 0 elseif n > 1 then n = 1 end
            style.opacity = n
        elseif type(raw) == "string" and raw:match("^%s*[Ii][Nn][Hh][Ee][Rr][Ii][Tt]%s*$") then
            style.opacity = (style.pstyle and tonumber(style.pstyle.opacity)) or 1.0
        else
            style.opacity = 1.0
        end
    end,
}

M.visibility = {
    open_handler = function(g, style)
        local raw = get_raw(style, "visibility")
        if type(raw) == "string" then
            style.visibility = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.overflow = {
    open_handler = function(g, style)
        local raw = get_raw(style, "overflow")
        if type(raw) == "string" then
            local v = raw:match("^%s*(.-)%s*$"):lower()
            style.overflow = v
            style.overflow_x = v
            style.overflow_y = v
        end
    end,
}

M.overflow_x = {
    open_handler = function(g, style)
        local raw = get_raw(style, "overflow-x")
        if type(raw) == "string" then
            style.overflow_x = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.overflow_y = {
    open_handler = function(g, style)
        local raw = get_raw(style, "overflow-y")
        if type(raw) == "string" then
            style.overflow_y = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.box_shadow = {
    open_handler = function(g, style)
        local raw = get_raw(style, "box-shadow")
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
                    local px = cssunits.resolve_length(tok, { font_size = tonumber(style.textsize) or 14 })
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
        local raw = get_raw(style, "text-shadow")
        if type(raw) == "string" and raw ~= "none" then
            style.text_shadow = raw
        end
    end,
}

M.cursor = {
    open_handler = function(g, style)
        local raw = get_raw(style, "cursor")
        if type(raw) == "string" then
            style.cursor_style = raw:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.transform = {
    open_handler = function(g, style)
        local raw = get_raw(style, "transform")
        if type(raw) ~= "string" or raw == "none" then return end
        local tf = { tx = 0, ty = 0, sx = 1, sy = 1, rot = 0 }
        local tx, ty = raw:match("translate%(([^,]+),([^%)]+)%)")
        if tx then
            local fs = tonumber(style.textsize) or 14
            tf.tx = cssunits.resolve_length(tx, { font_size = fs }) or 0
            tf.ty = cssunits.resolve_length(ty, { font_size = fs }) or 0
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
        local raw = get_raw(style, "transition")
        if type(raw) == "string" then style.transition_raw = raw end
    end,
}

M.animation = {
    open_handler = function(g, style)
        local raw = get_raw(style, "animation")
        if type(raw) == "string" then style.animation_raw = raw end
    end,
}

M.filter = {
    open_handler = function(g, style)
        local raw = get_raw(style, "filter")
        if type(raw) == "string" then style.filter_raw = raw end
    end,
}

return M
