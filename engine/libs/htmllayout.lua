--------------------------------------------------------------------------------
-- Expanded Layout & Rasterization Engine for luajit-html-engine
-- Fixes & Adds:
--   * Correct CSS Painter's Algorithm order: container backgrounds/borders/shadows
--     paint in pre-order (eid ascending) BEFORE foreground controls/images/text
--     within each z-index stacking layer (fixes body bg covering children!)
--   * One-shot dirty-tracked advanced layout pass (Flexbox, Grid, positioning,
--     margin:auto) so coordinates never drift cumulatively across frames
--   * Full viewport/parent width distribution for auto-width flex/grid containers
--   * Explicit CSS border check so table/form layout spacing never draws grey boxes
--   * Interactive hit-testing, scroll wheel, and keyboard input dispatch
--------------------------------------------------------------------------------
local tinsert     = table.insert
local tremove     = table.remove

require("engine.utils.copy")
local rapi        = require("engine.libs.htmlrender-api")
local csscolors   = require("engine.libs.styles.csscolors")
local utils       = require("lua.utils")
local events      = require("projects.browser.events")
local htmlevents  = require("engine.libs.htmlevents")
local ltreelib    = require("engine.utils.layouttree")
local layout_flex = require("engine.libs.layout_flex")
local layout_grid = require("engine.libs.layout_grid")

local render        = {}
local render_lookup = {}
local layout        = {}
local elements      = {}
local element_nodes = {}
local element_ids   = {}
local ltree         = ltreelib.new()
local scroll_state  = { x = 0, y = 0, max_y = 0 }
local layout_dirty  = true
local active_slider = nil  -- { node, ele, robj, start_val } during range thumb drag
local open_select   = nil  -- { node, ele, robj, item_h, hover_idx } when dropdown open

--------------------------------------------------------------------------------
local function reset()
    render        = {}
    render_lookup = {}
    elements      = {}
    element_nodes = {}
    element_ids   = {}
    ltree         = ltreelib.new()
    scroll_state  = { x = 0, y = 0, max_y = 0 }
    layout_dirty  = true
    active_slider = nil
    open_select   = nil
    rapi.set_scroll(0, 0)
end

local function getparent(style)
    if style and style.pstyle and style.pstyle.elementid and element_ids[style.pstyle.elementid] then
        return element_ids[style.pstyle.elementid].id
    end
    return nil
end

local function getgeometry() return ltree end

local function getrenderobj(eid)
    local rid = render_lookup[eid]
    return rid and render[rid] or nil
end

local function getelement(eid)
    return element_ids[eid]
end

local function getelementdim(eid)
    local node = element_nodes[eid]
    return node and node.aabb or nil
end

local function translate_descendants(node, dx, dy)
    if (dx == 0 and dy == 0) or not node or not node.children then return end
    for _, child in ipairs(node.children) do
        local cel = child.object
        if cel and cel.pos then
            cel.pos.left = cel.pos.left + dx
            cel.pos.top  = cel.pos.top  + dy
        end
        if child.aabb then
            child.aabb.minX = child.aabb.minX + dx
            child.aabb.maxX = child.aabb.maxX + dx
            child.aabb.minY = child.aabb.minY + dy
            child.aabb.maxY = child.aabb.maxY + dy
        end
        translate_descendants(child, dx, dy)
    end
end

local function updateelement(eid, element, force_update)
    local node = element_nodes[eid]
    if not node then return end
    local newaabb = {
        minX = element.pos.left,
        minY = element.pos.top,
        maxX = element.pos.left + (element.width or 0),
        maxY = element.pos.top  + (element.height or 0),
    }
    ltreelib.shuffle(node, node.aabb, newaabb)
    node.aabb.minX = newaabb.minX
    node.aabb.minY = newaabb.minY
    node.aabb.maxX = newaabb.maxX
    node.aabb.maxY = newaabb.maxY
    local is_hidden = (element.style and element.style.display == "none")
    if not is_hidden and ((element.width or 0) > 0 or (element.height or 0) > 0 or force_update) then
        ltreelib.update(node, node.aabb)
    end
end

local function updatetext(eid, element)
    local node = element_nodes[eid]
    if not node then return end
    node.aabb.minX = element.pos.left
    node.aabb.minY = element.pos.top
    node.aabb.maxX = element.pos.left + (element.width or 0)
    node.aabb.maxY = element.pos.top  + (element.height or 0)
    if not (element.style and element.style.display == "none") then
        ltreelib.update(node, node.aabb)
    end
end

--------------------------------------------------------------------------------
-- One-Shot Advanced Layout Pass: Flexbox, CSS Grid, margin:auto & Positioning
--------------------------------------------------------------------------------
local function resolve_available_width(el)
    if el.style and el.style.explicit_width and el.width and el.width > 0 then
        return el.width
    end
    local frame_w = (layout.frame and layout.frame.width and layout.frame.width > 0) and layout.frame.width or 960
    local avail   = frame_w
    local pid     = el.pid
    while pid do
        local pel = element_ids[pid]
        if pel and pel.width and pel.width > 0 and pel.etype ~= "html" then
            local pp = pel.padding or {}
            local pb = (pel.style and (pel.style.has_css_border or pel.style.border_color)) and pel.border or {}
            local inner_w = pel.width
                - (tonumber(pp.left) or 0) - (tonumber(pp.right) or 0)
                - (tonumber(pb.left) or 0) - (tonumber(pb.right) or 0)
            if inner_w > 0 and inner_w < avail then
                avail = inner_w
            end
            if pel.style and pel.style.explicit_width or pel.etype == "body" then
                break
            end
        end
        pid = pel and pel.pid or nil
    end
    local ml = (el.margin and el.margin.left) or 0
    local mr = (el.margin and el.margin.right) or 0
    return math.max(1, avail - ml - mr)
end

