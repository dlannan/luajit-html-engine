--------------------------------------------------------------------------------
-- Expanded Sokol GP + Duktape + LuaJIT Browser Host Application
-- Fixes:
--   * Cross-platform idle yield (Win32 Sleep vs POSIX usleep)
--   * browser.final now destroys `self.jsctx` instead of undefined `jsctx`
-- Adds:
--   * Full navigation history stack (navigate, back, forward, reload)
--   * Inline & external <script> execution via dom.js_runner
--   * Lua -> Duktape DOM event dispatching wired to htmlevents.js_dispatcher
--   * Loads expanded Web API shims: console, storage, fetch/Promise, DOM3, timers/rAF, XHR
--------------------------------------------------------------------------------
package.path = package.path .. ";../../?.lua"
local dirtools = require("tools.vfs.dirtools").init("luajit%-html%-engine")
require("lua.pretty-print")

local sapp   = require("sokol_app")
sgp          = require("sokol_gp")
sg           = sgp
sgl          = sgp
fs           = sgp

local slib       = require("sokol_libs")
local duk        = require("duktape")
local events     = require("projects.browser.events")
local ljdom      = require("projects.browser.jsapi.lj_dom")
local jsapi      = require("projects.browser.jsapi.lj_jsapi")
local htmlr      = require("engine.libs.htmlrenderer")
local htmle      = require("engine.libs.htmlelements")
local htmldom    = require("engine.libs.htmldom")
local htmlevents = require("engine.libs.htmlevents")
local htmlnet    = require("engine.libs.htmlnet")
local rapi       = require("engine.libs.htmlrender-api")
local cron       = require("cron")
local ffi        = require("ffi")
local tinsert    = table.insert

-- Cross-platform micro-sleep (fixes Linux/macOS crash on Win32 Sleep)
if ffi.os == "Windows" then
    ffi.cdef[[ void Sleep(uint32_t ms); ]]
else
    ffi.cdef[[ int usleep(unsigned int usec); ]]
end

local function idle_sleep_ms(ms)
    if ffi.os == "Windows" then
        ffi.C.Sleep(ms)
    else
        ffi.C.usleep(ms * 1000)
    end
end

local browser = {
    requests     = {},
    messages     = {},
    timers       = {},
    timers_count = 0,
    history      = {},
    history_idx  = 0,
    current_url  = "",
    show_chrome  = true,
    chrome_h     = 36,
}

function runTimers()
    if not browser.jsctx then return end
    jsapi.duk_safe_eval(browser.jsctx, "if (typeof runTimers === 'function') runTimers();", "timers_tick")
end

browser.send_message = function(src, dst, msg)
    tinsert(browser.messages, { src = src, dst = dst, msg = msg })
end

--------------------------------------------------------------------------------
-- Navigation & Session History (navigate, back, forward, reload)
--------------------------------------------------------------------------------
browser.navigate = function(self, url, push_history)
    if not url or url == "" then return end
    local resolved = htmlnet.resolve_url(self.current_url, url)
    self.current_url = resolved
    if push_history ~= false then
        -- Truncate forward history
        while #self.history > self.history_idx do
            table.remove(self.history)
        end
        tinsert(self.history, resolved)
        self.history_idx = #self.history
    end
    print("[Browser] Navigating to: " .. resolved)
    htmle.dirty = true
    htmlr.load(self, resolved)
end

browser.back = function(self)
    if self.history_idx > 1 then
        self.history_idx = self.history_idx - 1
        self:navigate(self.history[self.history_idx], false)
    end
end

browser.forward = function(self)
    if self.history_idx < #self.history then
        self.history_idx = self.history_idx + 1
        self:navigate(self.history[self.history_idx], false)
    end
end

browser.reload = function(self)
    if self.current_url ~= "" then
        htmlnet.clear_cache()
        self:navigate(self.current_url, false)
    end
end

--------------------------------------------------------------------------------
-- Minimal Top Browser Chrome (URL bar + title indicator)
--------------------------------------------------------------------------------
local function draw_chrome(self, w)
    if not self.show_chrome then return end
    rapi.draw_screen_rect_filled(0, 0, w, self.chrome_h, { r = 241, g = 245, b = 249, a = 255 })
    rapi.draw_screen_rect_filled(0, self.chrome_h - 1, w, 1, { r = 203, g = 213, b = 225, a = 255 })
    local header_txt = string.format("%s  -  %s", htmldom.title or "LuaJIT Browser", self.current_url)
    rapi.draw_screen_text(14, 11, header_txt, 13, { r = 15, g = 23, b = 42, a = 255 })
end

