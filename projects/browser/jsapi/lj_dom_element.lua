--------------------------------------------------------------------------------
-- Fixed & Expanded Duktape DOM Element Bridge for luajit-html-engine
-- Fixes critical original bugs:
--   * getAttribute: missing `local el = dom.getNodeById(id)`
--   * classListAdd: missing `local el = dom.getNodeById(id)`
--   * classListRemove: `DOM.getNodeById` typo -> `dom.getNodeById`
-- Adds: removeAttribute, hasAttribute, setStyleProp, getStyleProp,
--       getComputedStyleProp, getBoundingClientRect, canvasCmd
--------------------------------------------------------------------------------
local ffi       = require("ffi")
local duk       = require("duktape")
local dom       = require("engine.libs.htmldom")
local layout    = require("engine.libs.htmllayout")
local pcss      = require("lua.cssparse")
local csscolors = require("engine.libs.styles.csscolors")

dom.createElement = function(ctx)
    local tagStr = duk.duk_to_string(ctx, 0)
    local label  = ffi.string(tagStr)
    local el = {
        label = string.lower(label or "unknown"),
        xarg  = {},
        id    = dom.generateNodeId(),
    }
    dom.elookup[el.id] = el
    duk.duk_push_int(ctx, el.id)
    return 1
end

dom.getTextContent = function(ctx)
    local id = duk.duk_get_int(ctx, 0)
    local el = dom.getNodeById(id)
    if el and type(el[1]) == "string" then
        duk.duk_push_string(ctx, tostring(el[1] or ""))
    else
        duk.duk_push_string(ctx, "")
    end
    return 1
end

dom.setTextContent = function(ctx)
    local id   = duk.duk_get_int(ctx, 0)
    local text = ffi.string(duk.duk_to_string(ctx, 1))
    local el   = dom.getNodeById(id)
    if el then
        for i = #el, 1, -1 do
            table.remove(el, i)
        end
        if #text > 0 then
            el[1] = text
        end
        dom.markDirty(el)
    end
    return 0
end

dom.setAttribute = function(ctx)
    local id    = duk.duk_get_int(ctx, 0)
    local name  = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local value = ffi.string(duk.duk_to_string(ctx, 2))
    local el    = dom.getNodeById(id)
    if el then
        el.xarg = el.xarg or {}
        el.xarg[name] = value
        dom.markDirty(el)
    end
    return 0
end

dom.getAttribute = function(ctx)
    local id   = duk.duk_get_int(ctx, 0)
    local name = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local el   = dom.getNodeById(id)
    if el and el.xarg and el.xarg[name] ~= nil then
        duk.duk_push_string(ctx, tostring(el.xarg[name]))
    else
        duk.duk_push_null(ctx)
    end
    return 1
end

dom.removeAttribute = function(ctx)
    local id   = duk.duk_get_int(ctx, 0)
    local name = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local el   = dom.getNodeById(id)
    if el and el.xarg then
        el.xarg[name] = nil
        dom.markDirty(el)
    end
    return 0
end

dom.hasAttribute = function(ctx)
    local id   = duk.duk_get_int(ctx, 0)
    local name = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local el   = dom.getNodeById(id)
    duk.duk_push_boolean(ctx, (el and el.xarg and el.xarg[name] ~= nil) and 1 or 0)
    return 1
end

dom.classListAdd = function(ctx)
    local id        = duk.duk_get_int(ctx, 0)
    local className = ffi.string(duk.duk_to_string(ctx, 1))
    local el        = dom.getNodeById(id)
    if el then
        el.xarg = el.xarg or {}
        local classAttr = el.xarg.class or ""
        local classes = {}
        for word in classAttr:gmatch("%S+") do classes[word] = true end
        if not classes[className] then
            el.xarg.class = classAttr .. (classAttr ~= "" and " " or "") .. className
        end
        dom.markDirty(el)
    end
    return 0
end

dom.classListRemove = function(ctx)
    local id        = duk.duk_get_int(ctx, 0)
    local className = ffi.string(duk.duk_to_string(ctx, 1))
    local el        = dom.getNodeById(id)
    if el and el.xarg then
        local classAttr = el.xarg.class or ""
        local result = {}
        for word in classAttr:gmatch("%S+") do
            if word ~= className then table.insert(result, word) end
        end
        el.xarg.class = table.concat(result, " ")
        dom.markDirty(el)
    end
    return 0
