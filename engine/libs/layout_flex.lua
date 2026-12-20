--------------------------------------------------------------------------------
-- CSS Flexible Box Layout Module Level 1 Solver for luajit-html-engine
-- Supports: flex-direction (row, row-reverse, column, column-reverse),
--           flex-wrap (nowrap, wrap, wrap-reverse), order,
--           flex-grow, flex-shrink, flex-basis, gap / row-gap / column-gap,
--           justify-content (flex-start, flex-end, center, space-between,
--                            space-around, space-evenly),
--           align-items & align-self (stretch, flex-start, flex-end, center).
--------------------------------------------------------------------------------
local M = {}

local function get_margin(el, side)
    if el and el.margin and el.margin[side] then
        return tonumber(el.margin[side]) or 0
    end
    return 0
end

local function is_horizontal(direction)
    return direction == "row" or direction == "row-reverse"
end

--------------------------------------------------------------------------------
-- Pure math flex container solver (can run both inside htmllayout & unit tests)
-- container: { x, y, width, height, padding={top,right,bottom,left}, border={...}, flex_cfg={...} }
-- items: list of { id, width, height, margin={...}, flex_cfg={grow,shrink,basis,align_self,order}, min_w, max_w, min_h, max_h }
-- Returns: positioned_items = { [i] = { id, x, y, width, height } }, content_width, content_height
--------------------------------------------------------------------------------
function M.solve(container, items)
    local cfg = container.flex_cfg or {}
    local direction       = cfg.direction or "row"
    local wrap            = cfg.wrap or "nowrap"
    local justify         = cfg.justify_content or "flex-start"
    local align_items     = cfg.align_items or "stretch"
    local row_gap         = cfg.row_gap or 0
    local col_gap         = cfg.column_gap or 0

    local horiz           = is_horizontal(direction)
    local reverse_main    = (direction == "row-reverse" or direction == "column-reverse")
    local main_gap        = horiz and col_gap or row_gap
    local cross_gap       = horiz and row_gap or col_gap

    local pad = container.padding or { top = 0, right = 0, bottom = 0, left = 0 }
    local brd = container.border  or { top = 0, right = 0, bottom = 0, left = 0 }

    local inner_x = (container.x or 0) + (pad.left or 0) + (brd.left or 0)
    local inner_y = (container.y or 0) + (pad.top or 0)  + (brd.top or 0)
    local avail_w = math.max(0, (container.width or 0) - (pad.left or 0) - (pad.right or 0) - (brd.left or 0) - (brd.right or 0))
    local avail_h = math.max(0, (container.height or 0) - (pad.top or 0) - (pad.bottom or 0) - (brd.top or 0) - (brd.bottom or 0))
    local main_avail  = horiz and avail_w or avail_h
    local cross_avail = horiz and avail_h or avail_w

    -- 1. Build ordered copy respecting CSS `order` (stable sort)
    local ordered = {}
    for idx, it in ipairs(items or {}) do
        local icfg = it.flex_cfg or {}
        table.insert(ordered, {
            orig_idx = idx,
            item     = it,
            order    = icfg.order or 0,
            grow     = icfg.grow or 0,
            shrink   = (icfg.shrink ~= nil) and icfg.shrink or 1,
            basis    = icfg.basis or "auto",
            align_self = icfg.align_self or "auto",
        })
    end
    table.sort(ordered, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.orig_idx < b.orig_idx
    end)

    -- 2. Compute hypothetical main & cross base sizes
    for _, entry in ipairs(ordered) do
        local it = entry.item
        local base_main
        if type(entry.basis) == "number" then
            base_main = entry.basis
        else
            base_main = horiz and (it.width or 0) or (it.height or 0)
        end
        local base_cross = horiz and (it.height or 0) or (it.width or 0)
        local m_main_start  = horiz and get_margin(it, "left") or get_margin(it, "top")
        local m_main_end    = horiz and get_margin(it, "right") or get_margin(it, "bottom")
        local m_cross_start = horiz and get_margin(it, "top") or get_margin(it, "left")
        local m_cross_end   = horiz and get_margin(it, "bottom") or get_margin(it, "right")

        entry.base_main     = base_main
        entry.main_size     = base_main
        entry.cross_size    = base_cross
        entry.m_main_start  = m_main_start
        entry.m_main_end    = m_main_end
        entry.m_cross_start = m_cross_start
        entry.m_cross_end   = m_cross_end
        entry.outer_main    = base_main + m_main_start + m_main_end
    end

    -- 3. Collect items into flex lines
    local lines = {}
    local cur_line = {}
    local cur_used = 0
    for _, entry in ipairs(ordered) do
        local add_gap = (#cur_line > 0) and main_gap or 0
        if wrap ~= "nowrap" and #cur_line > 0 and main_avail > 0 and (cur_used + add_gap + entry.outer_main > main_avail) then
            table.insert(lines, cur_line)
            cur_line = { entry }
            cur_used = entry.outer_main
        else
            table.insert(cur_line, entry)
            cur_used = cur_used + add_gap + entry.outer_main
        end
    end
    if #cur_line > 0 then table.insert(lines, cur_line) end

    if wrap == "wrap-reverse" then
        local rev = {}
        for i = #lines, 1, -1 do table.insert(rev, lines[i]) end
        lines = rev
    end

    -- 4. Resolve flexible lengths & positions per line
    local positioned = {}
    local cross_cursor = 0
    local max_main_used = 0

    for line_idx, line in ipairs(lines) do
        local count = #line
        local total_gaps = (count > 1) and (main_gap * (count - 1)) or 0
        local used_main = total_gaps
        local total_grow = 0
        local total_shrink_scaled = 0

        for _, e in ipairs(line) do
            used_main = used_main + e.outer_main
            total_grow = total_grow + e.grow
            total_shrink_scaled = total_shrink_scaled + (e.shrink * math.max(1, e.base_main))
        end

        local free_space = (main_avail > 0) and (main_avail - used_main) or 0

        if free_space > 0 and total_grow > 0 then
            for _, e in ipairs(line) do
                if e.grow > 0 then
                    e.main_size = e.base_main + (free_space * (e.grow / total_grow))
                end
            end
            free_space = 0
        elseif free_space < 0 and total_shrink_scaled > 0 then
            local deficit = -free_space
            for _, e in ipairs(line) do
                if e.shrink > 0 then
                    local weight = (e.shrink * math.max(1, e.base_main)) / total_shrink_scaled
                    e.main_size = math.max(0, e.base_main - deficit * weight)
                end
            end
            free_space = 0
        end

        -- Determine line cross size
        local line_cross = 0
        for _, e in ipairs(line) do
            local outer_c = e.cross_size + e.m_cross_start + e.m_cross_end
            if outer_c > line_cross then line_cross = outer_c end
        end
        if #lines == 1 and cross_avail > line_cross then
            line_cross = cross_avail
        end

        -- Recompute actual remaining free space for justify-content
        local final_used = total_gaps
        for _, e in ipairs(line) do
            final_used = final_used + e.main_size + e.m_main_start + e.m_main_end
        end
        local rem = math.max(0, main_avail - final_used)
        if final_used > max_main_used then max_main_used = final_used end

        local start_offset = 0
        local extra_between = 0
        if justify == "flex-end" or justify == "end" then
            start_offset = rem
        elseif justify == "center" then
            start_offset = rem * 0.5
        elseif justify == "space-between" and count > 1 then
            extra_between = rem / (count - 1)
        elseif justify == "space-around" and count > 0 then
            extra_between = rem / count
            start_offset = extra_between * 0.5
        elseif justify == "space-evenly" and count > 0 then
            extra_between = rem / (count + 1)
            start_offset = extra_between
        end

        local iter_line = line
        if reverse_main then
            iter_line = {}
            for i = count, 1, -1 do table.insert(iter_line, line[i]) end
        end

        local main_cursor = start_offset
        for idx_in_line, e in ipairs(iter_line) do
            local align = (e.align_self ~= "auto") and e.align_self or align_items
            local cross_size = e.cross_size
            local cross_offset = e.m_cross_start

            if align == "stretch" and cross_size < (line_cross - e.m_cross_start - e.m_cross_end) then
                -- Stretch only if item has no explicit cross dimension
                local has_explicit = horiz and e.item.explicit_height or (not horiz and e.item.explicit_width)
                if not has_explicit then
                    cross_size = math.max(0, line_cross - e.m_cross_start - e.m_cross_end)
                end
            elseif align == "center" then
                cross_offset = (line_cross - cross_size) * 0.5
            elseif align == "flex-end" or align == "end" then
                cross_offset = line_cross - cross_size - e.m_cross_end
            end

            main_cursor = main_cursor + e.m_main_start
            local px, py, pw, ph
            if horiz then
                px = inner_x + main_cursor
                py = inner_y + cross_cursor + cross_offset
                pw = e.main_size
                ph = cross_size
            else
                px = inner_x + cross_cursor + cross_offset
                py = inner_y + main_cursor
                pw = cross_size
                ph = e.main_size
            end

            positioned[e.orig_idx] = {
                id     = e.item.id,
                x      = px,
                y      = py,
                width  = pw,
                height = ph,
            }

            main_cursor = main_cursor + e.main_size + e.m_main_end
            if idx_in_line < count then
                main_cursor = main_cursor + main_gap + extra_between
            end
        end

        cross_cursor = cross_cursor + line_cross
        if line_idx < #lines then
            cross_cursor = cross_cursor + cross_gap
        end
    end

    local total_w = horiz and max_main_used or cross_cursor
    local total_h = horiz and cross_cursor or max_main_used
    return positioned, total_w, total_h
end

return M