--------------------------------------------------------------------------------
browser.init = function(self)
    slib.stm_setup()
    self.buttons   = { 0, 0, 0 }
    self.renderCtx = {}
    self.actions   = {}
    self.mouse     = { x = 0, y = 0, wheel = 0, buttons = {} }

    rapi.setup(self)
    events.dpi_scale = sapp.sapp_dpi_scale()

    local w = sapp.sapp_widthf()
    local h = sapp.sapp_heightf()
    local top_off = self.show_chrome and (self.chrome_h + 12) or 12
    htmlr.rendersize(w - 40, h - top_off - 20)

    -- Setup Duktape JS heap & expanded Web API shims
    self.jsctx = duk.duk_create_heap(nil, nil, nil, nil, duck_checkerr)
    ljdom.register_bridge(self.jsctx, self)
    jsapi.register(self.jsctx, self)

    local shims = {
        "projects/browser/data/js/cbor.min.js",
        "projects/browser/data/js/shims/console.js",
        "projects/browser/data/js/shims/storage.js",
        "projects/browser/data/js/shims/luajit.js",
        "projects/browser/data/js/errordebug.js",
        "projects/browser/data/js/shims/dom.js",
        "projects/browser/data/js/shims/timers.js",
        "projects/browser/data/js/shims/xhr.js",
        "projects/browser/data/js/shims/fetch.js",
        "projects/browser/data/js/zepto.js",
        "projects/browser/data/js/htmlparser.js",
    }
    for _, shim_path in ipairs(shims) do
        jsapi.duk_compile_filename(self.jsctx, shim_path)
    end

    -- Wire <script> runner & interactive navigation/events
    htmldom.js_runner = function(code, filename)
        jsapi.duk_safe_eval(self.jsctx, code, filename)
    end
    htmlevents.on_navigate = function(href)
        self:navigate(href, true)
    end
    htmlevents.js_dispatcher = function(node_id, ev)
        if not self.jsctx then return end
        local code = string.format(
            "if (typeof _lj_dispatchFromLua === 'function') _lj_dispatchFromLua(%d, %q, %.2f, %.2f);",
            node_id, ev.type, ev.clientX or 0, ev.clientY or 0
        )
        jsapi.duk_safe_eval(self.jsctx, code, "lua_event_bridge")
    end

    -- Load default compliance showcase page
    --self:navigate("projects/browser/data/html/sample01.html", true) -- swap path to test sample02-forms.html or tests/*.html
    self:navigate("projects/browser/data/html/tests/compliance-01-html5-semantic.html", true)
end

browser.final = function(self)
    if self.jsctx then
        duk.duk_destroy_heap(self.jsctx)
        self.jsctx = nil
    end
end

browser.update = function(self, dt)
    local w = sapp.sapp_widthf()
    local h = sapp.sapp_heightf()
    local top_off = self.show_chrome and (self.chrome_h + 12) or 12
    htmlr.rendersize(w - 40, h - top_off - 20)

    rapi.start(self)
    draw_chrome(self, w)
    htmlr.render({ left = 20, top = top_off })
    rapi.finish(self)

    -- Tick requestAnimationFrame callbacks
    if self.jsctx and self.ready then
        jsapi.duk_safe_eval(self.jsctx, "if (typeof _lj_runRAF === 'function') _lj_runRAF();", "raf_tick")
    end
    events.process()
end

browser.check_requests = function(self)
    for _, v in pairs(self.requests) do
        ljdom.load_url_cb(v.url)
    end
end

browser.check_messages = function(self)
    runTimers()
end

browser.on_input = function(self, event)
    events.add_event(event)
end

local function update_fetch()
    if browser.ready == nil or browser.jsctx == nil then return end
    browser:check_messages()
    browser:check_requests()
end

local function init()
    local desc = ffi.new("sg_desc[1]")
    desc[0].environment = slib.sglue_environment()
    desc[0].logger.func = slib.slog_func
    desc[0].disable_validation = false
    sg.sg_setup(desc)

    local sgpdesc = ffi.new("sgp_desc[1]")
    ffi.fill(sgpdesc, ffi.sizeof("sgp_desc"))
    sgp.sgp_setup(sgpdesc)

    local sgldesc = ffi.new("sgl_desc_t[1]")
    sgl.sgl_setup(sgldesc)

    browser:init()
    browser.tick_fetch = cron.every(0.05, update_fetch)
end

local function input(event) browser:on_input(event) end

local function frame()
    local w = sapp.sapp_widthf()
    local h = sapp.sapp_heightf()
    local t = sapp.sapp_frame_duration()

    sgp.sgp_begin(w, h)
    sgp.sgp_viewport(0, 0, w, h)

    sgl.sgl_defaults()
    sgl.sgl_matrix_mode_projection()
    sgl.sgl_ortho(0.0, w, h, 0.0, -1.0, 1.0)

    sgp.sgp_set_color(1, 1, 1, 1.0)
    sgp.sgp_clear()

    browser:update(t)

    local pass = ffi.new("sg_pass[1]")
    pass[0].swapchain = slib.sglue_swapchain()
    pass[0].action.colors[0].load_action = sg.SG_LOADACTION_CLEAR
    pass[0].action.colors[0].clear_value.r = 1.0
    pass[0].action.colors[0].clear_value.g = 1.0
    pass[0].action.colors[0].clear_value.b = 1.0
    pass[0].action.colors[0].clear_value.a = 1.0

    sg.sg_begin_pass(pass)
    sgp.sgp_flush()
    sgp.sgp_end()
    sgl.sgl_draw()
    sgp.sg_end_pass()
    sg.sg_commit()

    browser.tick_fetch:update(t)
    idle_sleep_ms(1)
end

local function cleanup()
    browser:final()
    sgp.sgp_shutdown()
    sg.sg_shutdown()
end

local app_desc = ffi.new("sapp_desc[1]")
app_desc[0].init_cb           = init
app_desc[0].frame_cb          = frame
app_desc[0].cleanup_cb        = cleanup
app_desc[0].event_cb          = input
app_desc[0].width             = 1440
app_desc[0].height            = 900
app_desc[0].window_title      = "LuaJIT HTML Engine"
app_desc[0].fullscreen        = false
app_desc[0].icon.sokol_default = true
app_desc[0].logger.func       = slib.slog_func
sapp.sapp_run(app_desc)
