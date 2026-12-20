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
    if force_update then ltreelib.update(node, node.aabb) end
end

local function updatetext(eid, element)
    local node = element_nodes[eid]
    if not node then return end
    node.aabb.minX = element.pos.left
    node.aabb.minY = element.pos.top
    node.aabb.maxX = element.pos.left + (element.width or 0)
    node.aabb.maxY = element.pos.top  + (element.height or 0)
    ltreelib.update(node, node.aabb, 2)
end

--------------------------------------------------------------------------------
-- One-Shot Advanced Layout Pass: Flexbox, CSS Grid, margin:auto & Positioning
--------------------------------------------------------------------------------
local function resolve_available_width(el)
    if el.style and el.style.explicit_width and el.width and el.width > 0 then
        return el.width
    end
    local parent_el = el.pid and element_ids[el.pid] or nil
    local frame_w   = (layout.frame and layout.frame.width and layout.frame.width > 0) and layout.frame.width or 960
    local avail     = frame_w
    if parent_el and parent_el.style and parent_el.style.explicit_width and parent_el.width > 0 then
        avail = parent_el.width - (parent_el.padding and ((parent_el.padding.left or 0) + (parent_el.padding.right or 0)) or 0)
    end
    local ml = (el.margin and el.margin.left) or 0
    local mr = (el.margin and el.margin.right) or 0
    return math.max(el.width or 0, avail - ml - mr)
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
                    end
                end
                local pad_l = (el.padding and el.padding.left) or 0
                local pad_r = (el.padding and el.padding.right) or 0
                local pad_t = (el.padding and el.padding.top) or 0
                local pad_b = (el.padding and el.padding.bottom) or 0
                local old_bottom = el.pos.top + (el.height or 0)
                el.width  = math.max(container_w, cw + pad_l + pad_r)
                el.height = math.max(el.style.explicit_height and el.height or 0, ch + pad_t + pad_b)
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
                    end
                end
                local pad_l = (el.padding and el.padding.left) or 0
                local pad_r = (el.padding and el.padding.right) or 0
                local pad_t = (el.padding and el.padding.top) or 0
                local pad_b = (el.padding and el.padding.bottom) or 0
                el.width  = math.max(container_w, cw + pad_l + pad_r)
                el.height = math.max(el.style.explicit_height and el.height or 0, ch + pad_t + pad_b)
                node.aabb.minX = el.pos.left
                node.aabb.minY = el.pos.top
                node.aabb.maxX = el.pos.left + el.width
                node.aabb.maxY = el.pos.top  + el.height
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
        if max_y > (body_el.pos.top or 0) + (body_el.height or 0) then
            body_el.height = max_y - (body_el.pos.top or 0)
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
        rapi.draw_box_shadow(ele.pos.left, ele.pos.top, ele.width, ele.height, style.box_shadow, style["border-radius"] or 0)
    end
    if style["background-color"] then
        rapi.draw_rounded_rect_filled(ele.pos.left, ele.pos.top, ele.width, ele.height, style["background-color"], style["border-radius"] or 0)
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

    local prev_op = rapi.opacity
    if style.opacity then rapi.set_opacity(prev_op * style.opacity) end

    local clipped = (style.overflow == "hidden" or style.overflow == "scroll" or style.overflow == "auto")
    if clipped then
        rapi.push_clip(ele.pos.left, ele.pos.top, ele.width, ele.height)
    end

    if v.etype == "text" then
        rendertext(g, v)
    elseif v.etype == "button" then
        rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        rapi.button(v.text or "", ele.width, ele.height, style["background-color"] or csscolors.buttoncolor, style["border-radius"] or 3)
        g.ctx.ctx.unsetstyle()
    elseif v.etype == "inputtext" then
        rapi.set_cursor_pos(ele.pos.left, ele.pos.top)
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        rapi.input_text(v.text or "", ele.width, ele.height, style.border_color, style["border-radius"] or 3, v.placeholder)
        g.ctx.ctx.unsetstyle()
    elseif v.etype == "check" then
        rapi.draw_checkbox(ele.pos.left, ele.pos.top, ele.width, ele.height, v.checked, v.check_type == "radio")
    elseif v.etype == "hr" then
        rapi.draw_hr(ele.pos.left, ele.pos.top, ele.width, ele.height, style["background-color"] or style.border_color)
    elseif v.etype == "progress" then
        rapi.draw_progress(ele.pos.left, ele.pos.top, ele.width, ele.height, v.ratio, v.kind)
    elseif v.etype == "select" then
        g.ctx.ctx.setstyle(style)
        rapi.set_window_font_scale((style.textsize or 14) / g.ctx.ctx.fontsize)
        rapi.draw_select(ele.pos.left, ele.pos.top, ele.width, ele.height, v.text)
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

    -- Painter's Algorithm: sort by (z-index asc, layer asc [0=containers, 1=foreground], eid asc)
    -- Because eid is assigned in strict DOM pre-order, ancestors (e.g. body) always
    -- paint BEFORE descendants and foreground widgets/text/images.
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
end