local function constrain_item_descendants(item_node, item_el)
    if not (item_node and item_node.children and item_el) then return end
    local ip = item_el.padding or {}
    local has_b = item_el.style and (item_el.style.has_css_border or item_el.style.border_color)
    local ib = (has_b and item_el.border) or {}
    local pad_r = tonumber(ip.right) or 0
    local brd_r = tonumber(ib.right) or 0
    local pad_b = tonumber(ip.bottom) or 0
    local brd_b = tonumber(ib.bottom) or 0
    local inner_right = item_el.pos.left + (item_el.width or 0) - pad_r - brd_r
    local max_child_bottom = item_el.pos.top + (item_el.height or 0) - pad_b - brd_b

    local function walk(n, right_lim)
        if not n or not n.children then return end
        for _, child in ipairs(n.children) do
            local del = child.object
            if del and (not del.style or del.style.display ~= "none") then
                local avail_w = right_lim - (del.pos.left or 0)
                if avail_w > 1 and (del.width or 0) > avail_w then
                    del.width = avail_w
                    if del.etype == "text" then
                        local robj = nil
                        for _, r in ipairs(render) do
                            if r.eid == del.id and r.etype == "text" then robj = r; break end
                        end
                        if robj and type(robj.text) == "string" and robj.ctx and robj.ctx.ctx and robj.ctx.ctx.getstyle then
                            local ctx = robj.ctx.ctx
                            local fs = (del.style and tonumber(del.style.textsize)) or ctx.fontsize or 14
                            local fscale = fs / (ctx.fontsize or 14)
                            local fface = ctx.getstyle(del.style)
                            local wrap_u = math.max(1, avail_w / (ctx.fontsize or 14))
                            local _, nh = rapi.text_getsize(robj.text, fscale, fface, wrap_u)
                            local wrapped_h = (tonumber(nh) or 0) * (ctx.fontsize or 14)
                            if wrapped_h > (del.height or 0) then
                                del.height = wrapped_h
                            end
                        end
                    end
                    child.aabb.maxX = del.pos.left + (del.width or 0)
                    child.aabb.maxY = del.pos.top  + (del.height or 0)
                end
                local cbot = (del.pos.top or 0) + (del.height or 0)
                if cbot > max_child_bottom then
                    max_child_bottom = cbot
                end
                local cp = del.padding or {}
                local c_has_b = del.style and (del.style.has_css_border or del.style.border_color)
                local cb = (c_has_b and del.border) or {}
                local c_right = math.min(right_lim, (del.pos.left or 0) + (del.width or 0) - (tonumber(cp.right) or 0) - (tonumber(cb.right) or 0))
                walk(child, c_right)
            end
        end
    end

    walk(item_node, inner_right)
    local req_h = (max_child_bottom - item_el.pos.top) + pad_b + brd_b
    if req_h > (item_el.height or 0) then
        item_el.height = req_h
        item_node.aabb.maxY = item_el.pos.top + item_el.height
    end
end

