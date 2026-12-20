--------------------------------------------------------------------------------
-- CSS3 Stylesheet Parser for luajit-html-engine
-- Supports: /* comments */, @font-face, @media queries, @keyframes,
--           selector lists, combinators, specificity, !important,
--           CSS custom properties (--var / var()), and inline styles.
-- Backwards-compatible with parse_css(), preprocess_fonts(), print_table().
--------------------------------------------------------------------------------
local cssselector = require("engine.libs.styles.cssselector")

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_comments(css)
    if type(css) ~= "string" then return "" end
    return (css:gsub("/%*.-%*/", ""))
end

--------------------------------------------------------------------------------
-- Parse declarations block "color: red !important; margin: 10px 20px;"
-- Returns decls table, important table, custom_vars table
--------------------------------------------------------------------------------
local function parse_declarations(block)
    local decls = {}
    local important = {}
    local custom_vars = {}

    if type(block) ~= "string" then
        return decls, important, custom_vars
    end

    for line in block:gmatch("[^;]+") do
        local key, val = line:match("^%s*([%w_-]+)%s*:%s*(.-)%s*$")
        if key and val and val ~= "" then
            local is_imp = false
            local stripped, count = val:gsub("%s*!important%s*$", "")
            if count > 0 then
                is_imp = true
                val = trim(stripped)
            end
            if key:sub(1, 2) == "--" then
                custom_vars[key] = val
                decls[key] = val
            else
                local lkey = key:lower()
                decls[lkey] = val
                if is_imp then important[lkey] = true end
            end
        end
    end

    return decls, important, custom_vars
end

--------------------------------------------------------------------------------
-- Evaluate @media query condition against viewport { width, height, color_scheme }
--------------------------------------------------------------------------------
local function evaluate_media_query(query, viewport)
    if not query or query == "" then return true end
    viewport = viewport or { width = 1280, height = 720, color_scheme = "light" }
    local vw = viewport.width or 1280
    local vh = viewport.height or 720

    -- Comma-separated media query list (OR semantics)
    for branch in query:gmatch("[^,]+") do
        local b = trim(branch):lower()
        local branch_ok = true
        if b == "print" then
            branch_ok = false
        else
            for feat in b:gmatch("%((.-)%)") do
                local fname, fval = feat:match("^%s*([%w-]+)%s*:%s*(.-)%s*$")
                if fname and fval then
                    local num = tonumber(fval:match("^(%d*%.?%d+)"))
                    if fname == "min-width" and num then
                        if vw < num then branch_ok = false end
                    elseif fname == "max-width" and num then
                        if vw > num then branch_ok = false end
                    elseif fname == "min-height" and num then
                        if vh < num then branch_ok = false end
                    elseif fname == "max-height" and num then
                        if vh > num then branch_ok = false end
                    elseif fname == "orientation" then
                        local orient = (vw >= vh) and "landscape" or "portrait"
                        if fval ~= orient then branch_ok = false end
                    elseif fname == "prefers-color-scheme" then
                        if fval ~= (viewport.color_scheme or "light") then branch_ok = false end
                    end
                end
            end
        end
        if branch_ok then return true end
    end
    return false
end

--------------------------------------------------------------------------------
-- Resolve CSS var(--name, fallback) references using a variable scope table
--------------------------------------------------------------------------------
local function resolve_css_vars(val, vars)
    if type(val) ~= "string" or not val:find("var(", 1, true) then
        return val
    end
    vars = vars or {}
    -- Iterate up to 5 times to handle nested var() fallbacks
    local out = val
    for _ = 1, 5 do
        local changed = false
        out = out:gsub("var%(([^%)]+)%)", function(inner)
            local vname, fallback = inner:match("^%s*(%-%-[%w_-]+)%s*,%s*(.-)%s*$")
            if not vname then
                vname = trim(inner)
            end
            if vars[vname] ~= nil then
                changed = true
                return vars[vname]
            elseif fallback then
                changed = true
                return fallback
            end
            return ""
        end)
        if not changed or not out:find("var(", 1, true) then break end
    end
    return out
end

