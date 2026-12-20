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

return dom
