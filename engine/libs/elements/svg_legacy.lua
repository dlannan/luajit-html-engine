--------------------------------------------------------------------------------
-- Safe Handlers for Inline <svg> + SVG Child Elements and Legacy HTML Tags
-- (<center>, <nobr>, <font>, <wbr>, <template>) used on real-world web pages.
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local csscolors = require("engine.libs.styles.csscolors")

local M = {}

-- <svg>: suppress raw text children (<title>, <style>, <desc>) from bleeding into layout
M.svg = {
    opened = function(g, style, xml)
        style.notextprocess = true
        style.display = style.display or "inline-block"
        local attribs = (xml and xml.xarg) or {}
        if not style.explicit_width and attribs.width then
            local w = tonumber(tostring(attribs.width):match("^(%d*%.?%d+)"))
            if w and w > 0 then style.width = w; style.explicit_width = true end
        end
        if not style.explicit_height and attribs.height then
            local h = tonumber(tostring(attribs.height):match("^(%d*%.?%d+)"))
            if h and h > 0 then style.height = h; style.explicit_height = true end
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        if style.display ~= "none" then
            local w = tonumber(style.width) or 0
            local h = tonumber(style.height) or 0
            if w > 0 then g.cursor.left = g.cursor.left + w end
            if h > 0 then libstyle.update_linebox_height(g, h) end
        end
        common.elementclose(g, style, xml)
    end,
}

-- SVG child geometry/metadata tags (path, g, defs, rect, circle, etc.): no text or box spill
M.svg_child = {
    opened = function(g, style, xml)
        style.notextprocess = true
        style.display = "none"
    end,
    closed = function(g, style, xml) end,
}

-- <template>: inert document fragment (hidden)
M.template = {
    opened = function(g, style, xml)
        style.notextprocess = true
        style.display = "none"
    end,
    closed = function(g, style, xml) end,
}

-- <center>: legacy block container with centered text
M.center = {
    opened = function(g, style, xml)
        style.display = style.display or "block"
        style["text-align"] = style["text-align"] or "center"
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.defaultclose(g, style, xml)
    end,
}

-- <nobr>: inline span with white-space: nowrap
M.nobr = {
    opened = function(g, style, xml)
        style.white_space = "nowrap"
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}

-- <font size="..." color="...">: legacy inline formatting
local LEGACY_FONT_SIZES = { [1]=10, [2]=12, [3]=14, [4]=16, [5]=18, [6]=24, [7]=32 }
M.font = {
    opened = function(g, style, xml)
        local attribs = (xml and xml.xarg) or {}
        if attribs.color and not (style._css and style._css["color"]) then
            local col = csscolors.rgba_color(attribs.color)
            if col then style.color = col end
        end
        if attribs.size and not (style._css and style._css["font-size"]) then
            local sz_str = tostring(attribs.size):match("^%s*(.-)%s*$")
            local n = tonumber(sz_str)
            if n then
                if sz_str:sub(1,1) == "+" or sz_str:sub(1,1) == "-" then
                    style.textsize = math.max(9, (tonumber(style.textsize) or 14) + n * 2)
                elseif LEGACY_FONT_SIZES[n] then
                    style.textsize = LEGACY_FONT_SIZES[n]
                end
            end
        end
        common.elementopen(g, style, xml)
    end,
    closed = function(g, style, xml)
        common.elementclose(g, style, xml)
    end,
}

-- <wbr>: word break opportunity (no-op void inline)
M.wbr = {
    opened = function(g, style, xml) end,
    closed = function(g, style, xml) end,
}

return M