local function run_advanced_layout_pass()
    if not layout_dirty then return end
    layout_dirty = false

    local function process_node(node)
        if not node then return end
        local el = node.object
        if el and el.style and el.style.display ~= "none" then
            local disp = el.style.display

            -- 1. Flexbox container
            if (disp == "flex" or disp == "inline-flex") and node.children and #node.children > 0 then
                local flex_items = {}
                local child_nodes = {}
                for _, cnode in ipairs(node.children) do
                    local cel = cnode.object
                    if cel and (not cel.style or cel.style.display ~= "none") then
                        tinsert(child_nodes, cnode)
                        tinsert(flex_items, {
                            id       = cel.id,
                            width    = cel.width or 0,
                            height   = cel.height or 0,
                            margin   = cel.margin,
                            padding  = cel.padding,
                            flex_cfg = cel.style and cel.style.flex_cfg or nil,
                        })
                    end
                end
                local container_w = resolve_available_width(el)
                local positioned, cw, ch = layout_flex.solve({
                    x        = el.pos.left,
                    y        = el.pos.top,
                    width    = container_w,
                    height   = (el.style.explicit_height and el.height) or 0,
                    padding  = el.padding,
                    border   = el.border,
                    flex_cfg = el.style.flex_cfg,
                }, flex_items)
                for idx, cnode in ipairs(child_nodes) do
                    local p = positioned[idx]
                    if p then
                        local cel = cnode.object
                        local dx = p.x - cel.pos.left
                        local dy = p.y - cel.pos.top
                        cel.pos.left = p.x
                        cel.pos.top  = p.y
                        cel.width    = p.width
                        cel.height   = p.height
                        cnode.aabb.minX = cel.pos.left
                        cnode.aabb.minY = cel.pos.top
                        cnode.aabb.maxX = cel.pos.left + cel.width
                        cnode.aabb.maxY = cel.pos.top  + cel.height
                        translate_descendants(cnode, dx, dy)
                        constrain_item_descendants(cnode, cel)
                        local c_rel_b = (cel.pos.top + cel.height) - (el.pos.top + ((el.padding and el.padding.top) or 0))
                        if c_rel_b > ch then ch = c_rel_b end
                    end
                end
                local pad_l = (el.padding and el.padding.left) or 0
                local pad_r = (el.padding and el.padding.right) or 0
                local pad_t = (el.padding and el.padding.top) or 0
                local pad_b = (el.padding and el.padding.bottom) or 0
                local has_b = el.style and (el.style.has_css_border or el.style.border_color)
                local brd_l = (has_b and el.border and el.border.left) or 0
                local brd_r = (has_b and el.border and el.border.right) or 0
                local brd_t = (has_b and el.border and el.border.top) or 0
                local brd_b = (has_b and el.border and el.border.bottom) or 0
                local old_bottom = el.pos.top + (el.height or 0)
                el.width  = math.max(container_w, cw + pad_l + pad_r + brd_l + brd_r)
                el.height = math.max(el.style.explicit_height and el.height or 0, ch + pad_t + pad_b + brd_t + brd_b)
                node.aabb.minX = el.pos.left
                node.aabb.minY = el.pos.top
                node.aabb.maxX = el.pos.left + el.width
                node.aabb.maxY = el.pos.top  + el.height
                local new_bottom = el.pos.top + el.height
                local delta_h = new_bottom - old_bottom
                -- Shift following siblings vertically if container height grew/shrank
                if math.abs(delta_h) > 0.5 and node.parent and node.parent.children then
                    local seen = false
                    for _, sib in ipairs(node.parent.children) do
                        if seen and sib.object then
                            sib.object.pos.top = sib.object.pos.top + delta_h
                            sib.aabb.minY = sib.aabb.minY + delta_h
                            sib.aabb.maxY = sib.aabb.maxY + delta_h
                            translate_descendants(sib, 0, delta_h)
                        elseif sib == node then
                            seen = true
                        end
                    end
                end

            -- 2. CSS Grid container
            elseif (disp == "grid" or disp == "inline-grid") and node.children and #node.children > 0 then
                local grid_items = {}
                local child_nodes = {}
                for _, cnode in ipairs(node.children) do
                    local cel = cnode.object
                    if cel and (not cel.style or cel.style.display ~= "none") then
                        tinsert(child_nodes, cnode)
                        tinsert(grid_items, {
                            id       = cel.id,
                            width    = cel.width or 0,
                            height   = cel.height or 0,
                            grid_cfg = cel.style and cel.style.grid_cfg or nil,
                        })
                    end
                end
                local container_w = resolve_available_width(el)
                local positioned, cw, ch = layout_grid.solve({
                    x        = el.pos.left,
                    y        = el.pos.top,
                    width    = container_w,
                    height   = (el.style.explicit_height and el.height) or 0,
                    padding  = el.padding,
                    border   = el.border,
                    gap      = el.style.gap,
                    grid_cfg = el.style.grid_cfg,
                    textsize = el.style.textsize,
                }, grid_items)
                for idx, cnode in ipairs(child_nodes) do
                    local p = positioned[idx]
                    if p then
                        local cel = cnode.object
                        local dx = p.x - cel.pos.left
                        local dy = p.y - cel.pos.top
                        cel.pos.left = p.x
                        cel.pos.top  = p.y
                        cel.width    = p.width
                        cel.height   = p.height
                        cnode.aabb.minX = cel.pos.left
                        cnode.aabb.minY = cel.pos.top
                        cnode.aabb.maxX = cel.pos.left + cel.width
                        cnode.aabb.maxY = cel.pos.top  + cel.height
                        translate_descendants(cnode, dx, dy)
                        constrain_item_descendants(cnode, cel)
                        local c_rel_b = (cel.pos.top + cel.height) - (el.pos.top + ((el.padding and el.padding.top) or 0))
                        if c_rel_b > ch then ch = c_rel_b end
                    end
                end
                local pad_l = (el.padding and el.padding.left) or 0
                local pad_r = (el.padding and el.padding.right) or 0
                local pad_t = (el.padding and el.padding.top) or 0
                local pad_b = (el.padding and el.padding.bottom) or 0
                local has_b = el.style and (el.style.has_css_border or el.style.border_color)
                local brd_l = (has_b and el.border and el.border.left) or 0
                local brd_r = (has_b and el.border and el.border.right) or 0
                local brd_t = (has_b and el.border and el.border.top) or 0
                local brd_b = (has_b and el.border and el.border.bottom) or 0
                local old_bottom = el.pos.top + (el.height or 0)
                el.width  = math.max(container_w, cw + pad_l + pad_r + brd_l + brd_r)
                el.height = math.max(el.style.explicit_height and el.height or 0, ch + pad_t + pad_b + brd_t + brd_b)
                node.aabb.minX = el.pos.left
                node.aabb.minY = el.pos.top
                node.aabb.maxX = el.pos.left + el.width
                node.aabb.maxY = el.pos.top  + el.height
                local delta_h = (el.pos.top + el.height) - old_bottom
                if math.abs(delta_h) > 0.5 and node.parent and node.parent.children then
                    local seen = false
                    for _, sib in ipairs(node.parent.children) do
                        if seen and sib.object then
                            sib.object.pos.top = sib.object.pos.top + delta_h
                            sib.aabb.minY = sib.aabb.minY + delta_h
                            sib.aabb.maxY = sib.aabb.maxY + delta_h
                            translate_descendants(sib, 0, delta_h)
                        elseif sib == node then
                            seen = true
                        end
                    end
                end
            end

            -- 3. Margin auto horizontal centering for block elements with explicit width
            if el.style.margin_auto and el.style.margin_auto.left and el.style.margin_auto.right and el.width > 0 then
                local parent_el = el.pid and element_ids[el.pid] or nil
                local pwidth = (parent_el and parent_el.width > 0) and parent_el.width or (layout.frame and layout.frame.width or 960)
                local pleft  = parent_el and parent_el.pos.left or (layout.frame and layout.frame.left or 0)
                if pwidth > el.width then
                    local new_left = pleft + (pwidth - el.width) * 0.5
                    local dx = new_left - el.pos.left
                    el.pos.left = new_left
                    node.aabb.minX = new_left
                    node.aabb.maxX = new_left + el.width
                    translate_descendants(node, dx, 0)
                end
            end

            -- 4. CSS Positioning offsets (relative / absolute / fixed)
            local pos_mode = el.style.position or "static"
            local offs = el.style.offsets
            if pos_mode == "relative" and offs then
                local dx, dy = 0, 0
                if offs.left then dx = offs.left elseif offs.right then dx = -offs.right end
                if offs.top  then dy = offs.top  elseif offs.bottom then dy = -offs.bottom end
                if dx ~= 0 or dy ~= 0 then
                    el.pos.left = el.pos.left + dx
                    el.pos.top  = el.pos.top  + dy
                    node.aabb.minX = node.aabb.minX + dx
                    node.aabb.maxX = node.aabb.maxX + dx
                    node.aabb.minY = node.aabb.minY + dy
                    node.aabb.maxY = node.aabb.maxY + dy
                    translate_descendants(node, dx, dy)
                end
            elseif (pos_mode == "absolute" or pos_mode == "fixed") and offs then
                local ref_x = (pos_mode == "fixed") and 0 or (el.pid and element_ids[el.pid] and element_ids[el.pid].pos.left or 0)
                local ref_y = (pos_mode == "fixed") and 0 or (el.pid and element_ids[el.pid] and element_ids[el.pid].pos.top or 0)
                local ref_w = (pos_mode == "fixed" or not el.pid) and (layout.frame and layout.frame.width or 960) or (element_ids[el.pid].width or 960)
                local ref_h = (pos_mode == "fixed" or not el.pid) and (layout.frame and layout.frame.height or 600) or (element_ids[el.pid].height or 600)
                local nx, ny = el.pos.left, el.pos.top
                if offs.left then nx = ref_x + offs.left
                elseif offs.right then nx = ref_x + ref_w - el.width - offs.right end
                if offs.top then ny = ref_y + offs.top
                elseif offs.bottom then ny = ref_y + ref_h - el.height - offs.bottom end
                local dx, dy = nx - el.pos.left, ny - el.pos.top
                el.pos.left, el.pos.top = nx, ny
                node.aabb.minX = nx; node.aabb.maxX = nx + el.width
                node.aabb.minY = ny; node.aabb.maxY = ny + el.height
                translate_descendants(node, dx, dy)
            end
        end

        for _, child in ipairs(node.children or {}) do
            process_node(child)
        end
    end

    process_node(ltree.root)

    -- Compute document max scroll height & ensure body covers full content height
    local max_y = 0
    local body_el = nil
    for _, el in ipairs(elements) do
        if el.etype == "body" then body_el = el end
        local bottom = (el.pos.top or 0) + (el.height or 0)
        if bottom > max_y then max_y = bottom end
    end
    if body_el then
        local fw = (layout.frame and layout.frame.width) or 0
        if fw > (body_el.width or 0) and not (body_el.style and body_el.style.explicit_width) then
            body_el.width = fw
        end
        local body_pb = (body_el.padding and tonumber(body_el.padding.bottom)) or 0
        if max_y + body_pb > (body_el.pos.top or 0) + (body_el.height or 0) then
            body_el.height = (max_y + body_pb) - (body_el.pos.top or 0)
        end
    end
    local view_h = (layout.frame and layout.frame.height) or 600
    scroll_state.max_y = math.max(0, max_y - view_h + 40)
