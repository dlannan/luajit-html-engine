--------------------------------------------------------------------------------
-- HTML5-Compliant Tokenizer & Resilient Tree Builder for luajit-html-engine
-- Preserves exact table shape { label=tag, xarg=attrs, [1]=child, ... }
-- Backwards-compatible with existing htmldom.lua and element modules.
--------------------------------------------------------------------------------
local entities = require("engine.libs.htmlentities")

-- Complete WHATWG HTML5 Void Elements (never have closing tags)
local VOID_ELEMENTS = {
    area   = true, base   = true, br     = true, col    = true,
    embed  = true, hr     = true, img    = true, input  = true,
    link   = true, meta   = true, param  = true, source = true,
    track  = true, wbr    = true,
}

-- Raw-text / RCDATA elements whose inner text must not be parsed as tags
local RAW_TEXT_ELEMENTS = {
    script   = true,
    style    = true,
    textarea = true,
    title    = true,
    xmp      = true,
}

-- Elements that auto-close an open <p> element per HTML5 tree construction rules
local P_CLOSING_TAGS = {
    address = true, article = true, aside = true, blockquote = true,
    details = true, dialog = true, div = true, dl = true, fieldset = true,
    figcaption = true, figure = true, footer = true, form = true,
    h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true,
    header = true, hgroup = true, hr = true, main = true, menu = true,
    nav = true, ol = true, p = true, pre = true, section = true,
    table = true, ul = true,
}

-- Implicit auto-close siblings (e.g., <li> closes previous <li>)
local IMPLICIT_CLOSE_MAP = {
    li       = { li = true },
    dt       = { dt = true, dd = true },
    dd       = { dt = true, dd = true },
    option   = { option = true },
    optgroup = { option = true, optgroup = true },
    tr       = { td = true, th = true, tr = true },
    td       = { td = true, th = true },
    th       = { td = true, th = true },
    thead    = { thead = true, tbody = true, tfoot = true, tr = true, td = true, th = true },
    tbody    = { thead = true, tbody = true, tfoot = true, tr = true, td = true, th = true },
    tfoot    = { thead = true, tbody = true, tfoot = true, tr = true, td = true, th = true },
}

--------------------------------------------------------------------------------
-- Parse HTML5 attributes: quoted, single-quoted, unquoted, and boolean flags
--------------------------------------------------------------------------------
local function parseargs(s)
    local arg = {}
    if not s or s == "" then return arg end
    local len = #s
    local i = 1

    while i <= len do
        -- Skip whitespace and trailing slash
        local ws_end = s:match("^%s*()", i)
        i = ws_end
        if i > len then break end
        if s:sub(i, i) == "/" then
            i = i + 1
            break
        end

        -- Read attribute name
        local name_start = i
        local name_end = s:match("^[^%s=/>\"']+()", i)
        if not name_end or name_end == name_start then
            i = i + 1
        else
            local name = s:sub(name_start, name_end - 1):lower()
            i = s:match("^%s*()", name_end)

            if i <= len and s:sub(i, i) == "=" then
                i = s:match("^%s*()", i + 1)
                local val = ""
                if i <= len then
                    local q = s:sub(i, i)
                    if q == '"' or q == "'" then
                        local close_q = s:find(q, i + 1, true)
                        if close_q then
                            val = s:sub(i + 1, close_q - 1)
                            i = close_q + 1
                        else
                            val = s:sub(i + 1)
                            i = len + 1
                        end
                    else
                        local val_end = s:match("^[^%s>]+()", i)
                        if val_end then
                            val = s:sub(i, val_end - 1)
                            i = val_end
                        else
                            val = s:sub(i)
                            i = len + 1
                        end
                    end
                end
                arg[name] = entities.decode(val)
            else
                -- HTML5 boolean attribute (e.g. disabled, checked, readonly)
                arg[name] = ""
            end
        end
    end
    return arg
end

--------------------------------------------------------------------------------
-- Find the closing '>' of an opening tag while respecting quoted attribute values
--------------------------------------------------------------------------------
local function find_tag_end(s, start_pos)
    local len = #s
    local i = start_pos
    local in_quote = nil
    while i <= len do
        local ch = s:sub(i, i)
        if in_quote then
            if ch == in_quote then
                in_quote = nil
            end
        else
            if ch == '"' or ch == "'" then
                in_quote = ch
            elseif ch == ">" then
                return i
            end
        end
        i = i + 1
    end
    return nil
end

