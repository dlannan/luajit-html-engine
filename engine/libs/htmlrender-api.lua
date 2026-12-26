--------------------------------------------------------------------------------
-- Expanded Sokol GP / Fontstash / STB Render API for luajit-html-engine
-- Fixes:
--   * `alight == "right"` typo -> `align == "right"`
--   * Safe font fallback when custom font-family is not yet loaded
--   * Robust word-wrapping in calcMultiLines (gmatch("%S+"), relative wrapwidth)
--   * Accurate left-edge text drawing without double-offsetting center/right align
--   * Screen-space chrome drawing helpers unaffected by scroll or viewport offset
-- Adds:
--   * Scissor clipping stack (push_clip / pop_clip via sgp_scissor)
--   * Per-side CSS border rendering & rounded corner borders
--   * CSS box-shadow layered rendering & global opacity modulation
--   * Native Sokol GP rendering for <hr>, <progress>/<meter>/range,
--     checkbox, radio, <select>, and <canvas> 2D command queues
--   * Viewport scroll offset tracking
--------------------------------------------------------------------------------
local sapp  = require("sokol_app")
local stb   = require("stb")
local utils = require("lua.utils")
local ffi   = require("ffi")

local tinsert = table.insert
local tremove = table.remove

ffi.cdef [[
typedef struct {
    FONScontext* fons;
    float dpi_scale;
} state_t;
]]

local render_api = {
    left     = 0,
    top      = 0,
    scroll_x = 0,
    scroll_y = 0,
    opacity  = 1.0,
}
local cached_data    = {}
local clip_stack     = {}
local state          = ffi.new("state_t")
local linear_sampler = ffi.new("sg_sampler[1]")

local defaultcolor = { r = 0, g = 0, b = 0, a = 255.0 }

local function getRGBAColor(hexColor)
    return {
        a = bit.rshift(bit.band(hexColor, 0xFF000000), 24) / 255.0,
        b = bit.rshift(bit.band(hexColor, 0xFF0000), 16) / 255.0,
        g = bit.rshift(bit.band(hexColor, 0xFF00), 8) / 255.0,
        r = bit.band(hexColor, 0xFF) / 255.0,
    }
end

local function normalize_color_01(c)
    c = c or defaultcolor
    if type(c) == "number" then c = getRGBAColor(c) end
    local r, g, b, a = c.r or 0, c.g or 0, c.b or 0, c.a or 255
    if r > 1.0 or g > 1.0 or b > 1.0 or a > 1.0 then
        r = r / 255.0
        g = g / 255.0
        b = b / 255.0
        a = a / 255.0
    end
    return r, g, b, a * (render_api.opacity or 1.0)
end

local single_line = ffi.new("sgp_line[1]")
local function drawLine(x1, y1, x2, y2)
    sgp.sgp_push_transform()
    single_line[0].a.x = x1; single_line[0].a.y = y1
    single_line[0].b.x = x2; single_line[0].b.y = y2
    sgp.sgp_draw_lines(single_line, 1)
    sgp.sgp_pop_transform()
end

local lines = ffi.new("sgp_line[4]")
local function drawRect(x, y, w, h)
    sgp.sgp_push_transform()
    lines[0].a.x = x;     lines[0].a.y = y;     lines[0].b.x = x + w; lines[0].b.y = y
    lines[1].a.x = x + w; lines[1].a.y = y;     lines[1].b.x = x + w; lines[1].b.y = y + h
    lines[2].a.x = x + w; lines[2].a.y = y + h; lines[2].b.x = x;     lines[2].b.y = y + h
    lines[3].a.x = x;     lines[3].a.y = y + h; lines[3].b.x = x;     lines[3].b.y = y
    sgp.sgp_draw_lines(lines, 4)
    sgp.sgp_pop_transform()
end

local function colorRect(x, y, w, h, color)
    local r, g, b, a = normalize_color_01(color or { r = 255, g = 0, b = 255, a = 255 })
    sgp.sgp_push_transform()
    sgp.sgp_set_color(r, g, b, a)
    sgp.sgp_draw_filled_rect(x, y, w, h)
    sgp.sgp_pop_transform()
end