--------------------------------------------------------------------------------
-- Hit Testing & W3C Event Integration
--------------------------------------------------------------------------------
local function hit_test_dom(screen_x, screen_y)
    if not layout.frame then return nil end
    local sx, sy = rapi.get_scroll()
    local doc_x = screen_x - (layout.frame.left or 0) + sx
    local doc_y = screen_y - (layout.frame.top  or 0) + sy
    local hits = ltreelib.query_point(ltree, doc_x, doc_y)
    if not hits or #hits == 0 then return nil end
    local top_node = hits[#hits]
    return top_node and top_node.object and top_node.object.dom_node or nil
end

local function on_mouse_move(ev)
    local target = hit_test_dom(ev.pos.x, ev.pos.y)
    htmlevents.update_hover(target, ev.pos.x, ev.pos.y)
end

local function on_mouse_down(ev)
    local target = hit_test_dom(ev.pos.x, ev.pos.y)
    local btn = (ev.buttons[0].pressed == 1) and 0 or ((ev.buttons[2].pressed == 1) and 2 or 1)
    htmlevents.handle_mousedown(target, ev.pos.x, ev.pos.y, btn)
end

local function on_mouse_up(ev)
    local target = hit_test_dom(ev.pos.x, ev.pos.y)
    local btn = (ev.buttons[0].released == 1) and 0 or ((ev.buttons[2].released == 1) and 2 or 1)
    htmlevents.handle_mouseup(target, ev.pos.x, ev.pos.y, btn)
end

local function on_mouse_scroll(ev)
    scroll_state.y = math.max(0, math.min(scroll_state.max_y, scroll_state.y - (ev.scroll.y or 0) * 36))
    scroll_state.x = math.max(0, scroll_state.x - (ev.scroll.x or 0) * 36)
    rapi.set_scroll(scroll_state.x, scroll_state.y)
end

local function on_key_char(ev)
    local focused = htmlevents.focus_node
    if focused and focused.xarg and (focused.label == "input" or focused.label == "textarea") then
        local ch = string.char(ev.key or 0)
        focused.xarg.value = (focused.xarg.value or "") .. ch
        local robj = focused.eid and getrenderobj(focused.eid) or nil
        if robj then robj.text = focused.xarg.value end
        htmlevents.dispatch(focused, htmlevents.create_event("input", { bubbles = true, charCode = ev.key }))
    end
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
    ltreelib.add(ltree, node, parent)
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
    element.margin     = { top = style.margin.top or 0, bottom = style.margin.bottom or 0, left = style.margin.left or 0, right = style.margin.right or 0 }
    element.padding    = { top = style.padding.top or 0, bottom = style.padding.bottom or 0, left = style.padding.left or 0, right = style.padding.right or 0 }
    element.border     = { top = style.border.top or 0, bottom = style.border.bottom or 0, left = style.border.left or 0, right = style.border.right or 0 }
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

local function addselectobject(g, style, label_text)
    return push_render(g, style, { etype = "select", text = label_text })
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
}
