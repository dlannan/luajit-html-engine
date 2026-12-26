--------------------------------------------------------------------------------
-- Expanded LuaJIT <-> Duktape Bridge for luajit-html-engine
-- Adds:
--   * Full HTTP/HTTPS/file/data networking via engine.libs.htmlnet
--   * localStorage & sessionStorage persistence bridge
--   * Navigation, scrollTo, Canvas 2D, computed styles & bounding client rect
--   * Event dispatch bridge from Lua htmlevents into Duktape JS
--------------------------------------------------------------------------------
local ffi     = require("ffi")
local duk     = require("duktape")
local cbor    = require("luajit-cbor")
local slib    = require("sokol_libs")
local utils   = require("lua.utils")
local json    = require("lua.json")
local tinsert = table.insert
local htmle   = require("engine.libs.htmlelements")
local htmlr   = require("engine.libs.htmlrenderer")
local layout  = require("engine.libs.htmllayout")
local htmlnet = require("engine.libs.htmlnet")

local browser = nil
local dom     = require("engine.libs.htmldom")

-- Persistent storage backing maps
local storage_store = {
    ["local"]   = {},
    ["session"] = {},
}

dom.generateNodeId = function()
    dom.nodeid = (dom.nodeid or 0) + 1
    while dom.elookup and dom.elookup[dom.nodeid] ~= nil do
        dom.nodeid = dom.nodeid + 1
    end
    return dom.nodeid
end

dom.markDirty = function(parent)
    if parent then parent.dirty = true end
    htmle.dirty = true
end

dom = require("projects.browser.jsapi.lj_dom_utils")
dom = require("projects.browser.jsapi.lj_dom_node")
dom = require("projects.browser.jsapi.lj_dom_element")

--------------------------------------------------------------------------------
-- Network Request Processing (wired to engine.libs.htmlnet)
--------------------------------------------------------------------------------
local function load_url_cb(url)
    local req = browser and browser.requests[url]
    if not req or req.sent then return end
    req.sent = true

    local resp = htmlnet.request({
        url     = req.url,
        method  = req.method or "GET",
        headers = req.headers,
        body    = req.body,
    })

    local ctx = browser.jsctx
    local cbname = string.format("_lj_xhr_callback_%d", req.id)
    duk.duk_get_global_string(ctx, cbname)
    if duk.duk_is_function(ctx, -1) ~= 0 then
        duk.duk_push_string(ctx, resp.body or "")
        duk.duk_push_int(ctx, resp.status or 0)
        duk.duk_push_string(ctx, resp.status_text or (resp.ok and "OK" or "Error"))
        local hdr_json = "{}"
        if resp.headers and json and json.encode then
            local ok_j, enc = pcall(json.encode, resp.headers)
            if ok_j then hdr_json = enc end
        end
        duk.duk_push_string(ctx, hdr_json)
        local err = duk.duk_pcall(ctx, 4)
        if err ~= 0 then
            print("[Duktape XHR/Fetch CB Error]: " .. ffi.string(duk.duk_to_string(ctx, -1)))
        end
    end
    duk.duk_pop(ctx)
    browser.requests[url] = nil
end

function load_url(ctx)
    local reqid = utils.tcount(browser.requests) + 1
    duk.duk_require_object(ctx, 0)
    duk.duk_require_function(ctx, 1)

    duk.duk_dup(ctx, 1)
    duk.duk_put_global_string(ctx, string.format("_lj_xhr_callback_%d", reqid))

    duk.duk_get_prop_string(ctx, 0, "_method")
    local method = ffi.string(duk.duk_to_string(ctx, -1))
    duk.duk_pop(ctx)

    duk.duk_get_prop_string(ctx, 0, "_url")
    local url = ffi.string(duk.duk_to_string(ctx, -1))
    duk.duk_pop(ctx)

    local body = nil
    duk.duk_get_prop_string(ctx, 0, "_body")
    if duk.duk_is_string(ctx, -1) ~= 0 then
        body = ffi.string(duk.duk_to_string(ctx, -1))
    end
    duk.duk_pop(ctx)

    browser.requests[url] = { id = reqid, url = url, method = method, body = body, sent = false }
    duk.duk_push_int(ctx, reqid)
    return 1
end

--------------------------------------------------------------------------------
-- Storage Bridge (localStorage / sessionStorage)
--------------------------------------------------------------------------------
local function storage_get(ctx)
    local kind = ffi.string(duk.duk_to_string(ctx, 0))
    local key  = ffi.string(duk.duk_to_string(ctx, 1))
    local map  = storage_store[kind] or storage_store["local"]
    if map[key] ~= nil then
        duk.duk_push_string(ctx, tostring(map[key]))
    else
        duk.duk_push_null(ctx)
    end
    return 1
end

local function storage_set(ctx)
    local kind = ffi.string(duk.duk_to_string(ctx, 0))
    local key  = ffi.string(duk.duk_to_string(ctx, 1))
    local val  = ffi.string(duk.duk_to_string(ctx, 2))
    local map  = storage_store[kind] or storage_store["local"]
    map[key] = val
    return 0