local pbuffer = {}
local function colorBorderedRect(x, y, w, h, color, cr)
    cr = tonumber(cr) or 0
    if cr <= 0 then
        colorRect(x, y, w, h, color)
        return
    end
    cr = math.min(cr, w * 0.5, h * 0.5)
    local hw = w * 0.5
    local hh = h * 0.5
    local r, g, b, a = normalize_color_01(color)
    sgp.sgp_push_transform()
    sgp.sgp_translate(x + hw, y + hh)
    sgp.sgp_set_color(r, g, b, a)

    local pbuffid = string.format("%d_%d_%d", math.floor(w), math.floor(h), math.floor(cr))
    local points_buffer = pbuffer[pbuffid]
    if points_buffer == nil then
        local div = (cr > 16) and (1.0 / 8) or (1.0 / 4)
        points_buffer = ffi.new("sgp_vec2[?]", 28 * 3 + 1)
        local idx = 0
        local sx, sy = 0, 0
        points_buffer[idx] = { x = sx, y = sy }
        local n90 = math.pi * 0.5
        local step = n90 * div
        local crclist = {
            {  hw - cr,  hh - cr,  1,  1, 0,   n90,  step },
            { -hw + cr,  hh - cr, -1,  1, n90, 0,   -step },
            { -hw + cr, -hh + cr, -1, -1, 0,   n90,  step },
            {  hw - cr, -hh + cr,  1, -1, n90, 0,   -step },
        }
        for cnrs = 1, 4 do
            local crc = crclist[cnrs]
            for theta = crc[5], crc[6], crc[7] do
                if idx < 28 * 3 then
                    points_buffer[idx] = {
                        x = crc[1] + crc[3] * cr * math.cos(theta),
                        y = crc[2] + crc[4] * cr * math.sin(theta),
                    }
                    idx = idx + 1
                    if idx % 3 == 1 and idx < 28 * 3 then
                        points_buffer[idx] = { x = sx, y = sy }
                        idx = idx + 1
                    end
                end
            end
        end
        if idx <= 28 * 3 then
            points_buffer[idx] = points_buffer[0]
        end
        pbuffer[pbuffid] = points_buffer
    end
    sgp.sgp_draw_filled_triangles_strip(points_buffer, 28 * 3 + 1)
    sgp.sgp_pop_transform()
end

local destrect = ffi.new("sgp_rect")
local src_images = {}
local function texRect(imageid, x, y, w, h, color)
    color = color or { r = 1.0, g = 1.0, b = 1.0, a = 1.0 }
    if not src_images[imageid] then return end
    sgp.sgp_push_transform()
    sgp.sgp_set_color(color.r, color.g, color.b, color.a * (render_api.opacity or 1.0))
    destrect.x = x; destrect.y = y; destrect.w = w; destrect.h = h
    sgp.sgp_set_image(0, imageid)
    sgp.sgp_set_sampler(0, linear_sampler)
    sgp.sgp_draw_textured_rect(0, destrect, src_images[imageid].rect)
    sgp.sgp_reset_image(0)
    sgp.sgp_reset_sampler(0)
    sgp.sgp_pop_transform()
end

local function load_image(filename)
    local width    = ffi.new("int[1]", {0})
    local height   = ffi.new("int[1]", {0})
    local channels = ffi.new("int[1]", {0})
    local data = stb.stbi_load(filename, width, height, channels, 4)
    local img = ffi.new("sg_image")
    if data == nil then return img, 0, 0 end
    local image_desc = ffi.new("sg_image_desc[1]")
    image_desc[0].width = width[0]
    image_desc[0].height = height[0]
    image_desc[0].data.subimage[0][0].ptr = data
    image_desc[0].data.subimage[0][0].size = width[0] * height[0] * 4
    img = sg.sg_make_image(image_desc)
    stb.stbi_image_free(data)
    return img, width[0], height[0]
end

local fontHeight = ffi.new("float[1]", {0.0})
local function getTextSize(text)
    local ptr = ffi.cast("const char *", ffi.string(text or ""))
    local w = fs.fonsTextBounds(state.fons, 0, 0, ptr, nil, nil) / render_api.fontsize
    fs.fonsVertMetrics(state.fons, nil, nil, fontHeight)
    local h = fontHeight[0] / render_api.fontsize
    return w, h
end

