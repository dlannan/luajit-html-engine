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
    requests       = {},
    messages       = {},
    timers         = {},
    timers_count   = 0,
    history        = {},
    history_idx    = 0,
    current_url    = "",
    home_url       = "projects/browser/data/html/index.html",
    show_chrome    = true,
    chrome_h       = 38,
    chrome_hover   = nil,
    chrome_pressed = nil,
}

local CHROME_BUTTONS = {
    { id = "back",   x = 10,  y = 6, w = 60, h = 26, label = "< Back" },
    { id = "fwd",    x = 76,  y = 6, w = 56, h = 26, label = "Fwd >"  },
    { id = "reload", x = 138, y = 6, w = 62, h = 26, label = "Reload" },
    { id = "home",   x = 206, y = 6, w = 56, h = 26, label = "Home"   },
}

function runTimers()
    if not browser.jsctx then return end
    jsapi.duk_safe_eval(browser.jsctx, "if (typeof runTimers === 'function') runTimers();", "timers_tick")
end

browser.send_message = function(src, dst, msg)
    tinsert(browser.messages, { src = src, dst = dst, msg = msg })
end

--------------------------------------------------------------------------------
-- Navigation & Session History (navigate, back, forward, reload, home)
--------------------------------------------------------------------------------
browser.navigate = function(self, url, push_history, is_resolved)
    if not url or url == "" then return end
    local resolved = (is_resolved or push_history == false)
        and url
        or htmlnet.resolve_url(self.current_url, url)
    self.current_url = resolved
    if push_history ~= false then
        -- Truncate forward history
        while #self.history > self.history_idx do
            table.remove(self.history)
        end
        if self.history[self.history_idx] ~= resolved then
            tinsert(self.history, resolved)
            self.history_idx = #self.history
        end
    end
    print("[Browser] Navigating to: " .. resolved)
    htmle.dirty = true
    htmlr.load(self, resolved)
end

browser.back = function(self)
    if self.history_idx > 1 then
        self.history_idx = self.history_idx - 1
        self:navigate(self.history[self.history_idx], false, true)
    end
end

browser.forward = function(self)
    if self.history_idx < #self.history then
        self.history_idx = self.history_idx + 1
        self:navigate(self.history[self.history_idx], false, true)
    end
end

browser.reload = function(self)
    if self.current_url ~= "" then
        htmlnet.clear_cache()
        self:navigate(self.current_url, false, true)
    end
end

browser.home = function(self)
    if self.home_url and self.home_url ~= "" then
        self:navigate(self.home_url, true, true)
    end
end

--------------------------------------------------------------------------------
-- Interactive Top Browser Chrome (Back / Forward / Reload / Home + URL Bar)
--------------------------------------------------------------------------------
local function is_chrome_btn_enabled(self, id)
    if id == "back" then return self.history_idx > 1 end
    if id == "fwd"  then return self.history_idx < #self.history end
    return true
end

local function hit_test_chrome(self, x, y)
    if not self.show_chrome or y > self.chrome_h then return nil end
    for _, btn in ipairs(CHROME_BUTTONS) do
        if x >= btn.x and x <= (btn.x + btn.w) and y >= btn.y and y <= (btn.y + btn.h) then
            return btn.id
        end
    end
    return nil
end

local function draw_chrome(self, w)
    if not self.show_chrome then return end
    -- Toolbar backdrop & bottom divider
    rapi.draw_screen_rect_filled(0, 0, w, self.chrome_h, { r = 241, g = 245, b = 249, a = 255 })
    rapi.draw_screen_rect_filled(0, self.chrome_h - 1, w, 1, { r = 203, g = 213, b = 225, a = 255 })

    -- Navigation buttons
    for _, btn in ipairs(CHROME_BUTTONS) do
        local enabled = is_chrome_btn_enabled(self, btn.id)
        local hovered = enabled and (self.chrome_hover == btn.id)
        local pressed = enabled and (self.chrome_pressed == btn.id)
        local bg
        if not enabled then
            bg = { r = 226, g = 232, b = 240, a = 255 }
        elseif pressed then
            bg = { r = 191, g = 219, b = 254, a = 255 }
        elseif hovered then
            bg = { r = 219, g = 234, b = 254, a = 255 }
        else
            bg = { r = 255, g = 255, b = 255, a = 255 }
        end
        local fg = enabled and { r = 15, g = 23, b = 42, a = 255 } or { r = 148, g = 163, b = 184, a = 255 }
        local bdr = hovered and { r = 37, g = 99, b = 235, a = 255 } or { r = 203, g = 213, b = 225, a = 255 }

        rapi.draw_screen_rect_filled(btn.x - 1, btn.y - 1, btn.w + 2, btn.h + 2, bdr)
        rapi.draw_screen_rect_filled(btn.x, btn.y, btn.w, btn.h, bg)
        rapi.draw_screen_text(btn.x + 8, btn.y + 6, btn.label, 12, fg)
    end

    -- URL & Title bar
    local url_x = 272
    local url_w = math.max(120, w - url_x - 12)
    rapi.draw_screen_rect_filled(url_x - 1, 5, url_w + 2, 28, { r = 203, g = 213, b = 225, a = 255 })
    rapi.draw_screen_rect_filled(url_x, 6, url_w, 26, { r = 255, g = 255, b = 255, a = 255 })
    local header_txt = string.format("%s  —  %s", htmldom.title or "LuaJIT Browser", self.current_url)
    rapi.draw_screen_text(url_x + 10, 12, header_txt, 13, { r = 15, g = 23, b = 42, a = 255 })