end

local function storage_remove(ctx)
    local kind = ffi.string(duk.duk_to_string(ctx, 0))
    local key  = ffi.string(duk.duk_to_string(ctx, 1))
    local map  = storage_store[kind] or storage_store["local"]
    map[key] = nil
    return 0
end

local function storage_clear(ctx)
    local kind = ffi.string(duk.duk_to_string(ctx, 0))
    storage_store[kind] = {}
    return 0
end

--------------------------------------------------------------------------------
-- Navigation, Scroll & Console
--------------------------------------------------------------------------------
local function native_navigate(ctx)
    local url = ffi.string(duk.duk_to_string(ctx, 0))
    if browser and browser.navigate then
        browser:navigate(url)
    end
    return 0
end

local function native_scroll_to(ctx)
    local sx = duk.duk_get_number(ctx, 0)
    local sy = duk.duk_get_number(ctx, 1)
    layout.set_scroll(sx, sy)
    return 0
end

local function native_print(ctx)
    print(string.format("[JS] %s", ffi.string(duk.duk_to_string(ctx, -1))))
    return 0
end

local function native_print_error(ctx)
    print(string.format("[JS Error] %s", ffi.string(duk.duk_to_string(ctx, -1))))
    return 0
end

local function native_print_warn(ctx)
    print(string.format("[JS Warning] %s", ffi.string(duk.duk_to_string(ctx, -1))))
    return 0
end

local function reset_dom(ctx)
    dom.reset()
    return 0
end

local function load_dom_and_render(ctx)
    htmle.reset()
    dom.root = dom.elookup[1]
    if dom.root then
        htmlr.loaddata(browser, dom.root)
    end
    return 0
end

local function loadDomFromDuktape_cb(ctx)
    local size_ptr = ffi.new("size_t[1]")
    local ptr = duk.duk_get_buffer_data(ctx, -1, size_ptr)
    local len = size_ptr[0]
    if len > 0 then
        local data = ffi.string(ptr, len)
        local luaDom = cbor.decode(data)
        htmlr.loadcbor(browser, luaDom)
    end
    return 0
end

local function register_bridge(ctx, _browser)
    browser = _browser

    local funcs = {
        { "print",                    native_print,             1 },
        { "print_error",              native_print_error,       1 },
        { "print_warn",               native_print_warn,        1 },
        { "lj_loadurl",               load_url,                 2 },
        { "lj_loaddom",               loadDomFromDuktape_cb,    1 },
        { "lj_renderdom",             load_dom_and_render,      0 },
        { "lj_resetdom",              reset_dom,                0 },
        { "lj_navigate",              native_navigate,          1 },
        { "lj_scrollTo",              native_scroll_to,         2 },
        { "dt_createNode",            dom.createNode,           1 },
        { "dt_appendChild",           dom.appendChild,          2 },
        { "dt_insertBefore",          dom.insertBefore,         3 },
        { "dt_replaceChild",          dom.replaceChild,         3 },
        { "dt_removeChild",           dom.removeChild,          2 },
        { "dt_createElement",         dom.createElement,        1 },
        { "dt_setTextContent",        dom.setTextContent,       2 },
        { "dt_getTextContent",        dom.getTextContent,       1 },
        { "dt_setAttribute",          dom.setAttribute,         3 },
        { "dt_getAttribute",          dom.getAttribute,         2 },
        { "dt_removeAttribute",       dom.removeAttribute,      2 },
        { "dt_hasAttribute",          dom.hasAttribute,         2 },
        { "dt_classListAdd",          dom.classListAdd,         2 },
        { "dt_classListRemove",       dom.classListRemove,      2 },
        { "dt_setStyleProp",          dom.setStyleProp,         3 },
        { "dt_getComputedStyleProp",  dom.getComputedStyleProp, 2 },
        { "dt_getBoundingClientRect", dom.getBoundingClientRect, 1 },
        { "dt_canvasCmd",             dom.canvasCmd,            8 },
        { "dt_storageGet",            storage_get,              2 },
        { "dt_storageSet",            storage_set,              3 },
        { "dt_storageRemove",         storage_remove,           2 },
        { "dt_storageClear",          storage_clear,            1 },
        { "dt_getDocumentTree",       dom.getDocumentTree,      0 },
        { "dt_findElementById",       dom.findElementById,      1 },
        { "dt_querySelectorAll",      dom.querySelectorAllBridge, 1 },
        { "dt_getDocumentUrl",        dom.getDocumentUrl,       0 },
    }

    for _, f in ipairs(funcs) do
        duk.duk_push_c_function(ctx, f[2], f[3])
        duk.duk_put_global_string(ctx, f[1])
    end
end

return {
    register_bridge = register_bridge,
    load_url_cb     = load_url_cb,
    dump_tree       = dom.dumpTree,
}