local lineCache = {}
local function calcMultiLines(wrapwidth, text)
    local id = string.format("%s|%d", text, math.floor(wrapwidth))
    if lineCache[id] then return lineCache[id] end
    local parts = {}
    local sw, default_h = getTextSize(" ")
    local cw, ch = 0, 0
    local parttext = ""
    for w in text:gmatch("%S+") do
        local ww, wh = getTextSize(w)
        if cw > 0 and cw + ww > wrapwidth then
            tinsert(parts, { x = 0, y = ch, w = cw, text = parttext:gsub("%s+$", "") })
            parttext = ""
            cw = 0
            ch = ch + (wh > 0 and wh or default_h)
        end
        if #parttext > 0 then
            parttext = parttext .. " " .. w
            cw = cw + sw + ww
        else
            parttext = w
            cw = ww
        end
    end
    if #parttext > 0 then
        tinsert(parts, { x = 0, y = ch, w = cw, text = parttext })
    end
    lineCache[id] = parts
    return parts
end

--------------------------------------------------------------------------------
-- Setup Rendering Context
--------------------------------------------------------------------------------
render_api.setup = function(self)
    state.dpi_scale = sapp.sapp_dpi_scale()
    render_api.fontsize = state.dpi_scale
    render_api.window = { x = 0, y = 0 }
    self.renderCtx.fonts = {}
    self.renderCtx.window = render_api.window
    local fonsdesc = ffi.new("sfons_desc_t[1]")
    fonsdesc[0].width  = 1024
    fonsdesc[0].height = 1024
    state.fons = fs.sfons_create(fonsdesc)

    self.renderCtx.fonts["Regular"]    = fs.fonsAddFont(state.fons, "sans", "projects/browser/data/fonts/LiberationSerif-Regular.ttf")
    self.renderCtx.fonts["Bold"]       = fs.fonsAddFont(state.fons, "sans-bold", "projects/browser/data/fonts/LiberationSerif-Bold.ttf")
    self.renderCtx.fonts["Italic"]     = fs.fonsAddFont(state.fons, "sans-italic", "projects/browser/data/fonts/LiberationSerif-Italic.ttf")
    self.renderCtx.fonts["BoldItalic"] = fs.fonsAddFont(state.fons, "sans-bolditalic", "projects/browser/data/fonts/LiberationSerif-BoldItalic.ttf")
    self.renderCtx.fonts["monospace"]  = self.renderCtx.fonts["Regular"]
    self.renderCtx.fontsize = render_api.fontsize
    render_api._default_font = self.renderCtx.fonts["Regular"]

    self.renderCtx.add_font = function(family, src)
        if family and src then
            local fid = fs.fonsAddFont(state.fons, family, src)
            if fid and fid >= 0 then
                self.renderCtx.fonts[family] = fid
            end
        end
    end

    self.renderCtx.getstyle = function(style)
        local fontface = style.fontface or style["font-family"] or "Regular"
        if type(fontface) == "string" then
            fontface = fontface:match("^%s*([^,]+)") or "Regular"
            fontface = fontface:gsub("[\"']", "")
        end
        if fontface == "Regular" or not self.renderCtx.fonts[fontface] then
            fontface = "Regular"
            if style.fontweight == 1 then fontface = "Bold" end
            if bit.band(style.fontstyle or 0, 1) == 1 then fontface = "Italic" end
            if bit.band(style.fontstyle or 0, 1) == 1 and style.fontweight == 1 then fontface = "BoldItalic" end
        end
        return self.renderCtx.fonts[fontface] or self.renderCtx.fonts["Regular"]
    end

    self.renderCtx.setstyle = function(style)
        local fontface = self.renderCtx.getstyle(style)
        fs.fonsSetFont(state.fons, fontface)
    end

    self.renderCtx.unsetstyle = function() end
    self.renderCtx.ctx = self.renderCtx

    local sampler_desc = ffi.new("sg_sampler_desc[1]")
    sampler_desc[0].min_filter = sg.SG_FILTER_LINEAR
    sampler_desc[0].mag_filter = sg.SG_FILTER_LINEAR
    linear_sampler = sg.sg_make_sampler(sampler_desc)
end

render_api.start = function(self)
    render_api.left = 0
    render_api.top  = 0
    render_api.opacity = 1.0
    clip_stack = {}
    fs.fonsClearState(state.fons)
end

render_api.finish = function(self)
    fs.sfons_flush(state.fons)
end

render_api.set_scroll = function(sx, sy)
    render_api.scroll_x = sx or 0
    render_api.scroll_y = sy or 0
end