--------------------------------------------------------------------------------
-- Pop top of stack and attach to parent
--------------------------------------------------------------------------------
local function pop_node(stack)
    if #stack <= 1 then return stack[1] end
    local closed = table.remove(stack)
    local parent = stack[#stack]
    table.insert(parent, closed)
    return parent
end

--------------------------------------------------------------------------------
-- Main HTML5 tokenizer & tree builder
--------------------------------------------------------------------------------
local function collect(s)
    if type(s) ~= "string" then return {} end

    -- Strip UTF-8 BOM if present
    if s:sub(1, 3) == "\239\187\191" then
        s = s:sub(4)
    end

    local stack = {}
    local root = {}
    table.insert(stack, root)
    local top = root

    local len = #s
    local i = 1

    while i <= len do
        local lt = s:find("<", i, true)
        if not lt then
            local tail = s:sub(i)
            if not tail:match("^%s*$") then
                table.insert(top, entities.decode(tail))
            end
            break
        end

        -- Capture text before '<'
        if lt > i then
            local text = s:sub(i, lt - 1)
            local in_pre = (top.label == "pre" or top.label == "code")
            if in_pre then
                table.insert(top, entities.decode(text))
            elseif not text:match("^%s*$") then
                table.insert(top, entities.decode(text))
            end
        end

        -- 1. HTML Comments: <!-- ... -->
        if s:sub(lt, lt + 3) == "<!--" then
            local cend = s:find("-->", lt + 4, true)
            if cend then
                i = cend + 3
            else
                break
            end

        -- 2. CDATA section: <![CDATA[ ... ]]>
        elseif s:sub(lt, lt + 8) == "<![CDATA[" then
            local cend = s:find("]]>", lt + 9, true)
            if cend then
                table.insert(top, s:sub(lt + 9, cend - 1))
                i = cend + 3
            else
                break
            end

        -- 3. DOCTYPE or XML processing instructions (<!DOCTYPE ...>, <?xml ...?>)
        elseif s:sub(lt + 1, lt + 1) == "!" or s:sub(lt + 1, lt + 1) == "?" then
            local gt = s:find(">", lt + 2, true)
            if gt then
                i = gt + 1
            else
                break
            end

        -- 4. Closing Tag: </tagname>
        elseif s:sub(lt + 1, lt + 1) == "/" then
            local gt = s:find(">", lt + 2, true)
            if not gt then break end
            local raw_name = s:sub(lt + 2, gt - 1):match("^%s*([%w:_-]+)")
            if raw_name then
                local label = raw_name:lower()
                -- Find matching open tag in stack (resilient recovery if tags overlap/unclosed)
                local match_idx = nil
                for idx = #stack, 2, -1 do
                    if stack[idx].label == label then
                        match_idx = idx
                        break
                    end
                end
                if match_idx then
                    while #stack >= match_idx do
                        top = pop_node(stack)
                    end
                end
            end
            i = gt + 1

        -- 5. Opening / Self-Closing Tag: <tagname ...>
        else
            local tag_name, after_name = s:match("^<([%w:_-]+)()", lt)
            if not tag_name then
                -- Stray '<' in text content
                table.insert(top, "<")
                i = lt + 1
            else
                local gt = find_tag_end(s, after_name)
                if not gt then
                    table.insert(top, entities.decode(s:sub(lt)))
                    break
                end

                local label = tag_name:lower()
                local raw_attrs = s:sub(after_name, gt - 1)
                local self_closing = raw_attrs:match("/%s*$") ~= nil
                if self_closing then
                    raw_attrs = raw_attrs:gsub("/%s*$", "")
                end

                -- HTML5 implicit end-tag auto-closing
                if P_CLOSING_TAGS[label] and top.label == "p" then
                    top = pop_node(stack)
                elseif IMPLICIT_CLOSE_MAP[label] then
                    local to_close_set = IMPLICIT_CLOSE_MAP[label]
                    while #stack > 1 and to_close_set[top.label] do
                        top = pop_node(stack)
                    end
                end

                local node = {
                    label = label,
                    xarg  = parseargs(raw_attrs),
                }

                if self_closing or VOID_ELEMENTS[label] then
                    node.empty = 1
                    table.insert(top, node)
                    i = gt + 1
                elseif RAW_TEXT_ELEMENTS[label] then
                    -- Scan directly for matching closing tag (case-insensitive)
                    local close_pat = "</%s*" .. label .. "%s*>"
                    local lower_sub = s:sub(gt + 1):lower()
                    local rel_start, rel_end = lower_sub:find(close_pat)
                    if rel_start then
                        local raw_content = s:sub(gt + 1, gt + rel_start - 1)
                        if label == "title" or label == "textarea" then
                            raw_content = entities.decode(raw_content)
                        end
                        if #raw_content > 0 then
                            table.insert(node, raw_content)
                        end
                        table.insert(top, node)
                        i = gt + rel_end + 1
                    else
                        local raw_content = s:sub(gt + 1)
                        if #raw_content > 0 then
                            table.insert(node, raw_content)
                        end
                        table.insert(top, node)
                        i = len + 1
                    end
                else
                    table.insert(stack, node)
                    top = node
                    i = gt + 1
                end
            end
        end
    end

    -- Resiliently close any unclosed elements at EOF (never crashes on real-world HTML)
    while #stack > 1 do
        pop_node(stack)
    end

    return root
end

local function dumpxml(tbl, indent)
    if indent == nil then indent = 0 end
    indent = indent + 4
    for k, v in pairs(tbl) do
        print(string.rep(" ", indent) .. tostring(k) .. "   " .. tostring(v))
        if type(v) == "table" then dumpxml(v, indent) end
    end
end

return {
    parse            = collect,
    parseargs        = parseargs,
    dumpxml          = dumpxml,
    VOID_ELEMENTS    = VOID_ELEMENTS,
    RAW_TEXT_ELEMENTS = RAW_TEXT_ELEMENTS,
}
