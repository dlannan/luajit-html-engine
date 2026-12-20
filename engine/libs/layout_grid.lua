--------------------------------------------------------------------------------
-- CSS Grid Layout Module Level 1 Solver for luajit-html-engine
-- Supports: grid-template-columns, grid-template-rows, repeat(N, track),
--           minmax(min, max), fr / px / % / auto track sizing,
--           gap / row-gap / column-gap, grid-column & grid-row spans.
--------------------------------------------------------------------------------
local cssunits = require("engine.libs.styles.cssunits")

local M = {}

--------------------------------------------------------------------------------
-- Expand repeat(N, expr) and tokenize track definitions
--------------------------------------------------------------------------------
function M.parse_tracks(template_str)
    if type(template_str) ~= "string" or template_str:match("^%s*$") then
        return {}
    end

    -- Expand repeat(N, inner)
    local expanded = template_str:gsub("repeat%((%d+)%s*,%s*([^%)]+)%)", function(count, body)
        local n = tonumber(count) or 1
        local reps = {}
        for _ = 1, n do table.insert(reps, body) end
        return table.concat(reps, " ")
    end)

    local tokens = cssunits.split_values(expanded)
    local tracks = {}
    for _, tok in ipairs(tokens) do
        local low = tok:lower()
        local mm_min, mm_max = low:match("^minmax%(([^,]+),([^%)]+)%)$")
        if mm_min and mm_max then
            table.insert(tracks, { kind = "minmax", min = mm_min:match("^%s*(.-)%s*$"), max = mm_max:match("^%s*(.-)%s*$") })
        elseif low:match("fr$") then
            table.insert(tracks, { kind = "fr", value = tonumber(low:match("^(%d*%.?%d+)fr$")) or 1 })
        elseif low == "auto" then
            table.insert(tracks, { kind = "auto", value = 0 })
        else
            table.insert(tracks, { kind = "length", raw = tok })
        end
    end
    return tracks
end

--------------------------------------------------------------------------------
-- Parse grid-column / grid-row placement: "1 / 3", "span 2", "2 / span 2", "2"
--------------------------------------------------------------------------------
local function parse_placement(spec)
    if type(spec) ~= "string" then return nil, 1 end
    local s = spec:match("^%s*(.-)%s*$"):lower()
    local sp = s:match("^span%s+(%d+)$")
    if sp then return nil, math.max(1, tonumber(sp) or 1) end

    local a, b = s:match("^(%d+)%s*/%s*(.+)$")
    if a and b then
        local start_idx = tonumber(a)
        local b_span = b:match("^span%s+(%d+)$")
        if b_span then
            return start_idx, math.max(1, tonumber(b_span) or 1)
        end
        local end_idx = tonumber(b)
        if end_idx and end_idx > start_idx then
            return start_idx, end_idx - start_idx
        end
        return start_idx, 1
    end
    local single = tonumber(s)
    if single then return single, 1 end
    return nil, 1
end

--------------------------------------------------------------------------------
-- Resolve track pixel sizes given available length & gap
--------------------------------------------------------------------------------
local function resolve_track_sizes(tracks, avail, gap, font_size)
    local count = #tracks
    if count == 0 then return {} end
    local sizes = {}
    local total_gaps = (count > 1) and (gap * (count - 1)) or 0
    local fixed_used = total_gaps
    local total_fr = 0

    for i, tr in ipairs(tracks) do
        if tr.kind == "length" then
            local px = cssunits.resolve_length(tr.raw, { parent_size = avail, font_size = font_size or 14 }) or 0
            sizes[i] = px
            fixed_used = fixed_used + px
        elseif tr.kind == "fr" then
            sizes[i] = 0
            total_fr = total_fr + tr.value
        elseif tr.kind == "minmax" then
            local min_px = cssunits.resolve_length(tr.min, { parent_size = avail, font_size = font_size or 14 }) or 0
            sizes[i] = min_px
            if tr.max:match("fr$") then
                local frv = tonumber(tr.max:match("^(%d*%.?%d+)fr$")) or 1
                tr._fr = frv
                total_fr = total_fr + frv
            else
                local max_px = cssunits.resolve_length(tr.max, { parent_size = avail, font_size = font_size or 14 }) or min_px
                sizes[i] = math.max(min_px, max_px)
                fixed_used = fixed_used + sizes[i]
            end
        else -- auto
            sizes[i] = 0
            total_fr = total_fr + 1
            tr._auto = true
        end
    end

    local free = math.max(0, avail - fixed_used)
    if total_fr > 0 then
        for i, tr in ipairs(tracks) do
            if tr.kind == "fr" then
                sizes[i] = free * (tr.value / total_fr)
            elseif tr.kind == "minmax" and tr._fr then
                sizes[i] = math.max(sizes[i], free * (tr._fr / total_fr))
            elseif tr._auto then
                sizes[i] = free * (1 / total_fr)
            end
        end
    end

    return sizes
