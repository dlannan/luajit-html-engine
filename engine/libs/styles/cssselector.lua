--------------------------------------------------------------------------------
-- W3C CSS Selectors Level 3/4 Matcher & Specificity Calculator
-- Supports: *, tag, .class, #id, compound selectors, attribute selectors
--           ([a], [a=v], [a~=v], [a|=v], [a^=v], [a$=v], [a*=v]),
--           combinators (descendant ' ', child '>', adjacent '+', sibling '~'),
--           and pseudo-classes (:root, :hover, :focus, :active, :disabled,
--           :enabled, :checked, :first-child, :last-child, :only-child,
--           :nth-child(an+b), :empty, :not(...), :link, :visited).
--------------------------------------------------------------------------------
local M = {}

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function split_classes(str)
    local set = {}
    if type(str) ~= "string" then return set end
    for cls in str:gmatch("%S+") do
        set[cls] = true
    end
    return set
end

--------------------------------------------------------------------------------
-- Parse An+B expression for :nth-child(...)
--------------------------------------------------------------------------------
local function match_nth(expr, index)
    local s = trim(expr):lower():gsub("%s+", "")
    if s == "odd" then return (index % 2) == 1 end
    if s == "even" then return (index % 2) == 0 end
    local plain = tonumber(s)
    if plain then return index == plain end

    -- Match An+B, An-B, An, n+B, -n+B, etc.
    local a_str, b_str = s:match("^([%-+]?%d*)n([%-+]?%d*)$")
    if not a_str then return false end
    local a
    if a_str == "" or a_str == "+" then a = 1
    elseif a_str == "-" then a = -1
    else a = tonumber(a_str) or 0 end
    local b = (b_str ~= "" and tonumber(b_str)) or 0
    if a == 0 then return index == b end
    local diff = index - b
    if (diff % a) ~= 0 then return false end
    local n = diff / a
    return n >= 0
end

--------------------------------------------------------------------------------
-- Parse a single compound selector (e.g. "div.card#main[data-role='nav']:first-child")
--------------------------------------------------------------------------------
local function parse_compound(raw)
    local comp = {
        tag     = nil,
        id      = nil,
        classes = {},
        attrs   = {},
        pseudos = {},
    }
    local i = 1
    local len = #raw

    -- Optional leading tag or *
    local tag, next_i = raw:match("^([%a_*][%w_-]*)()", i)
    if tag then
        comp.tag = tag:lower()
        i = next_i
    end

    while i <= len do
        local ch = raw:sub(i, i)
        if ch == "#" then
            local id, ni = raw:match("^#([%w_-]+)()", i)
            if id then comp.id = id; i = ni else i = i + 1 end
        elseif ch == "." then
            local cls, ni = raw:match("^%.([%w_-]+)()", i)
            if cls then table.insert(comp.classes, cls); i = ni else i = i + 1 end
        elseif ch == "[" then
            local close_b = raw:find("]", i + 1, true)
            if not close_b then break end
            local inside = trim(raw:sub(i + 1, close_b - 1))
            local aname, op, aval = inside:match("^([%w_-]+)%s*([~|^$*]?=)%s*(.+)$")
            if aname then
                aval = trim(aval)
                -- Strip surrounding quotes
                local q = aval:sub(1, 1)
                if (q == '"' or q == "'") and aval:sub(-1) == q then
                    aval = aval:sub(2, -2)
                end
                table.insert(comp.attrs, { name = aname:lower(), op = op, value = aval })
            else
                table.insert(comp.attrs, { name = inside:lower(), op = nil, value = nil })
            end
            i = close_b + 1
        elseif ch == ":" then
            -- Skip optional :: for pseudo-elements
            local is_elem = false
            if raw:sub(i + 1, i + 1) == ":" then
                is_elem = true
                i = i + 2
            else
                i = i + 1
            end
            local pname, ni = raw:match("^([%w_-]+)()", i)
            if pname then
                local arg = nil
                i = ni
                if raw:sub(i, i) == "(" then
                    local depth = 1
                    local j = i + 1
                    while j <= len and depth > 0 do
                        local c = raw:sub(j, j)
                        if c == "(" then depth = depth + 1
                        elseif c == ")" then depth = depth - 1 end
                        j = j + 1
                    end
                    arg = raw:sub(i + 1, j - 2)
                    i = j
                end
                table.insert(comp.pseudos, { name = pname:lower(), arg = arg, is_element = is_elem })
            else
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    return comp
end