end

--------------------------------------------------------------------------------
-- Render Individual Primitives
--------------------------------------------------------------------------------
local function render_element_box(ele, style)
    if style.box_shadow then
        rapi.draw_box_shadow(ele.pos.left, ele.pos.top, ele.width, ele.height, style.box_shadow, tonumber(style["border-radius"]) or 0)
    end
    if type(style["background-color"]) == "table" then
        rapi.draw_rounded_rect_filled(ele.pos.left, ele.pos.top, ele.width, ele.height, style["background-color"], tonumber(style["border-radius"]) or 0)
    end
    if (style.has_css_border or style.border_color) and ele.border and
       ((ele.border.top or 0) > 0 or (ele.border.right or 0) > 0 or
        (ele.border.bottom or 0) > 0 or (ele.border.left or 0) > 0) then
        rapi.draw_border(ele.pos.left, ele.pos.top, ele.width, ele.height, ele.border, style.border_color)
    end
end

local function rendertext(g, v)
    local text  = v.text
    local style = v.style
    if type(text) ~= "string" then return end
    local ele = getelement(v.eid)
    if not ele then return end
    g.ctx.ctx.setstyle(style)
    rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
    rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
    rapi.set_text_color(style["color"])
    local underline     = bit.band(style.fontstyle or 0, 2) == 2
    local strikethrough = bit.band(style.fontstyle or 0, 4) == 4
    rapi.text(text, ele.width, style["text-align"], underline, strikethrough)
    g.ctx.ctx.unsetstyle()
end

local FOREGROUND_TYPES = {
    text = true, button = true, inputtext = true, check = true,
    hr = true, progress = true, select = true, canvas = true, img = true,
}

local function render_one(g, v)
    local style = v.style or {}
    if style.display == "none" or style.visibility == "hidden" then return end
    local ele = getelement(v.eid)
    if not ele then return end

    local dom_node  = ele.dom_node
    local is_hover  = (dom_node and htmlevents.hover_set[dom_node] == true) or false
    local is_focus  = (dom_node and htmlevents.focus_node == dom_node) or false
    local is_active = (dom_node and htmlevents.active_node == dom_node)
                   or (active_slider and active_slider.ele == ele) or false

    local prev_op = rapi.opacity
    local op = tonumber(style.opacity); if op then rapi.set_opacity(prev_op * op) end

    local clipped = (style.overflow == "hidden" or style.overflow == "scroll" or style.overflow == "auto")
    if clipped then
        rapi.push_clip(ele.pos.left, ele.pos.top, ele.width, ele.height)
    end

    if v.etype == "text" then
        rendertext(g, v)
    elseif v.etype == "button" then
        local btn_active = is_active
        if not btn_active and dom_node and htmlevents.active_node then
            local cur = htmlevents.active_node
            while cur do
                if cur == dom_node then btn_active = true; break end
                cur = cur.parent
            end
        end
        rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        local bg = (type(style["background-color"]) == "table") and style["background-color"] or csscolors.buttoncolor
        if btn_active then
            bg = { r = 148, g = 163, b = 184, a = 255 }
        elseif is_hover and not style["background-color"] then
            bg = { r = 203, g = 213, b = 225, a = 255 }
        end
        local txt_col = (type(style["color"]) == "table") and style["color"] or nil
        rapi.button(v.text or "", ele.width, ele.height, bg, tonumber(style["border-radius"]) or 3, txt_col)
        g.ctx.ctx.unsetstyle()
    elseif v.etype == "inputtext" then
        rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        rapi.input_text(v.text or "", ele.width, ele.height, style.border_color, tonumber(style["border-radius"]) or 3, v.placeholder, is_focus)
        g.ctx.ctx.unsetstyle()
    elseif v.etype == "check" then
        rapi.draw_checkbox(ele.pos.left, ele.pos.top, ele.width, ele.height, v.checked, v.check_type == "radio", is_hover, is_focus)
    elseif v.etype == "hr" then
        rapi.draw_hr(ele.pos.left, ele.pos.top, ele.width, ele.height, style["background-color"] or style.border_color)
    elseif v.etype == "progress" then
        rapi.draw_progress(ele.pos.left, ele.pos.top, ele.width, ele.height, v.ratio, v.kind, is_hover, is_active, is_focus)
    elseif v.etype == "select" then
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        rapi.draw_select(ele.pos.left, ele.pos.top, ele.width, ele.height, v.text, is_hover, is_focus or (open_select and open_select.ele == ele))
        g.ctx.ctx.unsetstyle()
    elseif v.etype == "canvas" then
        render_element_box(ele, style)
        rapi.draw_canvas_cmds(ele.pos.left, ele.pos.top, ele.width, ele.height, v.canvas_cmds)
    elseif v.etype == "img" and style.imgid then
        rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
        rapi.image_add(style.imgid, ele.width, ele.height)
    else
        render_element_box(ele, style)
    end

    if clipped then rapi.pop_clip() end
    rapi.set_opacity(prev_op)
end

