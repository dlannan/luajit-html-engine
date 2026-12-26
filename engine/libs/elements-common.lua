--------------------------------------------------------------------------------
-- Common HTML Element Open/Close Helpers for luajit-html-engine
-- Fixes:
--   * handle_display runs BEFORE layout.addelement so flushed lineboxes update
--     cursor position prior to recording the new element origin
--   * Block containers apply CSS padding/border frame insets on open and
--     include bottom/right padding + child bounds on close so rows never
--     overflow their enclosing box container
--   * defaultclose flushes any open inline linebox BEFORE closing container
--   * <button> and <input type="submit/reset/button"> measure exact outer
--     dimensions without double-counting left/top padding
--------------------------------------------------------------------------------
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

local function apply_text_transform(text, transform)
    if not transform or transform == "none" then return text end
    if transform == "uppercase" then return text:upper() end
    if transform == "lowercase" then return text:lower() end
    if transform == "capitalize" then
        return (text:gsub("(%a)([%w_\x27]*)", function(a, b) return a:upper() .. b end))
    end
    return text
end

local function has_drawable_box(style)
    if not style then return false end
    if style.etype == "text" or style.etype == "button" or style.etype == "input" then
        return false
    end
    if style["background-color"] then return true end
    if style.box_shadow then return true end
    if (style.has_css_border or style.border_color) and style.border and
       ((style.border.top or 0) > 0 or (style.border.right or 0) > 0 or
        (style.border.bottom or 0) > 0 or (style.border.left or 0) > 0) then
        return true
    end
    return false
end

local NO_FRAME_BOX_TAGS = {
    html = true, table = true, thead = true, tbody = true, tfoot = true,
    tr = true, td = true, th = true, button = true, input = true,
    select = true, textarea = true, hr = true, img = true, canvas = true,
    progress = true, meter = true, text = true, svg = true,
}

local function is_block_box_container(style)
    if not style then return false end
    local disp = style.display
    if disp ~= "block" and disp ~= "list-item" then return false end
    if NO_FRAME_BOX_TAGS[style.etype] then return false end
    return true
end

local function is_flex_or_grid_child(style)
    local pdisp = style and style.pstyle and style.pstyle.display or nil
    return pdisp == "flex" or pdisp == "inline-flex" or pdisp == "grid" or pdisp == "inline-grid"
end

local function elementopen(g, style, xml)
    libstyle.open(g, style, xml)
    if style.display ~= "none" then
        libstyle.handle_display(g, style, xml)
    end
    -- Apply top/left CSS margins for block/flex/grid containers (if not already applied)
    if style.display == "block" or style.display == "flex" or style.display == "grid" then
        if style.etype ~= "html" and style.etype ~= "body" and not style._margins_checked then
            local m = (type(style.margin) == "table") and style.margin or nil
            if m and ((tonumber(m.top) or 0) > 0 or (tonumber(m.left) or 0) > 0) then
                libstyle.checkmargins(g, style)
            end
        end
    end

    local element = layout.addelement(g, style, xml and xml.xarg, xml)
    style.elementid = element.id
    if xml then xml.eid = element.id end
    element.cursor_top = g.cursor.top

    -- Inset child frame for normal-flow block containers with padding, border, or explicit width
    if is_block_box_container(style) then
        local p = (type(style.padding) == "table") and style.padding or {}
        local b = (type(style.border) == "table") and style.border or {}
        local pl, pt, pr, pb = tonumber(p.left) or 0, tonumber(p.top) or 0, tonumber(p.right) or 0, tonumber(p.bottom) or 0
        local bl, bt, br, bb = 0, 0, 0, 0
        if style.has_css_border or style.border_color then
            bl, bt, br, bb = tonumber(b.left) or 0, tonumber(b.top) or 0, tonumber(b.right) or 0, tonumber(b.bottom) or 0
        end
        local has_insets = (pl > 0 or pt > 0 or pr > 0 or pb > 0 or bl > 0 or bt > 0 or br > 0 or bb > 0)
        local has_box = has_insets or style.explicit_width or has_drawable_box(style)
        if has_box then
            local mr = (type(style.margin) == "table" and tonumber(style.margin.right)) or 0
            local outer_w
            if style.explicit_width and tonumber(style.width) and style.width > 0 then
                outer_w = style.width
            else
                outer_w = math.max(0, (g.frame.width or 960) - (element.pos.left - (g.frame.left or 0)) - mr)
            end
            style._saved_frame = {
                left  = g.frame.left,
                width = g.frame.width,
            }
            style._box_outer_w = outer_w
            style._box_insets  = { l = pl + bl, t = pt + bt, r = pr + br, b = pb + bb }

            g.frame.left  = element.pos.left + pl + bl
            g.frame.width = math.max(20, outer_w - (pl + bl + pr + br))
            g.cursor.left = g.frame.left
            g.cursor.element_left = g.frame.left
            if pt + bt > 0 then
                g.cursor.top = element.pos.top + pt + bt
                g.cursor.element_top = nil
            end
        end
    end

    return element
