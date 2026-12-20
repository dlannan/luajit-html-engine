--------------------------------------------------------------------------------
-- CSS Values & Units Level 4 Resolver (px, em, rem, %, vw, vh, pt, ch, calc())
-- Also parses 1/2/3/4-value box shorthands and border shorthands.
--------------------------------------------------------------------------------
local csscolors = require("engine.libs.styles.csscolors")

local DEFAULT_ROOT_FONT = 16.0

--------------------------------------------------------------------------------
-- Resolve a single CSS length token into pixels
-- ctx: { font_size, root_font_size, parent_size, viewport_w, viewport_h }
--------------------------------------------------------------------------------
local resolve_length

local function eval_calc(expr, ctx)
    -- Replace individual length tokens inside calc() with numeric pixel values
    local resolved = expr:gsub("([%-+]?%d*%.?%d+)(%a*%%?)", function(num, unit)
        if unit == "" then return num end
        local px = resolve_length(num .. unit, ctx)
        return tostring(px or tonumber(num) or 0)
    end)

    -- Safe arithmetic tokenizer/evaluator (supports +, -, *, /, parentheses)
    local pos = 1
    local len = #resolved

    local function skip_ws()
        while pos <= len and resolved:sub(pos, pos):match("%s") do
            pos = pos + 1
        end
    end

    local parse_expr

    local function parse_factor()
        skip_ws()
        local ch = resolved:sub(pos, pos)
        if ch == "(" then
            pos = pos + 1
            local v = parse_expr()
            skip_ws()
            if resolved:sub(pos, pos) == ")" then pos = pos + 1 end
            return v
        elseif ch == "-" then
            pos = pos + 1
            return -parse_factor()
        elseif ch == "+" then
            pos = pos + 1
            return parse_factor()
        else
            local num_str, next_pos = resolved:match("^(%d*%.?%d+)()", pos)
            if num_str then
                pos = next_pos
                return tonumber(num_str) or 0
            end
            return 0
        end
    end

    local function parse_term()
        local left = parse_factor()
        while true do
            skip_ws()
            local op = resolved:sub(pos, pos)
            if op == "*" then
                pos = pos + 1
                left = left * parse_factor()
            elseif op == "/" then
                pos = pos + 1
                local r = parse_factor()
                left = (r ~= 0) and (left / r) or 0
            else
                break
            end
        end
        return left
    end

    parse_expr = function()
        local left = parse_term()
        while true do
            skip_ws()
            local op = resolved:sub(pos, pos)
            if op == "+" then
                pos = pos + 1
                left = left + parse_term()
            elseif op == "-" then
                pos = pos + 1
                left = left - parse_term()
            else
                break
            end
        end
        return left
    end

    return parse_expr()
end

resolve_length = function(val, ctx)
    if type(val) == "number" then return val end
    if type(val) ~= "string" then return nil end

    ctx = ctx or {}
    local font_size      = ctx.font_size or 14.0
    local root_font_size = ctx.root_font_size or DEFAULT_ROOT_FONT
    local parent_size    = ctx.parent_size or 0
    local vw             = ctx.viewport_w or 1280
    local vh             = ctx.viewport_h or 720

    local s = val:match("^%s*(.-)%s*$"):lower()
    if s == "" or s == "auto" or s == "none" or s == "normal" or s == "initial" then
        return nil
    end

    -- Named border widths / font sizes
    if s == "thin" then return 1 end
    if s == "medium" then return 3 end
    if s == "thick" then return 5 end

    -- calc(...) expression
    local calc_inner = s:match("^calc%((.+)%)$")
    if calc_inner then
        return eval_calc(calc_inner, ctx)
    end

    local num_str, unit = s:match("^(%-?%d*%.?%d+)(.*)$")
    if not num_str then return nil end
    local num = tonumber(num_str)
    if not num then return nil end

    unit = unit:match("^%s*(.-)%s*$")
    if unit == "" or unit == "px" then
        return num
    elseif unit == "em" then
        return num * font_size
    elseif unit == "rem" then
        return num * root_font_size
    elseif unit == "%" then
        return (num / 100.0) * parent_size
    elseif unit == "vw" then
        return (num / 100.0) * vw
    elseif unit == "vh" then
        return (num / 100.0) * vh
    elseif unit == "vmin" then
        return (num / 100.0) * math.min(vw, vh)
    elseif unit == "vmax" then
        return (num / 100.0) * math.max(vw, vh)
    elseif unit == "pt" then
        return num * (96.0 / 72.0)
    elseif unit == "pc" then
        return num * 16.0
    elseif unit == "in" then
        return num * 96.0
    elseif unit == "cm" then
        return num * (96.0 / 2.54)
    elseif unit == "mm" then
        return num * (96.0 / 25.4)
    elseif unit == "ch" then
        return num * (font_size * 0.55)
    end
    return num