end

--------------------------------------------------------------------------------
browser.init = function(self)
    slib.stm_setup()
    self.buttons   = { 0, 0, 0 }
    self.renderCtx = {}
    self.actions   = {}
    self.mouse     = { x = 0, y = 0, wheel = 0, buttons = {} }

    rapi.setup(self)
    -- sgp_begin(sapp_widthf(), sapp_heightf()) renders in framebuffer pixels,
    -- matching Sokol's ev.mouse_x / ev.mouse_y directly (keep dpi_scale = 1.0).
    events.dpi_scale = 1.0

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

    -- Wire DOM sync hook & <script> runner + interactive navigation/events
    htmldom.on_before_scripts = function(url, frame)
        if not self.jsctx then return end
        local vw = (frame and frame.width) or sapp.sapp_widthf() or 1280
        local vh = (frame and frame.height) or sapp.sapp_heightf() or 720
        local code = string.format(
            "if (typeof _lj_syncDocument === 'function') _lj_syncDocument(%q, %.0f, %.0f);",
            tostring(url or self.current_url or ""):gsub("[\r\n]", ""), vw, vh
        )
        jsapi.duk_safe_eval(self.jsctx, code, "lua_dom_sync")
    end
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
    self:navigate(self.home_url, true, true) -- index.html test hub (swap path to open any page directly)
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
    local etype = tonumber(event.type)
    if etype == tonumber(sg.SAPP_EVENTTYPE_MOUSE_MOVE) then
        self.mouse.x = event.mouse_x
        self.mouse.y = event.mouse_y
        self.chrome_hover = hit_test_chrome(self, event.mouse_x, event.mouse_y)
        if self.show_chrome and event.mouse_y <= self.chrome_h then
            htmlevents.update_hover(nil, event.mouse_x, event.mouse_y)
            return
        end
    elseif etype == tonumber(sg.SAPP_EVENTTYPE_MOUSE_DOWN) and event.mouse_button == sg.SAPP_MOUSEBUTTON_LEFT then
        if self.show_chrome and event.mouse_y <= self.chrome_h then
            local btn_id = hit_test_chrome(self, event.mouse_x, event.mouse_y)
            if btn_id and is_chrome_btn_enabled(self, btn_id) then
                self.chrome_pressed = btn_id
            end
            return
        end
    elseif etype == tonumber(sg.SAPP_EVENTTYPE_MOUSE_UP) and event.mouse_button == sg.SAPP_MOUSEBUTTON_LEFT then
        if self.chrome_pressed then
            local pressed_id = self.chrome_pressed
            self.chrome_pressed = nil
            local over_id = hit_test_chrome(self, event.mouse_x, event.mouse_y)
            if over_id == pressed_id and is_chrome_btn_enabled(self, pressed_id) then
                if pressed_id == "back" then
                    self:back()
                elseif pressed_id == "fwd" then
                    self:forward()
                elseif pressed_id == "reload" then
                    self:reload()
                elseif pressed_id == "home" then
                    self:home()
                end
            end
            return
        end
    elseif etype == tonumber(sg.SAPP_EVENTTYPE_KEY_DOWN) then
        local kc = tonumber(event.key_code) or 0
        local mods = tonumber(event.modifiers) or 0
        local has_alt = (0 ~= bit.band(mods, sg.SAPP_MODIFIER_ALT))
        if has_alt and kc == 263 then -- Alt + Left
            self:back()
            return
        elseif has_alt and kc == 262 then -- Alt + Right
            self:forward()
            return
        elseif kc == 294 then -- F5
            self:reload()
            return
        end
    end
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
app_desc[0].window_title      = "LuaJIT HTML Engine — Expanded Browser"
app_desc[0].fullscreen        = false
app_desc[0].icon.sokol_default = true
app_desc[0].logger.func       = slib.slog_func
sapp.sapp_run(app_desc)
