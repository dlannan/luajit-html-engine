--------------------------------------------------------------------------------
-- CSS Positioning Handlers: position, top, right, bottom, left, z-index, float, clear
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

local function get_raw(style, prop)
    if style._css and style._css[prop] ~= nil then return style._css[prop] end
    return style[prop]
end

local M = {}

M.position = {
    open_handler = function(g, style)
        local p = get_raw(style, "position")
        if type(p) == "string" then
            style.position = p:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

local function make_offset(prop, axis)
    return {
        open_handler = function(g, style)
            local raw = get_raw(style, prop)
            if raw == nil then return end
            local vw = (g and g.frame and g.frame.width) or 1280
            local vh = (g and g.frame and g.frame.height) or 720
            local px = cssunits.resolve_length(raw, {
                font_size   = tonumber(style.textsize) or 14,
                parent_size = (axis == "x") and vw or vh,
                viewport_w  = vw,
                viewport_h  = vh,
            })
            if px then
                style.offsets = style.offsets or {}
                style.offsets[prop] = px
            end
        end,
    }
end

M.top    = make_offset("top", "y")
M.bottom = make_offset("bottom", "y")
M.left   = make_offset("left", "x")
M.right  = make_offset("right", "x")

M.z_index = {
    open_handler = function(g, style)
        local raw = get_raw(style, "z-index")
        local z = tonumber(raw)
        if z then
            style["z-index"] = z
        else
            style["z-index"] = nil
        end
    end,
}

M.float = {
    open_handler = function(g, style)
        local f = get_raw(style, "float")
        if type(f) == "string" then
            style.float = f:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

M.clear = {
    open_handler = function(g, style)
        local c = get_raw(style, "clear")
        if type(c) == "string" then
            style.clear = c:match("^%s*(.-)%s*$"):lower()
        end
    end,
}

return M
