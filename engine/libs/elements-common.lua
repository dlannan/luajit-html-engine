--------------------------------------------------------------------------------
-- Common HTML Element Open/Close Helpers for luajit-html-engine
-- Fixes:
--   * handle_display runs BEFORE layout.addelement so flushed lineboxes update
--     cursor position prior to recording the new element's origin
--   * defaultclose flushes any open inline linebox at block exit
--   * Only explicit CSS borders (has_css_border / border_color) trigger box border draws
--   * Leading/trailing newline whitespace trimmed cleanly without breaking inline spaces
--   * <input type="submit"> buttons measure their value text width
--------------------------------------------------------------------------------
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

local function apply_text_transform(text, transform)
    if not transform or transform == "none" then return text end
    if transform == "uppercase" then return text:upper() end
    if transform == "lowercase" then return text:lower() end
    if transform == "capitalize" then
        return (text:gsub("(%a)([%w_']*)", function(a, b) return a:upper() .. b end))
    end
    return text
end

local function elementopen(g, style, xml)
    libstyle.open(g, style, xml)
    if style.display ~= "none" then
        libstyle.handle_display(g, style, xml)
    end
    local element = layout.addelement(g, style, xml and xml.xarg, xml)
    style.elementid = element.id
    if xml then xml.eid = element.id end
    element.cursor_top = g.cursor.top
    return element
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

local function elementclose(g, style, xml)
    if xml == nil and style == nil then return end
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
    if style.linesize < style.height then style.linesize = style.height end
    layout.addtextobject(g, style, text)
end

local function textclosed(g, style, xml)
    if style.display == "none" or style._skipped_empty_text then return end
    g.cursor.left = g.cursor.left + (style.width or 0)
    elementclose(g, style, xml)
    local h = style.height or 0
    libstyle.update_linebox_height(g, h)
    if style.pstyle and (h + (style.margin and style.margin.bottom or 0) > (style.pstyle.linesize or 0)) then
        style.pstyle.linesize = h
        g.cursor.element_top = g.cursor.top + h
    end
    local element = style.elementid and layout.getelement(style.elementid) or nil
    if element then
        layout.updatetext(element.id, element)
    end
end

local function getlineheight(style)
    local lh = style.textsize or 14
    if (style.height or 0) > lh then lh = style.height end
    return lh
end

local function stepline(g, style)
    g.cursor.top = g.cursor.top + (style.linesize or 14)
    g.cursor.element_top = g.cursor.top
    g.cursor.top = g.cursor.top + (style.margin and style.margin.bottom or 0)
    g.cursor.left = g.frame.left + (style.margin and style.margin.left or 0)
    g.cursor.element_left = g.cursor.left
end

local function defaultclose(g, style, xml)
    elementclose(g, style, xml)
    if style and (style.display == "block" or style.display == "list-item" or
                  style.display == "flex" or style.display == "grid") then
        if libstyle.is_linebox_open(g) then
            libstyle.flush_linebox(g, style)
        end
    end
    g.cursor.left = g.frame.left
end

local function closenone(g, style) end

local function elementbutton(g, style, xml)
    local attribs = (xml and xml.xarg) or {}
    libstyle.defaultbutton(style)
    if style.etype == "input" and attribs.value and #attribs.value > 0 then
        local w, h = libstyle.gettextsize(g, style, attribs.value)
        style.width  = math.max(style.width or 0, w * (g.ctx and g.ctx.fontsize or 1))
        style.height = math.max(style.height or 0, h * (g.ctx and g.ctx.fontsize or 1))
    end
    local element = elementopen(g, style, xml)
    libstyle.applypadding(g, style, element)
    layout.addbuttonobject(g, style, attribs)
end

local function elementbuttonclose(g, style, xml)
    local element = style.elementid and layout.getelement(style.elementid) or nil
    if element then
        local obj = layout.getelementdim(element.id)
        if obj then
            element.width  = math.max(element.width or 0, obj.maxX - obj.minX)
            element.height = math.max(element.height or 0, obj.maxY - obj.minY)
        end
        libstyle.applyspacing(g, style, element)
        if style.etype == "input" then
            -- Advance cursor past the self-closing input button's measured width
            g.cursor.left = element.pos.left + element.width + (style.border.right or 0) + 4
        end
        layout.updatetext(element.id, element)
        libstyle.update_linebox_height(g, element.height)
        if style.pstyle and element.height > (style.pstyle.linesize or 0) then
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
