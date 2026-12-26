--------------------------------------------------------------------------------
-- Expanded Style & Display Model for luajit-html-engine
-- Preserves upstream FONT_SIZES, button defaults, and linebox flow while adding
-- HTML5 semantic tags, flex/grid display categories, safe pstyle guards, and
-- dynamic linebox height tracking for inline-blocks and images.
--------------------------------------------------------------------------------
local rapi       = require("engine.libs.htmlrender-api")
local layout     = require("engine.libs.htmllayout")
local styleprops = require("engine.libs.styles.cssprop-handlers")
local utils      = require("lua.utils")
local tinsert    = table.insert
local tremove    = table.remove

local FONT_SIZES = {
    h1 = 24.0, h2 = 20.0, h3 = 16.0, h4 = 14.0, h5 = 12.0, h6 = 10.0,
    p  = 14.0, normal = 12.0, blockquote = 12.0,
}

local TEXT_CONST = {
    NONE     = 0,
    TAB      = FONT_SIZES.p * 2.0,
    MARGINS  = 1.0 / 1.1875,
    HEADINGS = 1.0 / 1.8,
    BLOCK    = 0.8,
}

local TEXT_ALIGN = {
    LEFT = 1, CENTER = 2, RIGHT = 4, TOP = 8, MIDDLE = 16, BOTTOM = 32,
}

local DISPLAY_TYPES = {
    inline = 1, inlineblock = 2, block = 3, none = 4, table = 5, flex = 6, grid = 7,
}

local DEFAULT_DISPLAY = {
    html = "block", body = "block", div = "block", p = "block",
    section = "block", article = "block", nav = "block", header = "block",
    footer = "block", main = "block", aside = "block", figure = "block",
    figcaption = "block", address = "block", details = "block", summary = "block",
    dialog = "block", fieldset = "block", legend = "block", dl = "block",
    dt = "block", dd = "block", h1 = "block", h2 = "block", h3 = "block",
    h4 = "block", h5 = "block", h6 = "block", blockquote = "block",
    pre = "block", form = "block", hr = "block", ul = "block", ol = "block",
    li = "list-item", table = "table", thead = "table-header-group",
    tbody = "table-row-group", tfoot = "table-footer-group",
    tr = "table-row", td = "table-cell", th = "table-cell",
    text = "inline", span = "inline", a = "inline", b = "inline", strong = "inline",
    i = "inline", em = "inline", u = "inline", s = "inline",
    code = "inline", small = "inline", mark = "inline", sub = "inline",
    sup = "inline", del = "inline", ins = "inline", abbr = "inline",
    cite = "inline", q = "inline", time = "inline", br = "inline",
    label = "inline", button = "inline-block", input = "inline-block",
    textarea = "inline-block", select = "inline-block", img = "inline-block",
    canvas = "inline-block", progress = "inline-block", meter = "inline-block",
    head = "none", title = "none", meta = "none", link = "none",
    style = "none", script = "none", base = "none", noscript = "none",
}

local DisplayCategory = {
    BLOCK = 1, INLINE = 2, INLINE_BLOCK = 3, TABLE = 4,
    TABLE_ROW = 5, TABLE_CELL = 6, FLEX = 7, GRID = 8, NONE = 9,
}

local DISPLAY_CATEGORY_MAP = {
    ["block"]              = DisplayCategory.BLOCK,
    ["list-item"]          = DisplayCategory.BLOCK,
    ["inline"]             = DisplayCategory.INLINE,
    ["inline-block"]       = DisplayCategory.INLINE_BLOCK,
    ["inline-flex"]        = DisplayCategory.INLINE_BLOCK,
    ["inline-grid"]        = DisplayCategory.INLINE_BLOCK,
    ["table"]              = DisplayCategory.TABLE,
    ["table-header-group"] = DisplayCategory.TABLE,
    ["table-row-group"]    = DisplayCategory.TABLE,
    ["table-footer-group"] = DisplayCategory.TABLE,
    ["table-row"]          = DisplayCategory.TABLE_ROW,
    ["table-cell"]         = DisplayCategory.TABLE_CELL,
    ["flex"]               = DisplayCategory.FLEX,
    ["grid"]               = DisplayCategory.GRID,
    ["none"]               = DisplayCategory.NONE,
}