end

local function elementclose(g, style, xml)
    if xml == nil and style == nil then return end
    local element = style and style.elementid and layout.getelement(style.elementid) or nil

    -- Restore inset frame & compute full enclosing container dimensions (including padding/border)
    if style and style._saved_frame then
        g.frame.left  = style._saved_frame.left
        g.frame.width = style._saved_frame.width
        local ins = style._box_insets or { l = 0, t = 0, r = 0, b = 0 }
        local outer_w = style._box_outer_w or 0
        style._saved_frame = nil

        if element and style.display ~= "none" then
            local dim = layout.getelementdim(element.id)
            local content_bottom = element.pos.top + ins.t
            if dim and dim.maxY > content_bottom then content_bottom = dim.maxY end
            if g.cursor and g.cursor.top and g.cursor.top > content_bottom then
                content_bottom = g.cursor.top
            end
            local needed_h = (content_bottom - element.pos.top) + ins.b
            if not style.explicit_height then
                element.height = math.max(element.height or 0, needed_h)
            end

            local content_right = (dim and dim.maxX) or (element.pos.left + ins.l)
            local needed_w = (content_right - element.pos.left) + ins.r
            if not style.explicit_width then
                if style.etype == "body" then
                    element.width = math.max(outer_w, needed_w)
                elseif is_flex_or_grid_child(style) then
                    element.width = math.max(element.width or 0, needed_w)
                elseif has_drawable_box(style) and style.display == "block" and style.etype ~= "mark" then
                    element.width = math.max(outer_w, needed_w)
                else
                    element.width = math.max(element.width or 0, needed_w)
                end
            end
            layout.updateelement(element.id, element, true)
        end
    end

    libstyle.close(g, style, xml)
    if has_drawable_box(style) then
        layout.addbackground(g, style, xml)
    end
end

local function textopened(g, style, xml)
    if style.display == "none" then return end
    local text = (xml and xml.xarg and xml.xarg["text"]) or ""
    local ws = style.white_space or "normal"
    if ws ~= "pre" and ws ~= "pre-wrap" then
        -- Strip pure formatting newlines/tabs at boundaries, collapse internal whitespace
        text = text:gsub("^[\r\n\t]+", ""):gsub("[\r\n\t]+$", "")
        text = text:gsub("[\r\n\t]+", " ")
        text = text:gsub("  +", " ")
        if text == "" then
            style._skipped_empty_text = true
            return
        end
    end
    text = apply_text_transform(text, style.text_transform)

    style.etype = "text"
    text = libstyle.getformatted(g, style, text)
    libstyle.gettextsize(g, style, text)
    local element = elementopen(g, style, xml)
    local ls = tonumber(style.linesize) or tonumber(style.textsize) or 14
    local sh = tonumber(style.height) or 0
    if ls < sh then ls = sh end
    style.linesize = ls
    layout.addtextobject(g, style, text)
end

local function textclosed(g, style, xml)
    if style.display == "none" or style._skipped_empty_text then return end
    g.cursor.left = g.cursor.left + (style.width or 0)
    elementclose(g, style, xml)
    local h = tonumber(style.height) or 0
    libstyle.update_linebox_height(g, h)
    local mb = (type(style.margin) == "table" and tonumber(style.margin.bottom)) or 0
    local pl = (style.pstyle and tonumber(style.pstyle.linesize)) or 0
    if style.pstyle and (h + mb > pl) then
        style.pstyle.linesize = h
        g.cursor.element_top = g.cursor.top + h
    end
    local element = style.elementid and layout.getelement(style.elementid) or nil
    if element then
        layout.updatetext(element.id, element)
    end
end

local function getlineheight(style)
    local lh = tonumber(style.textsize) or 14
    local sh = tonumber(style.height) or 0
    if sh > lh then lh = sh end
    return lh
end

local function stepline(g, style)
    g.cursor.top = g.cursor.top + (tonumber(style.linesize) or 14)
    g.cursor.element_top = g.cursor.top
    local m = (type(style.margin) == "table") and style.margin or nil
    g.cursor.top = g.cursor.top + (m and tonumber(m.bottom) or 0)
    g.cursor.left = g.frame.left + (m and tonumber(m.left) or 0)
    g.cursor.element_left = g.cursor.left
end