--------------------------------------------------------------------------------
-- Parse CSS into an ordered list of structured CSS3 rules (supports nested @media)
--------------------------------------------------------------------------------
local function parse_stylesheet(css_string, order_start)
    local clean = strip_comments(css_string or "")
    local rules = {}
    local keyframes = {}
    local order = order_start or 0

    local function parse_block(str, media_cond)
        local i = 1
        local len = #str
        while i <= len do
            local ws = str:match("^%s*()", i)
            i = ws
            if i > len then break end

            if str:sub(i, i) == "@" then
                local at_name, after_at = str:match("^@([%w_-]+)()", i)
                if not at_name then break end
                local brace = str:find("{", after_at, true)
                local semi  = str:find(";", after_at, true)
                if semi and (not brace or semi < brace) then
                    -- Statement at-rule like @charset or @import
                    i = semi + 1
                elseif brace then
                    local prelude = trim(str:sub(after_at, brace - 1))
                    -- Find matching closing '}'
                    local depth = 1
                    local j = brace + 1
                    while j <= len and depth > 0 do
                        local ch = str:sub(j, j)
                        if ch == "{" then depth = depth + 1
                        elseif ch == "}" then depth = depth - 1 end
                        j = j + 1
                    end
                    local inner = str:sub(brace + 1, j - 2)
                    local lat = at_name:lower()
                    if lat == "media" then
                        parse_block(inner, prelude)
                    elseif lat == "keyframes" then
                        keyframes[prelude] = inner
                    end
                    -- @font-face is handled by preprocess_fonts
                    i = j
                else
                    break
                end
            else
                local brace = str:find("{", i, true)
                if not brace then break end
                local selector_block = trim(str:sub(i, brace - 1))
                local close_brace = str:find("}", brace + 1, true)
                if not close_brace then break end
                local props_block = str:sub(brace + 1, close_brace - 1)
                local decls, important, custom_vars = parse_declarations(props_block)

                for sel in selector_block:gmatch("[^,]+") do
                    local s = trim(sel)
                    if s ~= "" then
                        order = order + 1
                        local parsed_sel = cssselector.parse_selector(s)
                        table.insert(rules, {
                            selector    = s,
                            parsed      = parsed_sel,
                            specificity = cssselector.specificity(parsed_sel),
                            declarations = decls,
                            important   = important,
                            custom_vars = custom_vars,
                            media       = media_cond,
                            order       = order,
                        })
                    end
                end
                i = close_brace + 1
            end
        end
    end

    parse_block(clean, nil)
    return rules, keyframes, order
end

--------------------------------------------------------------------------------
-- Legacy compatible parse_css(css_string) returning selector -> { prop = val }
--------------------------------------------------------------------------------
local function parse_css(css_string)
    local css_table = {}
    local rules = parse_stylesheet(css_string)
    for _, rule in ipairs(rules) do
        if not rule.media then
            css_table[rule.selector] = css_table[rule.selector] or {}
            for k, v in pairs(rule.declarations) do
                css_table[rule.selector][k] = v
            end
        end
    end
    return css_table
end

--------------------------------------------------------------------------------
-- Parse inline style="color: #fff; padding: 8px 12px"
--------------------------------------------------------------------------------
local function parse_inline_style(style_str)
    return parse_declarations(style_str)
end

local function preprocess_fonts(css)
    local clean = strip_comments(css or "")
    local font_face_pattern = "@font%-face%s*{(.-)}"
    local fonts = {}
    for font_block in clean:gmatch(font_face_pattern) do
        local font = {}
        font.family = font_block:match("font%-family%s*:%s*([^;]+)")
        font.src    = font_block:match("src%s*:%s*([^;]+)")
        font.weight = font_block:match("font%-weight%s*:%s*([^;]+)")
        font.style  = font_block:match("font%-style%s*:%s*([^;]+)")
        if font.family and font.src then
            font.family = trim(font.family:gsub("[\"']", ""))
            font.src    = font.src:match("url%(([^%)]+)%)") or font.src
            font.src    = trim(font.src:gsub("[\"']", ""))
            table.insert(fonts, font)
        end
    end
    return fonts
end

local function print_table(tbl, indent)
    indent = indent or 0
    local padding = string.rep("  ", indent)
    for key, value in pairs(tbl) do
        if type(value) == "table" then
            print(padding .. tostring(key) .. " {")
            print_table(value, indent + 1)
            print(padding .. "}")
        else
            print(padding .. tostring(key) .. ": " .. tostring(value))
        end
    end
end

return {
    parse_css            = parse_css,
    parse_stylesheet     = parse_stylesheet,
    parse_inline_style   = parse_inline_style,
    parse_declarations   = parse_declarations,
    evaluate_media_query = evaluate_media_query,
    resolve_css_vars     = resolve_css_vars,
    strip_comments       = strip_comments,
    print_table          = print_table,
    preprocess_fonts     = preprocess_fonts,
}