--------------------------------------------------------------------------------
-- Parse a full complex selector into { compounds = {...}, combinators = {...} }
-- Example: "ul.nav > li + li a" ->
--   compounds = [ul.nav, li, li, a], combinators = [">", "+", " "]
--------------------------------------------------------------------------------
function M.parse_selector(selector_str)
    local s = trim(selector_str or "")
    local tokens = {}
    local combinators = {}
    local buf = {}
    local depth_bracket = 0
    local depth_paren = 0

    local function flush_buf()
        if #buf > 0 then
            table.insert(tokens, parse_compound(table.concat(buf)))
            buf = {}
        end
    end

    local i = 1
    local len = #s
    while i <= len do
        local ch = s:sub(i, i)
        if ch == "[" then
            depth_bracket = depth_bracket + 1
            table.insert(buf, ch)
            i = i + 1
        elseif ch == "]" then
            depth_bracket = math.max(0, depth_bracket - 1)
            table.insert(buf, ch)
            i = i + 1
        elseif ch == "(" then
            depth_paren = depth_paren + 1
            table.insert(buf, ch)
            i = i + 1
        elseif ch == ")" then
            depth_paren = math.max(0, depth_paren - 1)
            table.insert(buf, ch)
            i = i + 1
        elseif depth_bracket == 0 and depth_paren == 0 and (ch == ">" or ch == "+" or ch == "~") then
            flush_buf()
            combinators[#tokens] = ch
            i = i + 1
            while i <= len and s:sub(i, i):match("%s") do i = i + 1 end
        elseif depth_bracket == 0 and depth_paren == 0 and ch:match("%s") then
            flush_buf()
            while i <= len and s:sub(i, i):match("%s") do i = i + 1 end
            local next_ch = s:sub(i, i)
            if next_ch ~= ">" and next_ch ~= "+" and next_ch ~= "~" and i <= len and #tokens > 0 then
                combinators[#tokens] = combinators[#tokens] or " "
            end
        else
            table.insert(buf, ch)
            i = i + 1
        end
    end
    flush_buf()
    return { compounds = tokens, combinators = combinators, raw = s }
end

--------------------------------------------------------------------------------
-- Compute W3C Specificity Score (a*10000 + b*100 + c)
-- a = ID selectors, b = classes + attributes + pseudo-classes, c = tags + pseudo-elements
--------------------------------------------------------------------------------
function M.specificity(parsed_or_str)
    local parsed = type(parsed_or_str) == "string" and M.parse_selector(parsed_or_str) or parsed_or_str
    local a, b, c = 0, 0, 0
    for _, comp in ipairs(parsed.compounds) do
        if comp.id then a = a + 1 end
        b = b + #comp.classes + #comp.attrs
        for _, ps in ipairs(comp.pseudos) do
            if ps.name == "not" and ps.arg then
                local sa, sb, sc = M.specificity_tuple(ps.arg)
                a = a + sa; b = b + sb; c = c + sc
            elseif ps.is_element then
                c = c + 1
            else
                b = b + 1
            end
        end
        if comp.tag and comp.tag ~= "*" then
            c = c + 1
        end
    end
    return a * 10000 + b * 100 + c
end

function M.specificity_tuple(selector_str)
    local score = M.specificity(selector_str)
    local a = math.floor(score / 10000)
    local b = math.floor((score % 10000) / 100)
    local c = score % 100
    return a, b, c
end

--------------------------------------------------------------------------------
-- Helper: get element siblings of a DOM node (ignoring text nodes)
--------------------------------------------------------------------------------
local function get_element_siblings(node)
    local parent = node.parent
    if not parent then return { node }, 1 end
    local sibs = {}
    local idx = 1
    for i = 1, #parent do
        local child = parent[i]
        if type(child) == "table" and child.label and child.label ~= "text" then
            table.insert(sibs, child)
            if child == node then idx = #sibs end
        end
    end
    return sibs, idx
end

--------------------------------------------------------------------------------
-- Match a single compound selector against a DOM xml node
-- state: optional { hover_set, focus_node, active_node }
--------------------------------------------------------------------------------
local function match_compound(comp, node, state)
    if not node or type(node) ~= "table" or not node.label then return false end
    local label = node.label:lower()
    if label == "text" then return false end
    local xarg = node.xarg or {}

    if comp.tag and comp.tag ~= "*" and comp.tag ~= label then
        return false
    end

    if comp.id and xarg.id ~= comp.id then
        return false
    end

    if #comp.classes > 0 then
        local node_classes = split_classes(xarg.class)
        for _, cls in ipairs(comp.classes) do
            if not node_classes[cls] then return false end
        end
    end

    for _, attr in ipairs(comp.attrs) do
        local val = xarg[attr.name]
        if val == nil then return false end
        if attr.op == "=" then
            if val ~= attr.value then return false end
        elseif attr.op == "~=" then
            local words = split_classes(val)
            if not words[attr.value] then return false end
        elseif attr.op == "|=" then
            if val ~= attr.value and val:sub(1, #attr.value + 1) ~= (attr.value .. "-") then
                return false
            end
        elseif attr.op == "^=" then
            if attr.value == "" or val:sub(1, #attr.value) ~= attr.value then return false end
        elseif attr.op == "$=" then
            if attr.value == "" or val:sub(-#attr.value) ~= attr.value then return false end
        elseif attr.op == "*=" then
            if attr.value == "" or not val:find(attr.value, 1, true) then return false end
        end
    end

    for _, ps in ipairs(comp.pseudos) do
        local pn = ps.name
        if pn == "root" then
            if label ~= "html" then return false end
        elseif pn == "hover" then
            if not (state and state.hover_set and state.hover_set[node]) then return false end
        elseif pn == "focus" then
            if not (state and state.focus_node == node) then return false end
        elseif pn == "active" then
            if not (state and state.active_node == node) then return false end
        elseif pn == "disabled" then
            if xarg.disabled == nil then return false end
        elseif pn == "enabled" then
            if xarg.disabled ~= nil then return false end
        elseif pn == "checked" then
            if xarg.checked == nil then return false end
        elseif pn == "link" then
            if not ((label == "a" or label == "area") and xarg.href) then return false end
        elseif pn == "empty" then
            if #node > 0 then return false end
        elseif pn == "first-child" then
            local _, idx = get_element_siblings(node)
            if idx ~= 1 then return false end
        elseif pn == "last-child" then
            local sibs, idx = get_element_siblings(node)
            if idx ~= #sibs then return false end
        elseif pn == "only-child" then
            local sibs = get_element_siblings(node)
            if #sibs ~= 1 then return false end
        elseif pn == "nth-child" and ps.arg then
            local _, idx = get_element_siblings(node)
            if not match_nth(ps.arg, idx) then return false end
        elseif pn == "not" and ps.arg then
            if M.matches(node, ps.arg, state) then return false end
        end
    end

    return true
end

--------------------------------------------------------------------------------
-- Match a parsed complex selector right-to-left against a DOM node
--------------------------------------------------------------------------------
function M.matches_parsed(node, parsed, state)
    local comps = parsed.compounds
    local combs = parsed.combinators
    if #comps == 0 then return false end

    local function match_at(cur_node, idx)
        if not match_compound(comps[idx], cur_node, state) then
            return false
        end
        if idx == 1 then return true end

        local comb = combs[idx - 1] or " "
        if comb == ">" then
            local p = cur_node.parent
            return p ~= nil and match_at(p, idx - 1)
        elseif comb == " " then
            local p = cur_node.parent
            while p do
                if match_at(p, idx - 1) then return true end
                p = p.parent
            end
            return false
        elseif comb == "+" then
            local sibs, pos = get_element_siblings(cur_node)
            if pos > 1 then
                return match_at(sibs[pos - 1], idx - 1)
            end
            return false
        elseif comb == "~" then
            local sibs, pos = get_element_siblings(cur_node)
            for k = pos - 1, 1, -1 do
                if match_at(sibs[k], idx - 1) then return true end
            end
            return false
        end
        return false
    end

    return match_at(node, #comps)
end

--------------------------------------------------------------------------------
-- Match a selector list ("h1, .title > span") against a node
--------------------------------------------------------------------------------
function M.matches(node, selector_list, state)
    if type(selector_list) ~= "string" then return false end
    for sel in selector_list:gmatch("[^,]+") do
        local parsed = M.parse_selector(sel)
        if M.matches_parsed(node, parsed, state) then
            return true
        end
    end
    return false
end


--------------------------------------------------------------------------------
-- Query all matching element descendants in document pre-order
--------------------------------------------------------------------------------
function M.query_selector_all(root, selector_list, state)
    local out = {}
    if type(root) ~= "table" or type(selector_list) ~= "string" or #selector_list == 0 then
        return out
    end
    local parsed_list = {}
    for sel in selector_list:gmatch("[^,]+") do
        local p = M.parse_selector(sel)
        if p and p.compounds and #p.compounds > 0 then
            table.insert(parsed_list, p)
        end
    end
    if #parsed_list == 0 then return out end

    local function walk(node)
        if type(node) ~= "table" then return end
        if type(node.label) == "string" and node.label ~= "text" then
            for i = 1, #parsed_list do
                if M.matches_parsed(node, parsed_list[i], state) then
                    table.insert(out, node)
                    break
                end
            end
        end
        for i = 1, #node do
            if type(node[i]) == "table" then
                walk(node[i])
            end
        end
    end
    walk(root)
    return out
end

--------------------------------------------------------------------------------
-- Query first matching element descendant in document pre-order
--------------------------------------------------------------------------------
function M.query_selector(root, selector_list, state)
    if type(root) ~= "table" or type(selector_list) ~= "string" or #selector_list == 0 then
        return nil
    end
    local parsed_list = {}
    for sel in selector_list:gmatch("[^,]+") do
        local p = M.parse_selector(sel)
        if p and p.compounds and #p.compounds > 0 then
            table.insert(parsed_list, p)
        end
    end
    if #parsed_list == 0 then return nil end

    local found = nil
    local function walk(node)
        if found or type(node) ~= "table" then return end
        if type(node.label) == "string" and node.label ~= "text" then
            for i = 1, #parsed_list do
                if M.matches_parsed(node, parsed_list[i], state) then
                    found = node
                    return
                end
            end
        end
        for i = 1, #node do
            if type(node[i]) == "table" then
                walk(node[i])
                if found then return end
            end
        end
    end
    walk(root)
    return found
end

return M