local function categorize_display(display_string)
    return DISPLAY_CATEGORY_MAP[display_string] or DisplayCategory.INLINE
end

local defaultlinesize = FONT_SIZES.normal
local defaultheight   = FONT_SIZES.normal

local function defaultmargin(style)
    return {
        top    = style.textsize * TEXT_CONST.MARGINS,
        bottom = style.textsize * TEXT_CONST.MARGINS,
        left   = 2,
        right  = 2,
    }
end

local function defaultpadding(style)
    return { top = 0, bottom = 0, left = 0, right = 0 }
end

local function defaultborder(style)
    return { top = 0, bottom = 0, left = 0, right = 0 }
end

local defaultstyle = {
    textsize    = FONT_SIZES.normal,
    linesize    = FONT_SIZES.normal,
    maxlinesize = 0,
    width       = 0,
    height      = 0,
}
defaultstyle.margin  = defaultmargin(defaultstyle)
defaultstyle.padding = defaultpadding(defaultstyle)
defaultstyle.border  = defaultborder(defaultstyle)

local function getmargin(style, topbottom, sides)
    local fr = topbottom or 0
    local fs = sides or 0
    return {
        top = style.textsize * fr, bottom = style.textsize * fr,
        left = fs, right = fs,
    }
end

local function extendmargin(style, topbottom, sides)
    local fr = topbottom or 0
    local fs = sides or 0
    local mgn = style.margin or defaultstyle.margin
    return {
        top = mgn.top + style.textsize * fr, bottom = mgn.bottom + style.textsize * fr,
        left = mgn.left + fs, right = mgn.right + fs,
    }
end

local function ensure_box_table(style, key)
    local b = style[key]
    if type(b) ~= "table" then
        b = { top = 0, bottom = 0, left = 0, right = 0 }
        style[key] = b
    else
        b.top    = tonumber(b.top) or 0
        b.bottom = tonumber(b.bottom) or 0
        b.left   = tonumber(b.left) or 0
        b.right  = tonumber(b.right) or 0
    end
    return b
end

local function style_setmargins(style, left, top, right, bottom)
    local m = ensure_box_table(style, "margin")
    m.top    = tonumber(top) or 0
    m.bottom = tonumber(bottom) or 0
    m.left   = tonumber(left) or 0
    m.right  = tonumber(right) or 0
end

local function gettextsize(g, style, text)
    local ts = tonumber(style.textsize)
    if ts and ts <= 0 then
        style.width = 0
        style.height = 0
        return 0, 0
    end
    if not (g and g.ctx and g.ctx.getstyle) then
        local fs = ts or 14
        local w = #(text or "") * (fs * 0.55)
        local h = fs * 1.25
        style.width = w
        style.height = h
        return w, h
    end
    local fontface  = g.ctx.getstyle(style)
    local fontscale = (ts or g.ctx.fontsize) / g.ctx.fontsize
    local mr        = (type(style.margin) == "table" and tonumber(style.margin.right)) or 0
    local wrapwidth = math.max(1, (g.frame.width - g.cursor.left - mr) / g.ctx.fontsize)
    local w, h      = rapi.text_getsize(text, fontscale, fontface, wrapwidth)
    style.width     = (tonumber(w) or 0) * g.ctx.fontsize
    style.height    = (tonumber(h) or 0) * g.ctx.fontsize
    return w, h
end

local function style_setpadding(style, left, top, right, bottom)
    local p = ensure_box_table(style, "padding")
    p.top    = tonumber(top) or 0
    p.bottom = tonumber(bottom) or 0
    p.left   = tonumber(left) or 0
    p.right  = tonumber(right) or 0
end

local function style_setborders(style, left, top, right, bottom)
    local b = ensure_box_table(style, "border")
    b.top    = tonumber(top) or 0
    b.bottom = tonumber(bottom) or 0
    b.left   = tonumber(left) or 0
    b.right  = tonumber(right) or 0
end

local function style_defaultbutton(style)
    style_setmargins(style, 0, 0, 0, 0)
    style_setpadding(style, 4, 1, 4, 1)
    style_setborders(style, 2, 1, 2, 1)
    style["border-radius"] = tonumber(style["border-radius"]) or 3