end

--------------------------------------------------------------------------------
-- Solve grid layout for a container and its child items
--------------------------------------------------------------------------------
function M.solve(container, items)
    local cfg = container.grid_cfg or {}
    local gap_tbl = container.gap or { row = 0, column = 0 }
    local row_gap = gap_tbl.row or 0
    local col_gap = gap_tbl.column or 0

    local pad = container.padding or { top = 0, right = 0, bottom = 0, left = 0 }
    local brd = container.border  or { top = 0, right = 0, bottom = 0, left = 0 }

    local inner_x = (container.x or 0) + (pad.left or 0) + (brd.left or 0)
    local inner_y = (container.y or 0) + (pad.top or 0)  + (brd.top or 0)
    local avail_w = math.max(0, (container.width or 0) - (pad.left or 0) - (pad.right or 0) - (brd.left or 0) - (brd.right or 0))
    local avail_h = math.max(0, (container.height or 0) - (pad.top or 0) - (pad.bottom or 0) - (brd.top or 0) - (brd.bottom or 0))

    local col_tracks = M.parse_tracks(cfg.template_columns)
    if #col_tracks == 0 then
        col_tracks = { { kind = "fr", value = 1 } }
    end
    local num_cols = #col_tracks
    local col_widths = resolve_track_sizes(col_tracks, avail_w, col_gap, container.textsize)

    -- Auto-placement grid occupancy map
    local occupied = {}
    local function is_free(r, c, rs, cs)
        for rr = r, r + rs - 1 do
            for cc = c, c + cs - 1 do
                if occupied[rr] and occupied[rr][cc] then return false end
            end
        end
        return true
    end
    local function mark_occ(r, c, rs, cs)
        for rr = r, r + rs - 1 do
            occupied[rr] = occupied[rr] or {}
            for cc = c, c + cs - 1 do occupied[rr][cc] = true end
        end
    end

    local placements = {}
    local max_row = 0
    local cur_r, cur_c = 1, 1

    for idx, it in ipairs(items or {}) do
        local icfg = it.grid_cfg or {}
        local col_start, col_span = parse_placement(icfg.column)
        local row_start, row_span = parse_placement(icfg.row)
        col_span = math.min(col_span, num_cols)

        local r = row_start
        local c = col_start
        if not r or not c then
            r = r or cur_r
            c = c or cur_c
            while true do
                if c + col_span - 1 > num_cols then
                    r = r + 1
                    c = 1
                end
                if is_free(r, c, row_span, col_span) then break end
                c = c + 1
            end
            cur_r, cur_c = r, c + col_span
        end

        mark_occ(r, c, row_span, col_span)
        if r + row_span - 1 > max_row then max_row = r + row_span - 1 end
        placements[idx] = { row = r, col = c, row_span = row_span, col_span = col_span, item = it }
    end

    -- Resolve row heights (explicit template_rows or intrinsic max child height)
    local row_tracks = M.parse_tracks(cfg.template_rows)
    local explicit_rows = resolve_track_sizes(row_tracks, avail_h, row_gap, container.textsize)
    local row_heights = {}
    for r = 1, max_row do
        row_heights[r] = explicit_rows[r] or 0
    end
    for _, pl in ipairs(placements) do
        if pl.row_span == 1 then
            local ih = pl.item.height or 24
            if ih > (row_heights[pl.row] or 0) then
                row_heights[pl.row] = ih
            end
        end
    end
    for r = 1, max_row do
        if (row_heights[r] or 0) <= 0 then row_heights[r] = 24 end
    end

    -- Compute prefix sums for x & y coordinates
    local col_x = {}
    local cx = inner_x
    for c = 1, num_cols do
        col_x[c] = cx
        cx = cx + col_widths[c] + col_gap
    end

    local row_y = {}
    local ry = inner_y
    for r = 1, max_row do
        row_y[r] = ry
        ry = ry + row_heights[r] + row_gap
    end

    -- Emit positioned rectangles
    local positioned = {}
    for idx, pl in ipairs(placements) do
        local w = 0
        for cc = pl.col, math.min(num_cols, pl.col + pl.col_span - 1) do
            w = w + col_widths[cc]
        end
        if pl.col_span > 1 then w = w + col_gap * (pl.col_span - 1) end

        local h = 0
        for rr = pl.row, math.min(max_row, pl.row + pl.row_span - 1) do
            h = h + row_heights[rr]
        end
        if pl.row_span > 1 then h = h + row_gap * (pl.row_span - 1) end

        positioned[idx] = {
            id     = pl.item.id,
            x      = col_x[pl.col] or inner_x,
            y      = row_y[pl.row] or inner_y,
            width  = w,
            height = h,
        }
    end

    local total_h = (max_row > 0) and ((ry - row_gap) - inner_y) or 0
    local total_w = (num_cols > 0) and ((cx - col_gap) - inner_x) or 0
    return positioned, total_w, total_h
end

return M