end

--------------------------------------------------------------------------------
-- Split whitespace-separated CSS shorthand values while preserving (...) groups
--------------------------------------------------------------------------------
local function split_values(str)
    local tokens = {}
    if type(str) ~= "string" then return tokens end
    local buf = {}
    local depth = 0
    for i = 1, #str do
        local ch = str:sub(i, i)
        if ch == "(" then
            depth = depth + 1
            table.insert(buf, ch)
        elseif ch == ")" then
            depth = math.max(0, depth - 1)
            table.insert(buf, ch)
        elseif ch:match("%s") and depth == 0 then
            if #buf > 0 then
                table.insert(tokens, table.concat(buf))
                buf = {}
            end
        else
            table.insert(buf, ch)
        end
    end
    if #buf > 0 then
        table.insert(tokens, table.concat(buf))
    end
    return tokens
end

--------------------------------------------------------------------------------
-- Parse 1/2/3/4-value CSS box shorthand (margin, padding, border-width)
--------------------------------------------------------------------------------
local function parse_box_shorthand(str, ctx)
    local parts = split_values(str)
    local vals = {}
    for i, tok in ipairs(parts) do
        if tok == "auto" then
            vals[i] = "auto"
        else
            vals[i] = resolve_length(tok, ctx) or 0
        end
    end
    if #vals == 1 then
        return { top = vals[1], right = vals[1], bottom = vals[1], left = vals[1] }
    elseif #vals == 2 then
        return { top = vals[1], right = vals[2], bottom = vals[1], left = vals[2] }
    elseif #vals == 3 then
        return { top = vals[1], right = vals[2], bottom = vals[3], left = vals[2] }
    elseif #vals >= 4 then
        return { top = vals[1], right = vals[2], bottom = vals[3], left = vals[4] }
    end
    return { top = 0, right = 0, bottom = 0, left = 0 }
end

--------------------------------------------------------------------------------
-- Parse CSS border shorthand: e.g. "1px solid #334155" or "2px dashed rgba(0,0,0,0.2)"
--------------------------------------------------------------------------------
local BORDER_STYLES = {
    none = true, hidden = true, dotted = true, dashed = true,
    solid = true, double = true, groove = true, ridge = true,
    inset = true, outset = true,
}

local function parse_border_shorthand(str, ctx)
    local result = { width = 0, style = "none", color = nil }
    if type(str) ~= "string" then return result end
    local tokens = split_values(str)
    for _, tok in ipairs(tokens) do
        local low = tok:lower()
        if BORDER_STYLES[low] then
            result.style = low
            if low ~= "none" and low ~= "hidden" and result.width == 0 then
                result.width = 1
            end
        else
            local col = csscolors.rgba_color(tok)
            if col then
                result.color = col
            else
                local len = resolve_length(tok, ctx)
                if len then
                    result.width = len
                end
            end
        end
    end
    if result.style == "none" or result.style == "hidden" then
        result.width = 0
    end
    return result
end

return {
    resolve_length         = resolve_length,
    eval_calc              = eval_calc,
    split_values           = split_values,
    parse_box_shorthand    = parse_box_shorthand,
    parse_border_shorthand = parse_border_shorthand,
}