end

local function get_available_width(g, style)
    local frame_w = (g and g.frame and tonumber(g.frame.width)) or 960
    local avail = frame_w
    local cur = style and style.pstyle or nil
    while cur do
        local rw = tonumber(cur.resolved_width)
        if rw and rw > 0 then
            local p = (type(cur.padding) == "table") and cur.padding or nil
            local b = (type(cur.border) == "table") and cur.border or nil
            local inner = rw
                - ((p and (tonumber(p.left) or 0) + (tonumber(p.right) or 0)) or 0)
                - ((b and (tonumber(b.left) or 0) + (tonumber(b.right) or 0)) or 0)
            if inner > 0 and inner < avail then
                avail = inner
            end
            break
        end
        cur = cur.pstyle
    end
    local ml = (style and type(style.margin) == "table" and tonumber(style.margin.left)) or 0
    local mr = (style and type(style.margin) == "table" and tonumber(style.margin.right)) or 0
    return math.max(1, avail - ml - mr)
end

local function checkmargins(g, style)
    if style._margins_checked then return end
    style._margins_checked = true
    local margin = ensure_box_table(style, "margin")
    if g.cursor.element_top then
        local prev_margin = g.cursor.top - g.cursor.element_top
        if prev_margin < margin.top then
            g.cursor.top = g.cursor.top + (margin.top - prev_margin)
        end
        g.cursor.element_top = nil
    else
        g.cursor.top = g.cursor.top + margin.top
    end
    if g.cursor.element_left then
        local prev_margin = g.cursor.left - g.cursor.element_left
        if prev_margin < margin.left then
            g.cursor.left = g.cursor.left + (margin.left - prev_margin)
        end
    else
        g.cursor.left = g.cursor.left + margin.left
    end
end

local function applypadding(g, style, element)
    local p = ensure_box_table(style, "padding")
    local b = ensure_box_table(style, "border")
    g.cursor.left = g.cursor.left + p.left + b.left
    g.cursor.top  = g.cursor.top  + p.top  + b.top
end

local function applyspacing(g, style, element)
    local p = ensure_box_table(style, "padding")
    local b = ensure_box_table(style, "border")
    element.width  = (tonumber(element.width) or 0)  + p.left + p.right
    element.height = (tonumber(element.height) or 0) + p.top  + p.bottom
    g.cursor.top   = g.cursor.top   - p.top  - b.top
    g.cursor.left  = g.cursor.left  + p.right + p.left
end

-- Deterministic ordered style open pass (run font-size, line-height & box shorthands before side overrides)
local PRIORITY_PROPS = {
    "display", "font-size", "line-height", "font-family", "font-weight", "font-style", "color",
    "background", "background-color", "margin", "padding", "border", "border-width",
    "width", "height", "border-radius", "opacity", "z-index", "flex", "gap",
}

local function normalize_style_types(style)
    if type(style.textsize) ~= "number" then style.textsize = tonumber(style.textsize) or 14.0 end
    if type(style.linesize) ~= "number" then style.linesize = tonumber(style.linesize) or (style.textsize > 0 and style.textsize * 1.25 or 16.0) end
    if type(style.width) ~= "number"    then style.width = tonumber(style.width) or 0 end
    if type(style.height) ~= "number"   then style.height = tonumber(style.height) or 0 end
    if style.opacity ~= nil and type(style.opacity) ~= "number" then
        style.opacity = tonumber(style.opacity) or 1.0
    end
    if style["border-radius"] ~= nil and type(style["border-radius"]) ~= "number" then
        style["border-radius"] = tonumber(style["border-radius"]) or 0
    end
    if style["z-index"] ~= nil and type(style["z-index"]) ~= "number" then
        style["z-index"] = tonumber(style["z-index"])
    end
    if style.color ~= nil and type(style.color) ~= "table" then style.color = nil end
    if style["background-color"] ~= nil and type(style["background-color"]) ~= "table" then
        style["background-color"] = nil
    end
    ensure_box_table(style, "margin")
    ensure_box_table(style, "padding")
    ensure_box_table(style, "border")