end

dom.setStyleProp = function(ctx)
    local id    = duk.duk_get_int(ctx, 0)
    local prop  = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local value = ffi.string(duk.duk_to_string(ctx, 2))
    local el    = dom.getNodeById(id)
    if el then
        el.xarg = el.xarg or {}
        local decls = pcss.parse_inline_style(el.xarg.style or "")
        if value == "" then decls[prop] = nil else decls[prop] = value end
        local parts = {}
        for k, v in pairs(decls) do
            table.insert(parts, k .. ": " .. tostring(v))
        end
        el.xarg.style = table.concat(parts, "; ")
        dom.markDirty(el)
    end
    return 0
end

dom.getComputedStyleProp = function(ctx)
    local id   = duk.duk_get_int(ctx, 0)
    local prop = ffi.string(duk.duk_to_string(ctx, 1)):lower()
    local el   = dom.getNodeById(id)
    if el and el.style and el.style[prop] ~= nil then
        local v = el.style[prop]
        if type(v) == "table" and v.r then
            duk.duk_push_string(ctx, string.format("rgba(%d, %d, %d, %.2f)", v.r, v.g, v.b, (v.a or 255) / 255))
        else
            duk.duk_push_string(ctx, tostring(v))
        end
    else
        duk.duk_push_string(ctx, "")
    end
    return 1
end

dom.getBoundingClientRect = function(ctx)
    local id  = duk.duk_get_int(ctx, 0)
    local el  = dom.getNodeById(id)
    local dim = el and el.eid and layout.getelementdim(el.eid) or nil
    local x = dim and dim.minX or 0
    local y = dim and dim.minY or 0
    local w = dim and (dim.maxX - dim.minX) or 0
    local h = dim and (dim.maxY - dim.minY) or 0
    duk.duk_push_string(ctx, string.format('{"x":%.2f,"y":%.2f,"left":%.2f,"top":%.2f,"right":%.2f,"bottom":%.2f,"width":%.2f,"height":%.2f}', x, y, x, y, x + w, y + h, w, h))
    return 1
end

dom.canvasCmd = function(ctx)
    local id    = duk.duk_get_int(ctx, 0)
    local op    = ffi.string(duk.duk_to_string(ctx, 1))
    local x     = duk.duk_get_number(ctx, 2)
    local y     = duk.duk_get_number(ctx, 3)
    local w     = duk.duk_get_number(ctx, 4)
    local h     = duk.duk_get_number(ctx, 5)
    local cstr  = ffi.string(duk.duk_to_string(ctx, 6))
    local extra = ffi.string(duk.duk_to_string(ctx, 7))
    local el    = dom.getNodeById(id)
    if el then
        el.canvas_cmds = el.canvas_cmds or {}
        if op == "clearRect" then
            el.canvas_cmds = {}
        else
            table.insert(el.canvas_cmds, {
                op = op, x = x, y = y, w = w, h = h,
                x1 = x, y1 = y, x2 = w, y2 = h,
                color = csscolors.rgba_color(cstr) or { r = 0, g = 0, b = 0, a = 255 },
                text = extra,
            })
        end
        dom.markDirty(el)
    end
    return 0
end


--------------------------------------------------------------------------------
-- Lua DOM -> Duktape Sync & Live Query Bridge
-- Allows JS (document.getElementById, querySelector, document.forms, etc.)
-- to access every element parsed from HTML by Lua's xmlparser / htmldom.
--------------------------------------------------------------------------------
local function json_escape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\n", "\\n")
         :gsub("\r", "\\r")
         :gsub("\t", "\\t")
         :gsub("[%z\1-\31]", function(c) return string.format("\\u%04x", string.byte(c)) end)
    return '"' .. s .. '"'
end