render_api.get_scroll = function()
    return render_api.scroll_x or 0, render_api.scroll_y or 0
end

render_api.set_opacity = function(alpha)
    render_api.opacity = tonumber(alpha) or 1.0
end

--------------------------------------------------------------------------------
-- Scissor Clipping Stack (for overflow: hidden / scroll / auto)
--------------------------------------------------------------------------------
render_api.push_clip = function(x, y, w, h)
    local rx = math.floor(x + render_api.window.x - render_api.scroll_x)
    local ry = math.floor(y + render_api.window.y - render_api.scroll_y)
    local rw = math.max(0, math.floor(w))
    local rh = math.max(0, math.floor(h))
    if #clip_stack > 0 then
        local prev = clip_stack[#clip_stack]
        local x1 = math.max(rx, prev.x)
        local y1 = math.max(ry, prev.y)
        local x2 = math.min(rx + rw, prev.x + prev.w)
        local y2 = math.min(ry + rh, prev.y + prev.h)
        rx, ry, rw, rh = x1, y1, math.max(0, x2 - x1), math.max(0, y2 - y1)
    end
    tinsert(clip_stack, { x = rx, y = ry, w = rw, h = rh })
    sgp.sgp_scissor(rx, ry, rw, rh)
end

render_api.pop_clip = function()
    tremove(clip_stack)
    if #clip_stack > 0 then
        local top = clip_stack[#clip_stack]
        sgp.sgp_scissor(top.x, top.y, top.w, top.h)
    else
        sgp.sgp_reset_scissor()
    end
end

--------------------------------------------------------------------------------
-- Text Measurement & Rendering (Fixed `alight` -> `align` typo & wrapping)
--------------------------------------------------------------------------------
render_api.text_getsize = function(text, fontscale, fontface, wrap_size)
    fs.fonsSetSize(state.fons, fontscale * render_api.fontsize)
    fs.fonsSetFont(state.fons, fontface)
    local w, h = getTextSize(text)
    if wrap_size and wrap_size > 0 and w > wrap_size then
        local lines_count = math.floor(w / wrap_size) + 1
        w = wrap_size
        h = lines_count * h
    end
    return w, h
end

render_api.set_window_font_scale = function(fontscale)
    fs.fonsSetSize(state.fons, fontscale * render_api.fontsize)
end

render_api.set_cursor_pos = function(left, top)
    render_api.left = left
    render_api.top  = top
end

render_api.set_text_align = function(align)
    local falign
    if align == "center" then
        falign = bit.bor(fs.FONS_ALIGN_CENTER, fs.FONS_ALIGN_TOP)
    elseif align == "right" then
        falign = bit.bor(fs.FONS_ALIGN_RIGHT, fs.FONS_ALIGN_TOP)
    else
        falign = bit.bor(fs.FONS_ALIGN_LEFT, fs.FONS_ALIGN_TOP)
    end
    fs.fonsSetAlign(state.fons, falign)
end

render_api.set_text_color = function(color)
    color = color or defaultcolor
    local r, g, b, a = normalize_color_01(color)
    sgp.sgp_set_color(r, g, b, a)
    fs.fonsSetColor(state.fons, fs.sfons_rgba(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), math.floor(a * 255)))
end

render_api.text = function(text, wrapwidth, align, underline, strikethrough)
    align = align or "left"
    -- Always draw from left edge since element.pos.left is already aligned by handler-text-align
    render_api.set_text_align("left")
    local x = render_api.left + render_api.window.x - render_api.scroll_x
    local y = render_api.top  + render_api.window.y - render_api.scroll_y
    local w, h = getTextSize(text)
    local uh = h - 0.1 * h
    if wrapwidth and wrapwidth > 0 and w > wrapwidth + 1 then
        local parts = calcMultiLines(wrapwidth, text)
        for _, p in ipairs(parts) do
            local lx = x + p.x
            if align == "center" and wrapwidth > (p.w or 0) then
                lx = x + (wrapwidth - p.w) * 0.5
            elseif align == "right" and wrapwidth > (p.w or 0) then
                lx = x + (wrapwidth - p.w)
            end
            fs.fonsDrawText(state.fons, lx, y + p.y, p.text, nil)
            if underline == true then
                local pw = getTextSize(p.text)
                drawLine(lx, y + p.y + uh, lx + pw, y + p.y + uh)
            elseif strikethrough == true then
                local pw = getTextSize(p.text)
                drawLine(lx, y + p.y + h * 0.5, lx + pw, y + p.y + h * 0.5)
            end
        end
    else
        fs.fonsDrawText(state.fons, x, y, text, nil)
        if underline == true then
            drawLine(x, y + uh, x + w, y + uh)
        elseif strikethrough == true then
            drawLine(x, y + h * 0.5, x + w, y + h * 0.5)
        end
    end
end

render_api.text_colored = function(text, r, g, b, a)
    local x = render_api.left + render_api.window.x - render_api.scroll_x
    local y = render_api.top  + render_api.window.y - render_api.scroll_y
    fs.fonsSetColor(state.fons, fs.sfons_rgba(r, g, b, a))
    fs.fonsDrawText(state.fons, x, y, text, nil)
end

--------------------------------------------------------------------------------
-- Screen-Space Helpers for Browser Chrome (ignores document window & scroll)
--------------------------------------------------------------------------------
render_api.draw_screen_rect_filled = function(x, y, w, h, color)
    colorRect(x, y, tonumber(w) or 0, tonumber(h) or 0, color)
end

render_api.draw_screen_text = function(x, y, text, size, color)
    fs.fonsSetFont(state.fons, render_api._default_font or 0)
    fs.fonsSetSize(state.fons, (size or 13) * (render_api.fontsize or 1))
    render_api.set_text_align("left")
    render_api.set_text_color(color or { r = 15, g = 23, b = 42, a = 255 })
    fs.fonsDrawText(state.fons, x, y, tostring(text or ""), nil)
end

--------------------------------------------------------------------------------
-- CSS Box Shadows, Borders, Forms & Canvas 2D Primitives
--------------------------------------------------------------------------------
render_api.draw_box_shadow = function(x, y, w, h, shadow, radius)
    if not shadow then return end
    local sx = x + render_api.window.x - render_api.scroll_x + (shadow.x or 0)
    local sy = y + render_api.window.y - render_api.scroll_y + (shadow.y or 2)
    local spread = shadow.spread or 0
    local blur = math.max(1, shadow.blur or 4)
    local steps = math.min(4, math.max(1, math.floor(blur / 2)))
    local base_col = shadow.color or { r = 0, g = 0, b = 0, a = 64 }
    for i = steps, 1, -1 do
        local pad = spread + (i / steps) * blur * 0.5
        local layer_a = (base_col.a or 64) * (1.0 / (steps + 0.5))
        colorBorderedRect(sx - pad, sy - pad, w + pad * 2, h + pad * 2,
            { r = base_col.r, g = base_col.g, b = base_col.b, a = layer_a },
            (radius or 0) + pad * 0.3)
    end
end

render_api.draw_border = function(x, y, w, h, border, color)
    if not border then return end
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    local c = color or { r = 148, g = 163, b = 184, a = 255 }
    if (border.top or 0) > 0 then colorRect(sx, sy, w, border.top, c) end
    if (border.bottom or 0) > 0 then colorRect(sx, sy + h - border.bottom, w, border.bottom, c) end
    if (border.left or 0) > 0 then colorRect(sx, sy, border.left, h, c) end
    if (border.right or 0) > 0 then colorRect(sx + w - border.right, sy, border.right, h, c) end
end

render_api.button = function(text, w, h, color, cnr, text_color)
    local x = render_api.left + render_api.window.x - render_api.scroll_x
    local y = render_api.top  + render_api.window.y - render_api.scroll_y
    colorBorderedRect(x, y, tonumber(w) or 0, tonumber(h) or 0, color, cnr or 3)
    if text and #text > 0 then
        render_api.set_text_align("left")
        render_api.set_text_color(text_color or { r = 0, g = 0, b = 0, a = 255 })
        fs.fonsDrawText(state.fons, x + 5, y + 2, text, nil)
    end
end

render_api.input_text = function(text, w, h, color, cnr, placeholder, focused)
    local x = render_api.left + render_api.window.x - render_api.scroll_x
    local y = render_api.top  + render_api.window.y - render_api.scroll_y
    local bw = tonumber(w) or 120
    local bh = tonumber(h) or 24
    colorBorderedRect(x, y, bw, bh, { r = 255, g = 255, b = 255, a = 255 }, cnr or 3)
    local border_col = focused and { r = 37, g = 99, b = 235, a = 255 } or (color or { r = 148, g = 163, b = 184, a = 255 })
    local r, g, b, a = normalize_color_01(border_col)
    sgp.sgp_set_color(r, g, b, a)
    drawRect(x, y, bw, bh)
    if focused then
        drawRect(x - 1, y - 1, bw + 2, bh + 2)
    end
    local has_val = (text and #text > 0)
    local shown = has_val and text or (placeholder or "")
    if focused and has_val then
        shown = shown .. "|"
    elseif focused and not has_val then
        shown = "|"
    end
    if #shown > 0 then
        render_api.set_text_align("left")
        if has_val or focused then
            render_api.set_text_color({ r = 15, g = 23, b = 42, a = 255 })
        else
            render_api.set_text_color({ r = 148, g = 163, b = 184, a = 255 })
        end
        fs.fonsDrawText(state.fons, x + 6, y + 4, shown, nil)
    end
end

render_api.draw_checkbox = function(x, y, w, h, checked, is_radio, hovered, focused)
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    local cr = is_radio and (math.min(w, h) * 0.5) or 3
    colorBorderedRect(sx, sy, w, h, { r = 255, g = 255, b = 255, a = 255 }, cr)
    if focused or hovered then
        sgp.sgp_set_color(0.145, 0.388, 0.922, 1.0)
    else
        sgp.sgp_set_color(0.4, 0.45, 0.55, 1.0)
    end
    drawRect(sx, sy, w, h)
    if checked then
        colorBorderedRect(sx + 3, sy + 3, math.max(2, w - 6), math.max(2, h - 6), { r = 37, g = 99, b = 235, a = 255 }, math.max(0, cr - 2))
    end
end

render_api.draw_hr = function(x, y, w, h, color)
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    colorRect(sx, sy, w, math.max(1, h), color or { r = 203, g = 213, b = 225, a = 255 })
end

render_api.draw_progress = function(x, y, w, h, ratio, kind, hovered, active, focused)
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    ratio = math.max(0, math.min(1, tonumber(ratio) or 0))
    if kind == "range" then
        -- Track centered vertically inside the slider hit box
        local track_h = math.max(6, math.floor(h * 0.38))
        local track_y = sy + (h - track_h) * 0.5
        local track_cr = math.floor(track_h * 0.5)
        colorBorderedRect(sx, track_y, w, track_h, { r = 203, g = 213, b = 225, a = 255 }, track_cr)
        if ratio > 0 then
            colorBorderedRect(sx, track_y, math.max(4, w * ratio), track_h, { r = 37, g = 99, b = 235, a = 255 }, track_cr)
        end
        local thumb_d = math.max(16, h)
        local thumb_x = sx + (w - thumb_d) * ratio
        local thumb_y = sy + (h - thumb_d) * 0.5
        if active or focused or hovered then
            colorBorderedRect(thumb_x - 2, thumb_y - 2, thumb_d + 4, thumb_d + 4, { r = 147, g = 197, b = 253, a = 220 }, (thumb_d + 4) * 0.5)
        end
        local thumb_col = active and { r = 29, g = 78, b = 216, a = 255 } or { r = 15, g = 23, b = 42, a = 255 }
        colorBorderedRect(thumb_x, thumb_y, thumb_d, thumb_d, thumb_col, thumb_d * 0.5)
        return
    end
    local cr = math.floor(h * 0.4)
    colorBorderedRect(sx, sy, w, h, { r = 226, g = 232, b = 240, a = 255 }, cr)
    if ratio > 0 then
        local fill_col = (kind == "meter") and { r = 22, g = 163, b = 74, a = 255 } or { r = 37, g = 99, b = 235, a = 255 }
        colorBorderedRect(sx, sy, math.max(2, w * ratio), h, fill_col, cr)
    end
end

render_api.draw_select = function(x, y, w, h, label_text, hovered, focused)
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    colorBorderedRect(sx, sy, w, h, { r = 248, g = 250, b = 252, a = 255 }, 4)
    if focused or hovered then
        sgp.sgp_set_color(0.145, 0.388, 0.922, 1.0)
    else
        sgp.sgp_set_color(0.58, 0.64, 0.72, 1.0)
    end
    drawRect(sx, sy, w, h)
    if label_text and #label_text > 0 then
        render_api.set_text_align("left")
        render_api.set_text_color({ r = 15, g = 23, b = 42, a = 255 })
        fs.fonsDrawText(state.fons, sx + 8, sy + 4, label_text, nil)
    end
    drawLine(sx + w - 14, sy + h * 0.4, sx + w - 10, sy + h * 0.6)
    drawLine(sx + w - 10, sy + h * 0.6, sx + w - 6,  sy + h * 0.4)
end

render_api.draw_select_popup = function(x, y, w, item_h, options, selected_idx, hover_idx)
    if not options or #options == 0 then return end
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    local total_h = #options * item_h
    colorBorderedRect(sx, sy, w, total_h, { r = 255, g = 255, b = 255, a = 255 }, 4)
    for idx, opt in ipairs(options) do
        local iy = sy + (idx - 1) * item_h
        if idx == hover_idx then
            colorRect(sx + 1, iy + 1, w - 2, item_h - 2, { r = 219, g = 234, b = 254, a = 255 })
        elseif idx == selected_idx then
            colorRect(sx + 1, iy + 1, w - 2, item_h - 2, { r = 241, g = 245, b = 249, a = 255 })
        end
        render_api.set_text_align("left")
        render_api.set_text_color({ r = 15, g = 23, b = 42, a = 255 })
        fs.fonsDrawText(state.fons, sx + 8, iy + 4, opt.label or opt.value or "", nil)
    end
    sgp.sgp_set_color(0.145, 0.388, 0.922, 1.0)
    drawRect(sx, sy, w, total_h)
end

render_api.draw_canvas_cmds = function(x, y, w, h, cmds)
    if type(cmds) ~= "table" then return end
    local sx = x + render_api.window.x - render_api.scroll_x
    local sy = y + render_api.window.y - render_api.scroll_y
    render_api.push_clip(x, y, w, h)
    for _, cmd in ipairs(cmds) do
        if cmd.op == "fillRect" then
            colorRect(sx + (cmd.x or 0), sy + (cmd.y or 0), cmd.w or 0, cmd.h or 0, cmd.color)
        elseif cmd.op == "strokeRect" then
            local r, g, b, a = normalize_color_01(cmd.color)
            sgp.sgp_set_color(r, g, b, a)
            drawRect(sx + (cmd.x or 0), sy + (cmd.y or 0), cmd.w or 0, cmd.h or 0)
        elseif cmd.op == "line" then
            local r, g, b, a = normalize_color_01(cmd.color)
            sgp.sgp_set_color(r, g, b, a)
            drawLine(sx + (cmd.x1 or 0), sy + (cmd.y1 or 0), sx + (cmd.x2 or 0), sy + (cmd.y2 or 0))
        elseif cmd.op == "fillText" then
            render_api.set_text_align("left")
            render_api.set_text_color(cmd.color)
            fs.fonsDrawText(state.fons, sx + (cmd.x or 0), sy + (cmd.y or 0), tostring(cmd.text or ""), nil)
        end
    end
    render_api.pop_clip()
end

render_api.image_load = function(filename)
    local cachedid = cached_data[filename]
    if cachedid then
        return cachedid, src_images[cachedid].rect.w, src_images[cachedid].rect.h
    end
    local imgid, w, h = load_image(filename)
    local srcrect = ffi.new("sgp_rect", { 0, 0, w, h })
    src_images[imgid] = { rect = srcrect }
    cached_data[filename] = imgid
    return imgid, w, h
end

render_api.image_add = function(imgid, w, h)
    local x = render_api.left + render_api.window.x - render_api.scroll_x
    local y = render_api.top  + render_api.window.y - render_api.scroll_y
    texRect(imgid, x, y, w, h)
end

render_api.draw_rect = function(x, y, w, h, color)
    local r, g, b, a = normalize_color_01(color)
    sgp.sgp_set_color(r, g, b, a)
    drawRect(x - render_api.scroll_x, y - render_api.scroll_y, tonumber(w), tonumber(h))
end

render_api.draw_rect_filled = function(x, y, w, h, color)
    colorRect(x - render_api.scroll_x, y - render_api.scroll_y, tonumber(w), tonumber(h), color)
end

render_api.draw_rounded_rect_filled = function(x, y, w, h, color, radius)
    colorBorderedRect(x + render_api.window.x - render_api.scroll_x, y + render_api.window.y - render_api.scroll_y, tonumber(w), tonumber(h), color, radius or 0)
end

return render_api