end

local function styleopen(g, style, xml)
    local handled = {}
    local raw_css = style._css
    for _, k in ipairs(PRIORITY_PROPS) do
        if (raw_css and raw_css[k] ~= nil) or style[k] ~= nil then
            local sprop = styleprops[k]
            if type(sprop) == "table" and sprop.open_handler then
                sprop.open_handler(g, style, xml)
                handled[k] = true
            end
        end
    end
    if raw_css then
        for k, _ in pairs(raw_css) do
            if not handled[k] then
                local sprop = styleprops[k]
                if type(sprop) == "table" and sprop.open_handler then
                    sprop.open_handler(g, style, xml)
                    handled[k] = true
                end
            end
        end
    end
    for k, _ in pairs(style) do
        if not handled[k] then
            local sprop = styleprops[k]
            if type(sprop) == "table" and sprop.open_handler then
                sprop.open_handler(g, style, xml)
            end
        end
    end
    normalize_style_types(style)
end

local function styleclose(g, style, xml)
    if not (style and style.elementid) then return end
    local element = layout.getelement(style.elementid)
    if not element then return end
    local dim  = layout.getelementdim(element.id)
    local pdim = element.pid and layout.getelementdim(element.pid) or nil
    for k, _ in pairs(style) do
        local sprop = styleprops[k]
        if type(sprop) == "table" and sprop.closed_handler then
            sprop.closed_handler(g, style, element, dim, pdim)
        end
    end
    if dim and style.display ~= "none" then
        if dim.minX < element.pos.left then element.pos.left = dim.minX end
        if dim.minY < element.pos.top  then element.pos.top  = dim.minY end
        if not style.explicit_width then
            element.width = math.max(element.width or 0, dim.maxX - element.pos.left)
        end
        if not style.explicit_height then
            element.height = math.max(element.height or 0, dim.maxY - element.pos.top)
        end
    end
    if style.min_width  and element.width  < style.min_width  then element.width  = style.min_width  end
    if style.max_width  and element.width  > style.max_width  then element.width  = style.max_width  end
    if style.min_height and element.height < style.min_height then element.height = style.min_height end
    if style.max_height and element.height > style.max_height then element.height = style.max_height end
    layout.updateelement(element.id, element, true)
end

local function styleinput(style)
    style_setmargins(style, 0, 0, 0, 0)
    style_setpadding(style, 4, 2, 4, 2)
    style_setborders(style, 1, 1, 1, 1)
end

local function getformatted(g, style, text)
    if text and style.list then
        if style.list.ltype == "ordered" then
            text = string.format("%s.  %s", tostring(style.list.index), text)
        elseif style.list.ltype == "unordered" then
            text = string.format("%s  %s", tostring(style.list.index), text)
        end
    end
    return text
end

local function is_linebox_open(g)
    return g and g.lineboxes ~= nil and #g.lineboxes > 0
end

local function start_linebox(g, style)
    local lineboxes = g.lineboxes or {}
    tinsert(lineboxes, {
        elements  = {},
        left      = g.cursor.left,
        top       = g.cursor.top,
        frameleft = g.frame.left,
        linesize  = tonumber(style.linesize) or tonumber(style.textsize) or 14,
        display   = style.display or "inline",
    })
    g.lineboxes = lineboxes
end