local function doraster()
    if #elements == 0 then return end
    run_advanced_layout_pass()

    local paint_list = {}
    for idx, v in ipairs(render) do
        local z = (v.style and tonumber(v.style["z-index"])) or 0
        local layer = FOREGROUND_TYPES[v.etype] and 1 or 0
        tinsert(paint_list, { idx = idx, z = z, layer = layer, eid = v.eid or idx, obj = v })
    end
    table.sort(paint_list, function(a, b)
        if a.z ~= b.z then return a.z < b.z end
        if a.layer ~= b.layer then return a.layer < b.layer end
        if a.eid ~= b.eid then return a.eid < b.eid end
        return a.idx < b.idx
    end)

    for _, entry in ipairs(paint_list) do
        render_one(entry.obj.ctx, entry.obj)
    end

    -- Render active <select> dropdown popup overlay above all page elements
    if open_select and open_select.ele and open_select.node and open_select.node._options then
        local ele = open_select.ele
        local robj = open_select.robj
        local style = (robj and robj.style) or {}
        if robj and robj.ctx and robj.ctx.ctx and robj.ctx.ctx.setstyle then
            robj.ctx.ctx.setstyle(style)
            rapi.set_window_font_scale((style.textsize or 14) / robj.ctx.ctx.fontsize)
        end
        rapi.draw_select_popup(
            ele.pos.left,
            ele.pos.top + ele.height,
            ele.width,
            open_select.item_h,
            open_select.node._options,
            open_select.node._selected_index or 1,
            open_select.hover_idx
        )
        if robj and robj.ctx and robj.ctx.ctx and robj.ctx.ctx.unsetstyle then
            robj.ctx.ctx.unsetstyle()
        end
    end
end

--------------------------------------------------------------------------------
-- Interactive Form Control Helpers (Slider, Checkbox/Radio, Select, Text)
--------------------------------------------------------------------------------
local function is_range_input(node)
    return node and node.label and node.label:lower() == "input"
       and node.xarg and (node.xarg.type or ""):lower() == "range"
end

local function is_disabled_node(node)
    return node and node.xarg and node.xarg.disabled ~= nil
end

local function format_number_clean(val)
    if math.abs(val - math.floor(val + 0.5)) < 1e-6 then
        return tostring(math.floor(val + 0.5))
    end
    return string.format("%.4f", val):gsub("0+$", ""):gsub("%.$", "")
end

local function get_range_params(node)
    local xarg = (node and node.xarg) or {}
    local minv = tonumber(xarg.min) or 0
    local maxv = tonumber(xarg.max) or 100
    if maxv <= minv then maxv = minv + 100 end
    local step_attr = xarg.step
    local step = nil
    if step_attr and tostring(step_attr):lower() == "any" then
        step = nil
    elseif tonumber(step_attr) and tonumber(step_attr) > 0 then
        step = tonumber(step_attr)
    else
        step = 1
    end
    local val = tonumber(xarg.value) or ((minv + maxv) * 0.5)
    return minv, maxv, step, val
end

local function apply_range_value(node, robj, new_val, fire_input)
    local minv, maxv, step, old_val = get_range_params(node)
    if step and step > 0 then
        new_val = minv + math.floor(((new_val - minv) / step) + 0.5) * step
    end
    new_val = math.max(minv, math.min(maxv, new_val))
    local ratio = (maxv > minv) and ((new_val - minv) / (maxv - minv)) or 0
    local str_val = format_number_clean(new_val)
    local changed = (node.xarg.value ~= str_val)
    node.xarg.value = str_val
    if robj then robj.ratio = ratio end
    if changed and fire_input then
        htmlevents.dispatch(node, htmlevents.create_event("input", { bubbles = true }))
    end
    return changed, new_val, ratio
end

local function update_slider_from_doc_x(slider, doc_x, fire_input)
    local ele  = slider.ele
    local node = slider.node
    local robj = slider.robj
    local minv, maxv = get_range_params(node)
    local thumb_d = math.max(16, ele.height or 18)
    local usable_w = math.max(1, (ele.width or 140) - thumb_d)
    local track_start = (ele.pos.left or 0) + thumb_d * 0.5
    local raw_ratio = math.max(0, math.min(1, (doc_x - track_start) / usable_w))
    local target_val = minv + raw_ratio * (maxv - minv)
    return apply_range_value(node, robj, target_val, fire_input)
end