local function ensure_node_id(node)
    if type(node) ~= "table" then return nil end
    if not node.id then
        local eid = node.eid
        if eid and (dom.elookup[eid] == nil or dom.elookup[eid] == node) then
            node.id = eid
        else
            if dom.generateNodeId then
                node.id = dom.generateNodeId()
            else
                dom.nodeid = (dom.nodeid or 0) + 1
                while dom.elookup and dom.elookup[dom.nodeid] ~= nil do
                    dom.nodeid = dom.nodeid + 1
                end
                node.id = dom.nodeid
            end
        end
    end
    dom.elookup[node.id] = node
    return node.id
end

local function serialize_node_json(node, parent_id)
    local nid = ensure_node_id(node)
    local tag = string.lower(tostring(node.label or "div"))
    local attrs_parts = {}
    if type(node.xarg) == "table" then
        for k, v in pairs(node.xarg) do
            if type(k) == "string" and k ~= "text" then
                table.insert(attrs_parts, json_escape(k:lower()) .. ":" .. json_escape(v))
            end
        end
    end
    local txt = ""
    if tag ~= "script" and tag ~= "style" and tag ~= "svg" then
        local tparts = {}
        for i = 1, #node do
            local c = node[i]
            if type(c) == "string" then
                table.insert(tparts, c)
            elseif type(c) == "table" and c.label == "text" and c.xarg and type(c.xarg.text) == "string" then
                table.insert(tparts, c.xarg.text)
            end
        end
        txt = table.concat(tparts, "")
        if #txt > 2048 then txt = txt:sub(1, 2048) end
    end
    return string.format(
        '{"id":%d,"tag":%s,"parentId":%s,"attrs":{%s},"text":%s}',
        nid,
        json_escape(tag),
        parent_id and tostring(parent_id) or "null",
        table.concat(attrs_parts, ","),
        json_escape(txt)
    )
end

dom.getDocumentTree = function(ctx)
    local items = {}
    local function walk(node, parent_id)
        if type(node) ~= "table" then return end
        local cur_pid = parent_id
        if type(node.label) == "string" and node.label ~= "text" then
            local nid = ensure_node_id(node)
            table.insert(items, serialize_node_json(node, parent_id))
            cur_pid = nid
        end
        for i = 1, #node do
            local child = node[i]
            if type(child) == "table" then
                walk(child, cur_pid)
            end
        end
    end
    if dom.xmldoc then
        walk(dom.xmldoc, nil)
    end
    duk.duk_push_string(ctx, "[" .. table.concat(items, ",") .. "]")
    return 1
end

dom.findElementById = function(ctx)
    local raw_id = duk.duk_to_string(ctx, 0)
    local target = (type(raw_id) == "string") and raw_id or (raw_id ~= nil and ffi.string(raw_id) or "")
    local found = nil
    local function walk(node)
        if found or type(node) ~= "table" then return end
        if type(node.label) == "string" and node.label ~= "text" and node.xarg and node.xarg.id == target then
            found = node
            return
        end
        for i = 1, #node do
            if type(node[i]) == "table" then walk(node[i]) end
            if found then return end
        end
    end
    if dom.xmldoc then walk(dom.xmldoc) end
    if found then
        local pid = (found.parent and type(found.parent.label) == "string") and ensure_node_id(found.parent) or nil
        duk.duk_push_string(ctx, serialize_node_json(found, pid))
    else
        duk.duk_push_null(ctx)
    end
    return 1
end

dom.querySelectorAllBridge = function(ctx)
    local raw_sel = duk.duk_to_string(ctx, 0)
    local sel = (type(raw_sel) == "string") and raw_sel or (raw_sel ~= nil and ffi.string(raw_sel) or "")
    local items = {}
    if #sel > 0 and dom.query_selector_all then
        local ok, matches = pcall(dom.query_selector_all, sel)
        if ok and type(matches) == "table" then
            for _, node in ipairs(matches) do
                if type(node) == "table" and type(node.label) == "string" and node.label ~= "text" then
                    local pid = (node.parent and type(node.parent.label) == "string") and ensure_node_id(node.parent) or nil
                    table.insert(items, serialize_node_json(node, pid))
                end
            end
        end
    end
    duk.duk_push_string(ctx, "[" .. table.concat(items, ",") .. "]")
    return 1
end

dom.getDocumentUrl = function(ctx)
    duk.duk_push_string(ctx, tostring(dom.base_url or ""))
    return 1
end

return dom