local function update_linebox_height(g, h)
    if is_linebox_open(g) and h and h > 0 then
        local lbox = g.lineboxes[#g.lineboxes]
        if h > (lbox.linesize or 0) then
            lbox.linesize = h
        end
    end
end

local function get_linebox_height(g)
    if is_linebox_open(g) then
        return g.lineboxes[#g.lineboxes].linesize or 0
    end
    return 0
end

local function reset_linebox_height(g, h)
    if is_linebox_open(g) then
        g.lineboxes[#g.lineboxes].linesize = h or 14
    end
end

local function flush_linebox(g, style)
    if not is_linebox_open(g) then return end
    local lbox = tremove(g.lineboxes)
    local step = tonumber(lbox.linesize) or (style and tonumber(style.linesize)) or 14
    g.cursor.top = g.cursor.top + step
    g.cursor.element_top = g.cursor.top
    local mb = (style and type(style.margin) == "table" and tonumber(style.margin.bottom)) or 0
    g.cursor.top = g.cursor.top + mb
    local pml = (style and style.pstyle and type(style.pstyle.margin) == "table" and tonumber(style.pstyle.margin.left)) or 0
    g.cursor.left = g.frame.left + pml
    g.cursor.element_left = g.cursor.left
    return lbox.display
end

local function newlinebox(g, style)
    local lh = math.max(tonumber(style.linesize) or 14, tonumber(get_linebox_height(g)) or 0)
    g.cursor.element_top = g.cursor.top
    g.cursor.top  = g.cursor.top + lh + (type(style.margin) == "table" and tonumber(style.margin.bottom) or 0)
    g.cursor.left = g.frame.left + (type(style.margin) == "table" and tonumber(style.margin.left) or 0)
    g.cursor.element_left = g.cursor.left
    reset_linebox_height(g, style.textsize or 14)
end

local function handle_display(g, style, xml)
    local label = xml and xml.label or "span"
    local raw_display = style.display or DEFAULT_DISPLAY[label] or "inline"
    local parent_display = (style.pstyle and style.pstyle.display) or "block"
    local parent_cat  = categorize_display(parent_display)
    local current_cat = categorize_display(raw_display)

    if current_cat == DisplayCategory.NONE then
        style.display = "none"
        return "none"
    end

    if parent_cat == DisplayCategory.INLINE or parent_cat == DisplayCategory.INLINE_BLOCK then
        -- Inline or inline-block parents keep inline/inline-block children on the same line
        if current_cat == DisplayCategory.BLOCK or current_cat == DisplayCategory.FLEX or current_cat == DisplayCategory.GRID then
            flush_linebox(g, style)
        end
    elseif parent_cat == DisplayCategory.TABLE or parent_cat == DisplayCategory.TABLE_ROW or parent_cat == DisplayCategory.TABLE_CELL then
        -- Table elements manage their own row/cell flow; never flush outer lineboxes
    elseif parent_cat == DisplayCategory.BLOCK or parent_cat == DisplayCategory.FLEX or parent_cat == DisplayCategory.GRID then
        if current_cat == DisplayCategory.INLINE or current_cat == DisplayCategory.INLINE_BLOCK then
            if not is_linebox_open(g) then
                start_linebox(g, style)
            end
        elseif current_cat == DisplayCategory.BLOCK or current_cat == DisplayCategory.TABLE or current_cat == DisplayCategory.FLEX or current_cat == DisplayCategory.GRID then
            if is_linebox_open(g) then
                flush_linebox(g, style.pstyle or style)
            end
        end
    end

    style.display = raw_display
    return style.display
end

return {
    FONT_SIZES            = FONT_SIZES,
    TEXT_CONST            = TEXT_CONST,
    TEXT_ALIGN            = TEXT_ALIGN,
    DISPLAY_TYPES         = DISPLAY_TYPES,
    DEFAULT_DISPLAY       = DEFAULT_DISPLAY,
    DISPLAY_MAP           = DEFAULT_DISPLAY,
    defaultstyle          = defaultstyle,
    defaultmargin         = defaultmargin,
    defaultpadding        = defaultpadding,
    defaultborder         = defaultborder,
    defaultlinesize       = defaultlinesize,
    defaultheight         = defaultheight,
    defaultbutton         = style_defaultbutton,
    get_available_width   = get_available_width,
    getmargin             = getmargin,
    extendmargin          = extendmargin,
    setmargins            = style_setmargins,
    gettextsize           = gettextsize,
    setpadding            = style_setpadding,
    setborders            = style_setborders,
    checkmargins          = checkmargins,
    getformatted          = getformatted,
    applyspacing          = applyspacing,
    applypadding          = applypadding,
    close                 = styleclose,
    open                  = styleopen,
    styleinput            = styleinput,
    newlinebox            = newlinebox,
    handle_display        = handle_display,
    is_linebox_open       = is_linebox_open,
    flush_linebox         = flush_linebox,
    update_linebox_height = update_linebox_height,
    get_linebox_height    = get_linebox_height,
    reset_linebox_height  = reset_linebox_height,
}