local function select_option_by_index(node, robj, idx, fire_events)
    if not (node and node._options and #node._options > 0) then return false end
    idx = math.max(1, math.min(#node._options, idx))
    local changed = (node._selected_index ~= idx)
    node._selected_index = idx
    for i, opt in ipairs(node._options) do
        opt.selected = (i == idx)
        if opt.node and opt.node.xarg then
            opt.node.xarg.selected = opt.selected and "selected" or nil
        end
    end
    local chosen = node._options[idx]
    node.xarg = node.xarg or {}
    node.xarg.value = chosen.value or chosen.label or ""
    if robj then
        robj.text = chosen.label or chosen.value or ""
        robj.selected_idx = idx
    end
    if changed and fire_events then
        htmlevents.dispatch(node, htmlevents.create_event("input",  { bubbles = true }))
        htmlevents.dispatch(node, htmlevents.create_event("change", { bubbles = true }))
    end
    return changed
end

local function sync_control_render(dom_node)
    if not (dom_node and dom_node.eid) then return end
    local robj = getrenderobj(dom_node.eid)
    if not robj then return end
    local lbl = dom_node.label and dom_node.label:lower() or ""
    if lbl == "input" and dom_node.xarg then
        local itype = (dom_node.xarg.type or "text"):lower()
        if itype == "checkbox" or itype == "radio" then
            robj.checked = (dom_node.xarg.checked ~= nil)
        elseif itype == "range" then
            local minv, maxv, _, val = get_range_params(dom_node)
            robj.ratio = (maxv > minv) and math.max(0, math.min(1, (val - minv) / (maxv - minv))) or 0
        elseif itype == "password" then
            local raw = dom_node.xarg.value or ""
            robj.text = string.rep("*", #raw)
        elseif itype ~= "submit" and itype ~= "reset" and itype ~= "button" then
            robj.text = dom_node.xarg.value or ""
        end
    elseif lbl == "textarea" and dom_node.xarg then
        robj.text = dom_node.xarg.value or ""
    elseif lbl == "select" and dom_node._options then
        local idx = dom_node._selected_index or 1
        local opt = dom_node._options[idx]
        robj.text = (opt and (opt.label or opt.value)) or ""
        robj.selected_idx = idx
    end
end

htmlevents.on_control_sync = sync_control_render

--------------------------------------------------------------------------------
-- Hit Testing & W3C Event Integration
--------------------------------------------------------------------------------
local function screen_to_doc(screen_x, screen_y)
    local wx = (rapi.window and rapi.window.x) or (layout.frame and layout.frame.left) or 0
    local wy = (rapi.window and rapi.window.y) or (layout.frame and layout.frame.top)  or 0
    local sx, sy = rapi.get_scroll()
    return screen_x - wx + sx, screen_y - wy + sy
end

local function is_node_hidden(ele)
    if not ele then return true end
    local st = ele.style
    if st and (st.display == "none" or st.visibility == "hidden" or st["pointer-events"] == "none") then
        return true
    end
    local pid = ele.pid
    while pid do
        local pel = element_ids[pid]
        if pel and pel.style and pel.style.display == "none" then return true end
        pid = pel and pel.pid or nil
    end
    return false
end

local function hit_test_element(screen_x, screen_y)
    if #elements == 0 then return nil, nil end
    if layout_dirty then run_advanced_layout_pass() end
    local doc_x, doc_y = screen_to_doc(screen_x, screen_y)

    local best_ele = nil
    local best_z, best_layer, best_eid = -1e9, -1, -1

    for _, ele in ipairs(elements) do
        if ele.dom_node and not is_node_hidden(ele) then
            local ex = ele.pos.left or 0
            local ey = ele.pos.top  or 0
            local ew = ele.width  or 0
            local eh = ele.height or 0
            local pad = 0
            if is_range_input(ele.dom_node) then
                pad = 4 -- generous hit target around slider thumb
            end
            if ew > 0 and eh > 0 and
               doc_x >= (ex - pad) and doc_x <= (ex + ew + pad) and
               doc_y >= (ey - pad) and doc_y <= (ey + eh + pad) then
                local robj = getrenderobj(ele.id)
                local etype = (robj and robj.etype) or ele.etype
                local z = (ele.style and tonumber(ele.style["z-index"])) or 0
                local layer = FOREGROUND_TYPES[etype] and 1 or 0
                local eid = ele.id or 0
                if (z > best_z) or
                   (z == best_z and layer > best_layer) or
                   (z == best_z and layer == best_layer and eid > best_eid) then
                    best_ele   = ele
                    best_z     = z
                    best_layer = layer
                    best_eid   = eid
                end
            end
        end
    end

    -- Atomic interactive controls (like <button>) own hits on all their inner text/icon children
    if best_ele then
        local cur_pid = best_ele.pid
        while cur_pid do
            local anc = element_ids[cur_pid]
            if not anc then break end
            local albl = anc.dom_node and anc.dom_node.label and anc.dom_node.label:lower() or ""
            if albl == "button" and not is_node_hidden(anc) then
                best_ele = anc
                break
            end
            cur_pid = anc.pid
        end
    end

    return best_ele and best_ele.dom_node or nil, best_ele
end

local function hit_test_dom(screen_x, screen_y)
    local node = hit_test_element(screen_x, screen_y)
    return node
end

local function hit_test_open_select(doc_x, doc_y)
    if not (open_select and open_select.ele and open_select.node and open_select.node._options) then
        return nil
    end
    local ele = open_select.ele
    local opts = open_select.node._options
    local px = ele.pos.left or 0
    local py = (ele.pos.top or 0) + (ele.height or 24)
    local pw = ele.width or 180
    local ph = #opts * open_select.item_h
    if doc_x >= px and doc_x <= (px + pw) and doc_y >= py and doc_y <= (py + ph) then
        local idx = math.floor((doc_y - py) / open_select.item_h) + 1
        return math.max(1, math.min(#opts, idx))
    end
    return nil
end

local function handle_mouse_move_xy(screen_x, screen_y)
    local doc_x, doc_y = screen_to_doc(screen_x, screen_y)
    if active_slider then
        update_slider_from_doc_x(active_slider, doc_x, true)
        htmlevents.dispatch(active_slider.node, htmlevents.create_event("mousemove", {
            bubbles = true, clientX = screen_x, clientY = screen_y
        }))
        return
    end
    if open_select then
        open_select.hover_idx = hit_test_open_select(doc_x, doc_y)
    end
    local target = hit_test_dom(screen_x, screen_y)
    htmlevents.update_hover(target, screen_x, screen_y)
end

local function handle_mouse_down_xy(screen_x, screen_y, btn)
    local doc_x, doc_y = screen_to_doc(screen_x, screen_y)

    -- 1. If a <select> dropdown popup is open, check popup option hit first
    if open_select then
        local opt_idx = hit_test_open_select(doc_x, doc_y)
        local prev_select_node = open_select.node
        local prev_select_robj = open_select.robj
        open_select = nil
        if opt_idx then
            select_option_by_index(prev_select_node, prev_select_robj, opt_idx, true)
            return
        end
        local clicked_node = hit_test_dom(screen_x, screen_y)
        if clicked_node == prev_select_node then
            return -- toggled closed
        end
    end

    local target, ele = hit_test_element(screen_x, screen_y)

    -- 2. Range slider pointer capture: immediately move thumb & capture drag
    if target and ele and is_range_input(target) and not is_disabled_node(target) and (btn == 0) then
        local robj = getrenderobj(ele.id)
        local _, _, _, start_val = get_range_params(target)
        active_slider = {
            node      = target,
            ele       = ele,
            robj      = robj,
            start_val = start_val,
        }
        htmlevents.handle_mousedown(target, screen_x, screen_y, btn)
        update_slider_from_doc_x(active_slider, doc_x, true)
        return
    end

    -- 3. <select> dropdown toggle open
    if target and ele and target.label and target.label:lower() == "select" and not is_disabled_node(target) and (btn == 0) then
        htmlevents.handle_mousedown(target, screen_x, screen_y, btn)
        if target._options and #target._options > 0 then
            open_select = {
                node      = target,
                ele       = ele,
                robj      = getrenderobj(ele.id),
                item_h    = 24,
                hover_idx = target._selected_index or 1,
            }
        end
        return
    end

    htmlevents.handle_mousedown(target, screen_x, screen_y, btn)
end

local function handle_mouse_up_xy(screen_x, screen_y, btn)
    if active_slider then
        local slider = active_slider
        active_slider = nil
        local doc_x = screen_to_doc(screen_x, screen_y)
        local _, final_val = update_slider_from_doc_x(slider, doc_x, false)
        htmlevents.active_node = nil
        htmlevents.dispatch(slider.node, htmlevents.create_event("mouseup", {
            bubbles = true, clientX = screen_x, clientY = screen_y, button = btn
        }))
        if math.abs((final_val or 0) - (slider.start_val or 0)) > 1e-6 then
            htmlevents.dispatch(slider.node, htmlevents.create_event("change", { bubbles = true }))
        end
        return
    end
    local target = hit_test_dom(screen_x, screen_y)
    htmlevents.handle_mouseup(target, screen_x, screen_y, btn)
end

local function handle_scroll_delta(dx, dy)
    if layout_dirty then run_advanced_layout_pass() end
    scroll_state.y = math.max(0, math.min(scroll_state.max_y, scroll_state.y - (dy or 0) * 36))
    scroll_state.x = math.max(0, scroll_state.x - (dx or 0) * 36)
    rapi.set_scroll(scroll_state.x, scroll_state.y)
end

local function handle_key_char_code(char_code)
    local focused = htmlevents.focus_node
    if not (focused and focused.xarg and not is_disabled_node(focused)) then return end
    if focused.xarg.readonly ~= nil then return end
    local lbl = focused.label and focused.label:lower() or ""
    if lbl ~= "input" and lbl ~= "textarea" then return end
    local itype = (lbl == "textarea") and "textarea" or (focused.xarg.type or "text"):lower()
    if itype == "checkbox" or itype == "radio" or itype == "range" or itype == "submit" or itype == "reset" or itype == "button" then
        return
    end
    local code = tonumber(char_code) or 0
    if code < 32 or code == 127 then return end
    local cur_val = focused.xarg.value or ""
    local maxlen = tonumber(focused.xarg.maxlength)
    if maxlen and #cur_val >= maxlen then return end
    local ch = string.char(code)
    focused.xarg.value = cur_val .. ch
    sync_control_render(focused)
    htmlevents.dispatch(focused, htmlevents.create_event("input", { bubbles = true, charCode = code }))
end

local function handle_key_down_code(key_code, modifiers)
    local kc = tonumber(key_code) or 0
    -- Escape closes open dropdown or blurs focus
    if kc == 256 then
        if open_select then
            open_select = nil
        else
            htmlevents.set_focus(nil)
        end
        return
    end

    local focused = htmlevents.focus_node
    if not (focused and not is_disabled_node(focused)) then return end
    local lbl = focused.label and focused.label:lower() or ""

    if lbl == "input" and focused.xarg then
        local itype = (focused.xarg.type or "text"):lower()
        if itype == "range" then
            local minv, maxv, step, cur_val = get_range_params(focused)
            local delta = step or ((maxv - minv) / 20)
            local robj = focused.eid and getrenderobj(focused.eid) or nil
            local next_val = nil
            if kc == 263 or kc == 264 then next_val = cur_val - delta      -- Left / Down
            elseif kc == 262 or kc == 265 then next_val = cur_val + delta  -- Right / Up
            elseif kc == 268 then next_val = minv                          -- Home
            elseif kc == 269 then next_val = maxv                          -- End
            end
            if next_val ~= nil then
                local changed = apply_range_value(focused, robj, next_val, true)
                if changed then
                    htmlevents.dispatch(focused, htmlevents.create_event("change", { bubbles = true }))
                end
            end
            return
        elseif itype == "checkbox" or itype == "radio" then
            if kc == 32 then -- Space
                htmlevents.dispatch(focused, htmlevents.create_event("click", { bubbles = true }))
            end
            return
        else
            if kc == 259 and focused.xarg.readonly == nil then -- Backspace
                local cur = focused.xarg.value or ""
                if #cur > 0 then
                    focused.xarg.value = cur:sub(1, #cur - 1)
                    sync_control_render(focused)
                    htmlevents.dispatch(focused, htmlevents.create_event("input", { bubbles = true, keyCode = kc }))
                end
            elseif kc == 257 then -- Enter submits enclosing form
                local p = focused.parent
                while p and (not p.label or p.label:lower() ~= "form") do p = p.parent end
                if p then
                    local sev = htmlevents.create_event("submit", { bubbles = true })
                    if htmlevents.dispatch(p, sev) and htmlevents.on_submit then
                        htmlevents.on_submit(p)
                    end
                end
            end
            return
        end
    elseif lbl == "textarea" and focused.xarg and focused.xarg.readonly == nil then
        if kc == 259 then -- Backspace
            local cur = focused.xarg.value or ""
            if #cur > 0 then
                focused.xarg.value = cur:sub(1, #cur - 1)
                sync_control_render(focused)
                htmlevents.dispatch(focused, htmlevents.create_event("input", { bubbles = true, keyCode = kc }))
            end
        elseif kc == 257 then -- Enter newline
            focused.xarg.value = (focused.xarg.value or "") .. "\n"
            sync_control_render(focused)
            htmlevents.dispatch(focused, htmlevents.create_event("input", { bubbles = true, keyCode = kc }))
        end
        return
    elseif lbl == "select" and focused._options then
        local robj = focused.eid and getrenderobj(focused.eid) or nil
        local idx = focused._selected_index or 1
        if kc == 264 then -- Down
            select_option_by_index(focused, robj, idx + 1, true)
        elseif kc == 265 then -- Up
            select_option_by_index(focused, robj, idx - 1, true)
        end
        return
    end
end

local function on_mouse_move(ev)
    handle_mouse_move_xy(ev.pos.x, ev.pos.y)
end

local function on_mouse_down(ev)
    local btn = (ev.buttons[0].pressed == 1) and 0 or ((ev.buttons[2].pressed == 1) and 2 or 1)
    handle_mouse_down_xy(ev.pos.x, ev.pos.y, btn)
end

local function on_mouse_up(ev)
    local btn = (ev.buttons[0].released == 1) and 0 or ((ev.buttons[2].released == 1) and 2 or 1)
    handle_mouse_up_xy(ev.pos.x, ev.pos.y, btn)
end

local function on_mouse_scroll(ev)
    handle_scroll_delta(ev.scroll.x, ev.scroll.y)
end

local function on_key_char(ev)
    handle_key_char_code(ev.key)
end

local function on_key_down(ev)
    handle_key_down_code(ev.key, ev.modifiers)
end

local function init(frame, cursor)
    layout = { frame = frame, cursor = cursor }
    rapi.window.x = frame.left
    rapi.window.y = frame.top

    events.clear_responders()
    if sg then
        events.add_responder(sg.SAPP_EVENTTYPE_MOUSE_MOVE,   on_mouse_move)
        events.add_responder(sg.SAPP_EVENTTYPE_MOUSE_DOWN,   on_mouse_down)
        events.add_responder(sg.SAPP_EVENTTYPE_MOUSE_UP,     on_mouse_up)
        events.add_responder(sg.SAPP_EVENTTYPE_MOUSE_SCROLL, on_mouse_scroll)
        events.add_responder(sg.SAPP_EVENTTYPE_CHAR,         on_key_char)
        events.add_responder(sg.SAPP_EVENTTYPE_KEY_DOWN,     on_key_down)
    end
end

local function drawall()
    doraster()
end

--------------------------------------------------------------------------------
-- Element & Render Object Registration
--------------------------------------------------------------------------------
local function addaabbnode(element, style)
    local zindex = tonumber(style["z-index"]) or 1
    local left   = element.pos.left
    local top    = element.pos.top
    local right  = left + (element.width or 0)
    local bottom = top  + (element.height or 0)
    local newaabb = ltreelib.createAABB(left, top, right, bottom)
    local node    = ltreelib.createNode(newaabb, element, zindex)
    local parent  = element_nodes[element.pid]
    if style and style.display == "none" then
        if not ltree.root then
            ltree.root = node
        else
            local p = parent or ltree.root
            node.parent = p
            tinsert(p.children, node)
        end
    else
        ltreelib.add(ltree, node, parent)
        if (element.width or 0) > 0 or (element.height or 0) > 0 then
            ltreelib.update(node, node.aabb)
        end
    end
    element_nodes[element.id] = node
end

local function addelement(g, style, attribs, dom_node)
    layout_dirty = true
    local element = {}
    element.ctx        = g
    element.dom_node   = dom_node
    element.style      = style
    element.etype      = style.etype
    element.display    = style.display
    element.background = { color = style["background-color"] or "#aaaaaa" }
    local sm = (type(style.margin) == "table") and style.margin or {}
    local sp = (type(style.padding) == "table") and style.padding or {}
    local sb = (type(style.border) == "table") and style.border or {}
    element.margin     = { top = tonumber(sm.top) or 0, bottom = tonumber(sm.bottom) or 0, left = tonumber(sm.left) or 0, right = tonumber(sm.right) or 0 }
    element.padding    = { top = tonumber(sp.top) or 0, bottom = tonumber(sp.bottom) or 0, left = tonumber(sp.left) or 0, right = tonumber(sp.right) or 0 }
    element.border     = { top = tonumber(sb.top) or 0, bottom = tonumber(sb.bottom) or 0, left = tonumber(sb.left) or 0, right = tonumber(sb.right) or 0 }
    element.pos        = { top = g.cursor.top, left = g.cursor.left }
    element.width      = tonumber(style.width) or 0
    element.height     = tonumber(style.height) or 0
    element.id         = #elements + 1
    element.pid        = getparent(style)
    if attribs then
        element.attr = deepcopy(attribs)
        if attribs.width  and tonumber(attribs.width)  and tonumber(attribs.width)  > element.width  then element.width  = tonumber(attribs.width)  end
        if attribs.height and tonumber(attribs.height) and tonumber(attribs.height) > element.height then element.height = tonumber(attribs.height) end
    end
    addaabbnode(element, style)
    style.elementid = element.id
    tinsert(elements, element)
    element_ids[element.id] = element
    return element
end

local function push_render(g, style, extra)
    local renderobj = {
        ctx    = g,
        etype  = extra.etype or style.etype,
        eid    = style.elementid,
        style  = deepcopy(style),
        cursor = { top = g.cursor.top, left = g.cursor.left },
        frame  = { top = g.frame.top, left = g.frame.left },
    }
    for k, v in pairs(extra) do renderobj[k] = v end
    tinsert(render, renderobj)
    render_lookup[renderobj.eid] = #render
    return renderobj
end

local function addtextobject(g, style, text)
    return push_render(g, style, { etype = "text", text = text })
end

local function addbuttonobject(g, style, attribs)
    local txt = (style.etype == "input" and attribs and attribs.value) or nil
    return push_render(g, style, { etype = "button", text = txt })
end

local function addinputtextobject(g, style, attribs)
    attribs = attribs or {}
    return push_render(g, style, {
        etype       = "inputtext",
        text        = attribs.value or "",
        placeholder = attribs.placeholder or "",
        multiline   = attribs.multiline or false,
    })
end

local function addcheckobject(g, style, check_type, checked)
    return push_render(g, style, { etype = "check", check_type = check_type, checked = checked })
end

local function addhrobject(g, style, xml)
    return push_render(g, style, { etype = "hr" })
end

local function addprogressobject(g, style, ratio, kind)
    return push_render(g, style, { etype = "progress", ratio = ratio, kind = kind })
end

local function addselectobject(g, style, label_text, options, selected_idx)
    return push_render(g, style, {
        etype        = "select",
        text         = label_text,
        options      = options,
        selected_idx = selected_idx or 1,
    })
end

local function addcanvasobject(g, style, cmds)
    return push_render(g, style, { etype = "canvas", canvas_cmds = cmds or {} })
end

local function addimageobject(g, style)
    return push_render(g, style, { etype = "img" })
end

local function addbackground(g, style, xml)
    local robj = render[render_lookup[style.elementid]]
    if robj then
        robj.bgcolor = style["background-color"]
        robj.style   = deepcopy(style)
    else
        push_render(g, style, { bgcolor = style["background-color"] })
    end
end

local function set_scroll(sx, sy)
    scroll_state.x = math.max(0, sx or 0)
    scroll_state.y = math.max(0, math.min(scroll_state.max_y, sy or 0))
    rapi.set_scroll(scroll_state.x, scroll_state.y)
end

local function get_scroll()
    return scroll_state.x, scroll_state.y
end

local function ltreeprint() ltreelib.print(ltree) end

return {
    init               = init,
    drawall            = drawall,
    reset              = reset,
    getrenderobj       = getrenderobj,
    addelement         = addelement,
    getelement         = getelement,
    getelementdim      = getelementdim,
    updateelement      = updateelement,
    updatetext         = updatetext,
    addtextobject      = addtextobject,
    addbuttonobject    = addbuttonobject,
    addinputtextobject = addinputtextobject,
    addcheckobject     = addcheckobject,
    addhrobject        = addhrobject,
    addprogressobject  = addprogressobject,
    addselectobject    = addselectobject,
    addcanvasobject    = addcanvasobject,
    addimageobject     = addimageobject,
    addbackground      = addbackground,
    set_scroll         = set_scroll,
    get_scroll         = get_scroll,
    ltreeprint         = ltreeprint,
    getgeom            = getgeometry,
    getparent          = getparent,
    hit_test_dom       = hit_test_dom,
    sync_control_render = sync_control_render,
    dispatch_mouse_move = handle_mouse_move_xy,
    dispatch_mouse_down = handle_mouse_down_xy,
    dispatch_mouse_up   = handle_mouse_up_xy,
    dispatch_scroll     = handle_scroll_delta,
    dispatch_key_char   = handle_key_char_code,
    dispatch_key_down   = handle_key_down_code,
}