local function defaultclose(g, style, xml)
    local had_block_frame = style and (style._saved_frame ~= nil)
    -- Flush any open inline linebox BEFORE closing container so its height is included
    if style and (style.display == "block" or style.display == "list-item" or
                  style.display == "flex" or style.display == "grid") then
        if libstyle.is_linebox_open(g) then
            libstyle.flush_linebox(g, style)
        end
    end
    elementclose(g, style, xml)
    if style and (style.display == "block" or style.display == "list-item" or
                  style.display == "flex" or style.display == "grid") then
        local element = style.elementid and layout.getelement(style.elementid) or nil
        if element and style.etype ~= "html" and style.etype ~= "body" then
            local elem_bottom = (element.pos.top or 0) + (element.height or 0)
            if elem_bottom > g.cursor.top then
                g.cursor.top = elem_bottom
            end
            if had_block_frame or style.display == "flex" or style.display == "grid" then
                local mb = (type(style.margin) == "table" and tonumber(style.margin.bottom)) or 0
                g.cursor.element_top = g.cursor.top
                if mb > 0 then
                    g.cursor.top = g.cursor.top + mb
                end
            end
        end
    end
    g.cursor.left = g.frame.left
    g.cursor.element_left = g.frame.left
end

local function closenone(g, style) end

local function elementbutton(g, style, xml)
    local attribs = (xml and xml.xarg) or {}
    libstyle.defaultbutton(style)
    local element = elementopen(g, style, xml)
    local p = element.padding or { left = 0, top = 0, right = 0, bottom = 0 }
    local b = element.border  or { left = 0, top = 0, right = 0, bottom = 0 }

    if style.etype == "input" then
        local atype = (attribs.type or "button"):lower()
        local label = attribs.value
        if (not label or #label == 0) then
            if atype == "submit" then label = "Submit"
            elseif atype == "reset" then label = "Reset"
            else label = "" end
        end
        local text_w, text_h = 0, tonumber(style.textsize) or 14
        if #label > 0 then
            libstyle.gettextsize(g, style, label)
            text_w = tonumber(style.width) or 0
            text_h = tonumber(style.height) or text_h
        end
        if not style.explicit_width then
            element.width = math.max(element.width or 0, text_w + (p.left or 0) + (p.right or 0) + (b.left or 0) + (b.right or 0))
        end
        if not style.explicit_height then
            element.height = math.max(element.height or 0, text_h + (p.top or 0) + (p.bottom or 0) + (b.top or 0) + (b.bottom or 0))
        end
        style.width  = element.width
        style.height = element.height
        element._btn_is_input = true
        element._btn_label    = label
        layout.addbuttonobject(g, style, { value = label })
    else
        element._btn_saved_top = element.pos.top
        libstyle.applypadding(g, style, element)
        layout.addbuttonobject(g, style, attribs)
    end
end

local function elementbuttonclose(g, style, xml)
    local element = style.elementid and layout.getelement(style.elementid) or nil
    if element then
        local p = element.padding or { left = 0, top = 0, right = 0, bottom = 0 }
        local b = element.border  or { left = 0, top = 0, right = 0, bottom = 0 }
        if not element._btn_is_input then
            g.cursor.top = element._btn_saved_top or element.pos.top
            local obj = layout.getelementdim(element.id)
            local content_w = obj and (obj.maxX - element.pos.left) or ((p.left or 0) + (b.left or 0))
            local content_h = obj and (obj.maxY - element.pos.top)  or ((p.top or 0) + (b.top or 0) + (tonumber(style.textsize) or 14))
            if not style.explicit_width then
                element.width = math.max(element.width or 0, content_w + (p.right or 0) + (b.right or 0))
            end
            if not style.explicit_height then
                element.height = math.max(element.height or 0, content_h + (p.bottom or 0) + (b.bottom or 0))
            end
        end
        local mr = (element.margin and tonumber(element.margin.right)) or 0
        g.cursor.left = element.pos.left + (element.width or 0) + mr + 4
        layout.updateelement(element.id, element, true)
        libstyle.update_linebox_height(g, element.height)
        if style.pstyle and (tonumber(element.height) or 0) > (tonumber(style.pstyle.linesize) or 0) then
            style.pstyle.linesize = element.height
        end
    end
    elementclose(g, style, xml)
end

return {
    elementopen        = elementopen,
    elementclose       = elementclose,
    elementbutton      = elementbutton,
    elementbuttonclose = elementbuttonclose,
    textopened         = textopened,
    textclosed         = textclosed,
    defaultclose       = defaultclose,
    closenone          = closenone,
    stepline           = stepline,
    getlineheight      = getlineheight,
}
