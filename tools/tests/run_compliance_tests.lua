--------------------------------------------------------------------------------
-- Expanded Headless Compliance & Regression Test Suite for luajit-html-engine
-- Run with: luajit tools/tests/run_compliance_tests.lua
--
-- Covers 13 compliance domains:
--   1. HTML5 Entities (named, decimal, hex, astral UTF-8)
--   2. HTML5 Tokenizer & Tree Builder (void, auto-close, comments, CDATA, raw text)
--   3. CSS Color Level 4 (hex3/4/6/8, rgb/rgba legacy & space-alpha, hsl/hsla, named)
--   4. CSS Values, Units & calc() (px/em/rem/%/vw/vh/pt/in, precedence, nesting)
--   5. CSS3 Selectors & W3C Specificity (combinators, attrs, nth-child, :not, states)
--   6. CSS3 Cascade, @media, @keyframes, !important & Custom Properties (var())
--   7. CSS Flexbox Level 1 Solver (row/col/reverse/wrap/order/grow/shrink/justify/align)
--   8. CSS Grid Level 1 Solver (repeat, fr, minmax, spans, row/col gaps, auto-placement)
--   9. W3C DOM Level 3 Events (capture/target/bubble, stopPropagation, preventDefault)
--  10. Networking, URL Resolution & VFS (htmlnet + dirtools)
--  11. Headless DOM + Layout + Interactive Mouse/Slider/Form/Keyboard Suite
--  12. Stacking Order, Painter's Algorithm & Scroll-Adjusted Hit-Testing
--  13. Full-Page Multi-Frame Render Regression Suite (all 24 HTML test documents)
--------------------------------------------------------------------------------
package.path = "./?.lua;./lua/?.lua;./lua/net/?.lua;./engine/?.lua;" .. package.path

local passed, failed = 0, 0
local suite_name = ""

local function suite(title)
    suite_name = title
    print(string.format("\n--- %s ---", title))
end

local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        print(string.format("[PASS] %s", name))
    else
        failed = failed + 1
        print(string.format("[FAIL] [%s] %s :: %s", suite_name, name, tostring(detail or "")))
    end
end

local entities    = require("engine.libs.htmlentities")
local xmlp        = require("engine.libs.xmlparser")
local csscolors   = require("engine.libs.styles.csscolors")
local cssunits    = require("engine.libs.styles.cssunits")
local cssselector = require("engine.libs.styles.cssselector")
local cssparse    = require("lua.cssparse")
local layout_flex = require("engine.libs.layout_flex")
local layout_grid = require("engine.libs.layout_grid")
local htmlevents  = require("engine.libs.htmlevents")
local htmlnet     = require("engine.libs.htmlnet")
local dirtools    = require("tools.vfs.dirtools")

--------------------------------------------------------------------------------
-- 1. HTML5 Entities
--------------------------------------------------------------------------------
suite("1. HTML5 Entities")
check("Named, decimal & hex entities",
    entities.decode("&lt;a&gt; &amp; &quot;hi&quot; &#65; &#x42; &copy; &euro;") == '<a> & "hi" A B \194\169 \226\130\172')
check("Typographic & arrow entities (&mdash;, &ndash;, &bull;, &rarr;, &nbsp;)",
    entities.decode("&mdash;&ndash;&bull;&rarr;") == "\226\128\148\226\128\147\226\128\162\226\134\146")
check("Unknown entity left intact without crashing",
    entities.decode("a &notarealentity; b") == "a &notarealentity; b")

--------------------------------------------------------------------------------
-- 2. HTML5 Tokenizer & Tree Builder
--------------------------------------------------------------------------------
suite("2. HTML5 Tokenizer & Tree Builder")
local doc = xmlp.parse([[<!DOCTYPE html>
<html>
  <!-- multi-line
       HTML5 comment -->
  <head><meta charset=utf-8><title>Hi &amp; Bye</title></head>
  <body>
    <p>Para 1
    <p>Para 2 <input type=checkbox checked disabled><hr>
    <ul><li>One<li>Two</ul>
    <script>if (1 < 2 && 3 > 1) { var x = "<div>"; }</script>
    <style>.a > .b { color: red; }</style>
    <textarea>raw <b>text</b> &amp; more</textarea>
  </body>
</html>]])
check("Handles DOCTYPE, multi-line comments, void tags & head/body structure",
    doc[1] and doc[1].label == "html" and doc[1][1].label == "head" and doc[1][2].label == "body")

local body = doc[1][2]
local p_count, ul_node, script_node, style_node, ta_node, input_node = 0, nil, nil, nil, nil, nil
for i = 1, #body do
    local c = body[i]
    if type(c) == "table" then
        if c.label == "p" then
            p_count = p_count + 1
            for j = 1, #c do
                if type(c[j]) == "table" and c[j].label == "input" then input_node = c[j] end
            end
        elseif c.label == "ul" then ul_node = c
        elseif c.label == "script" then script_node = c
        elseif c.label == "style" then style_node = c
        elseif c.label == "textarea" then ta_node = c
        end
    end
end
check("Optional end-tag auto-closing for sibling <p> and <li>",
    p_count == 2 and ul_node and #ul_node == 2 and ul_node[1].label == "li" and ul_node[2].label == "li")
check("Boolean & unquoted attributes parsed cleanly",
    input_node and input_node.xarg.type == "checkbox" and input_node.xarg.checked ~= nil and input_node.xarg.disabled ~= nil)
check("Raw-text <script> preserves <, >, and embedded tag strings",
    script_node and type(script_node[1]) == "string" and script_node[1]:find("<div>", 1, true) ~= nil)
check("Raw-text <style> preserves child combinator >",
    style_node and type(style_node[1]) == "string" and style_node[1]:find(".a > .b", 1, true) ~= nil)
check("Raw-text <textarea> preserves inner angle brackets",
    ta_node and type(ta_node[1]) == "string" and ta_node[1]:find("<b>text</b>", 1, true) ~= nil)

local malformed = xmlp.parse("<div><span>unclosed text")
check("Resilient EOF recovery on unclosed tags",
    malformed[1] and malformed[1].label == "div" and malformed[1][1] and malformed[1][1].label == "span")

--------------------------------------------------------------------------------
-- 3. CSS Color Level 4
--------------------------------------------------------------------------------
suite("3. CSS Color Level 4")
local c_rgb  = csscolors.rgba_color("rgb(37 99 235 / 50%)")
local c_rgba = csscolors.rgba_color("rgba(255, 128, 0, 0.25)")
local c_hsl  = csscolors.rgba_color("hsl(120, 100%, 50%)")
local c_hsla = csscolors.rgba_color("hsla(240, 100%, 50%, 0.5)")
local c_hex4 = csscolors.rgba_color("#f08c")
local c_hex8 = csscolors.rgba_color("#11223380")
local c_tr   = csscolors.rgba_color("transparent")
check("Modern space-separated rgb(r g b / alpha%)",
    c_rgb and c_rgb.r == 37 and c_rgb.g == 99 and c_rgb.b == 235 and c_rgb.a == 128)
check("Legacy comma rgba(r, g, b, a)",
    c_rgba and c_rgba.r == 255 and c_rgba.g == 128 and c_rgba.b == 0 and math.abs(c_rgba.a - 64) <= 1)
check("hsl() & hsla() conversion",
    c_hsl and c_hsl.r == 0 and c_hsl.g == 255 and c_hsl.b == 0 and
    c_hsla and c_hsla.b == 255 and math.abs(c_hsla.a - 128) <= 1)
check("4-digit & 8-digit hex with alpha (#rgba, #rrggbbaa)",
    c_hex4 and c_hex4.r == 255 and c_hex4.g == 0 and c_hex4.b == 136 and c_hex4.a == 204 and
    c_hex8 and c_hex8.r == 17 and c_hex8.g == 34 and c_hex8.b == 51 and c_hex8.a == 128)
check("transparent keyword resolves to alpha 0",
    c_tr and c_tr.a == 0)

--------------------------------------------------------------------------------
-- 4. CSS Values, Units & calc()
--------------------------------------------------------------------------------
suite("4. CSS Values, Units & calc()")
local uctx = { parent_size = 800, root_font_size = 16, font_size = 20, viewport_w = 1000, viewport_h = 600 }
check("em & rem unit resolution",
    cssunits.resolve_length("2em", uctx) == 40 and cssunits.resolve_length("1.5rem", uctx) == 24)
check("Viewport units (vw, vh, vmin, vmax)",
    cssunits.resolve_length("10vw", uctx) == 100 and cssunits.resolve_length("25vh", uctx) == 150 and
    cssunits.resolve_length("10vmin", uctx) == 60 and cssunits.resolve_length("10vmax", uctx) == 100)
check("CSS calc(50% - 20px + 2rem) == 412",
    math.abs(cssunits.resolve_length("calc(50% - 20px + 2rem)", uctx) - 412) < 0.01)
check("CSS calc() multiplication & division precedence",
    math.abs(cssunits.resolve_length("calc(10px + 20px * 3 / 2)", uctx) - 40) < 0.01)
check("Absolute physical units (pt, in)",
    math.abs(cssunits.resolve_length("72pt", uctx) - 96) < 0.1 and
    math.abs(cssunits.resolve_length("1in", uctx) - 96) < 0.1)

--------------------------------------------------------------------------------
-- 5. CSS3 Selectors & Specificity
--------------------------------------------------------------------------------
suite("5. CSS3 Selectors & Specificity")
check("Specificity ordering: #id > .class > tag",
    cssselector.specificity("#nav .item > a") > cssselector.specificity(".item.active a") and
    cssselector.specificity(".item a") > cssselector.specificity("div p a"))

local root = { label = "div", xarg = { id = "app", class = "shell dark" } }
local ul   = { label = "ul",  xarg = { class = "nav" }, parent = root }
local li1  = { label = "li",  xarg = { ["data-idx"] = "1", ["data-tags"] = "alpha beta", lang = "en-US" }, parent = ul }
local li2  = { label = "li",  xarg = { ["data-idx"] = "2", class = "active", href = "https://example.org/doc.pdf" }, parent = ul }
local li3  = { label = "li",  xarg = { ["data-idx"] = "3", disabled = "disabled" }, parent = ul }
ul[1] = li1; ul[2] = li2; ul[3] = li3; root[1] = ul

check("Child >, adjacent +, and general ~ sibling combinators",
    cssselector.matches(li2, "#app > ul.nav > li:nth-child(2)[data-idx='2']") and
    cssselector.matches(li2, "li[data-idx='1'] + li.active") and
    cssselector.matches(li3, "li[data-idx='1'] ~ li[disabled]"))
check("Attribute selectors (~=, |=, ^=, $=, *=)",
    cssselector.matches(li1, "li[data-tags~='beta']") and
    cssselector.matches(li1, "li[lang|='en']") and
    cssselector.matches(li2, "li[href^='https://']") and
    cssselector.matches(li2, "li[href$='.pdf']") and
    cssselector.matches(li2, "li[href*='example']"))
check("Structural & logical pseudo-classes (:first-child, :last-child, :nth-child(odd/even), :not())",
    cssselector.matches(li1, "li:first-child") and
    cssselector.matches(li3, "li:last-child") and
    cssselector.matches(li1, "li:nth-child(odd)") and
    cssselector.matches(li2, "li:nth-child(even)") and
    cssselector.matches(li1, "li:not(.active)") and
    not cssselector.matches(li2, "li:not(.active)"))
check("Dynamic UI pseudo-classes (:hover, :focus, :active, :disabled)",
    cssselector.matches(li2, "li:hover", { hover_set = { [li2] = true } }) and
    cssselector.matches(li2, "li:focus", { focus_node = li2 }) and
    cssselector.matches(li2, "li:active", { active_node = li2 }) and
    cssselector.matches(li3, "li:disabled"))

--------------------------------------------------------------------------------
-- 6. CSS3 Parser, @media, @keyframes, !important & var()
--------------------------------------------------------------------------------
suite("6. CSS3 Cascade, @media, @keyframes & Custom Properties")
local rules, keyframes = cssparse.parse_stylesheet([[
    :root { --primary: #2563eb; --gap: 12px; }
    .btn { color: var(--primary) !important; margin: var(--gap); }
    @media (min-width: 800px) and (max-width: 1600px) { .btn { padding: 12px; } }
    @keyframes fadeIn { from { opacity: 0; } to { opacity: 1; } }
]])
check("Parses rules, !important flags, @media conditions & @keyframes",
    #rules == 3 and rules[2].important["color"] == true and
    rules[3].media == "(min-width: 800px) and (max-width: 1600px)" and
    keyframes["fadeIn"] ~= nil)
check("Compound @media query evaluation",
    cssparse.evaluate_media_query("(min-width: 800px) and (max-width: 1600px)", { width = 1200 }) == true and
    cssparse.evaluate_media_query("(min-width: 800px) and (max-width: 1600px)", { width = 600 }) == false and
    cssparse.evaluate_media_query("(min-width: 800px) and (max-width: 1600px)", { width = 1800 }) == false)
check("CSS custom properties var() resolution + fallback",
    cssparse.resolve_css_vars("var(--primary)", { ["--primary"] = "#2563eb" }) == "#2563eb" and
    cssparse.resolve_css_vars("var(--missing, #16a34a)", {}) == "#16a34a")

--------------------------------------------------------------------------------
-- 7. CSS Flexbox Level 1 Solver
--------------------------------------------------------------------------------
suite("7. CSS Flexbox Level 1 Solver")
local fpos = layout_flex.solve(
    { x = 0, y = 0, width = 620, height = 100, flex_cfg = { direction = "row", column_gap = 20 } },
    {
        { id = 1, width = 0, height = 40, flex_cfg = { grow = 1, basis = 0 } },
        { id = 2, width = 0, height = 40, flex_cfg = { grow = 2, basis = 0 } },
    })
check("Flexbox row 1fr/2fr grow distribution with 20px gap",
    math.abs(fpos[1].width - 200) < 0.1 and math.abs(fpos[2].width - 400) < 0.1 and math.abs(fpos[2].x - 220) < 0.1)

local f_sb = layout_flex.solve(
    { x = 0, y = 0, width = 500, height = 80, flex_cfg = { direction = "row", justify_content = "space-between", align_items = "center" } },
    {
        { id = 1, width = 100, height = 40 },
        { id = 2, width = 100, height = 20 },
    })
check("Flexbox justify-content: space-between & align-items: center",
    math.abs(f_sb[1].x - 0) < 0.1 and math.abs(f_sb[2].x - 400) < 0.1 and
    math.abs(f_sb[1].y - 20) < 0.1 and math.abs(f_sb[2].y - 30) < 0.1)

local f_wrap = layout_flex.solve(
    { x = 0, y = 0, width = 250, height = 0, flex_cfg = { direction = "row", wrap = "wrap", row_gap = 10, column_gap = 10 } },
    {
        { id = 1, width = 120, height = 30 },
        { id = 2, width = 120, height = 30 },
        { id = 3, width = 120, height = 30 },
    })
check("Flexbox flex-wrap wraps 3rd item onto second line",
    math.abs(f_wrap[1].y - 0) < 0.1 and math.abs(f_wrap[2].y - 0) < 0.1 and math.abs(f_wrap[3].y - 40) < 0.1)

local f_col = layout_flex.solve(
    { x = 10, y = 20, width = 200, height = 0, flex_cfg = { direction = "column", row_gap = 10 } },
    {
        { id = 1, width = 100, height = 30, flex_cfg = { order = 2 } },
        { id = 2, width = 100, height = 30, flex_cfg = { order = 1 } },
    })
check("Flexbox column direction respects CSS order property",
    f_col[2].y < f_col[1].y and math.abs(f_col[2].y - 20) < 0.1 and math.abs(f_col[1].y - 60) < 0.1)

--------------------------------------------------------------------------------
-- 8. CSS Grid Level 1 Solver
--------------------------------------------------------------------------------
suite("8. CSS Grid Level 1 Solver")
local gpos = layout_grid.solve(
    { x = 0, y = 0, width = 620, height = 200, gap = { row = 10, column = 10 }, grid_cfg = { template_columns = "repeat(3, 1fr)" } },
    {
        { id = 1, width = 100, height = 50, grid_cfg = { column = "1 / span 2" } },
        { id = 2, width = 100, height = 50 },
        { id = 3, width = 100, height = 60 },
    })
check("CSS Grid repeat(3, 1fr) + span 2 width + 2nd row auto-placement",
    math.abs(gpos[1].width - 410) < 0.1 and math.abs(gpos[2].width - 200) < 0.1 and
    math.abs(gpos[2].x - 420) < 0.1 and math.abs(gpos[3].y - 60) < 0.1)

local gmix = layout_grid.solve(
    { x = 0, y = 0, width = 520, height = 100, gap = { row = 0, column = 20 }, grid_cfg = { template_columns = "100px 1fr 2fr" } },
    {
        { id = 1, width = 50, height = 40 },
        { id = 2, width = 50, height = 40 },
        { id = 3, width = 50, height = 40 },
    })
check("CSS Grid mixed fixed + fr tracks (100px 1fr 2fr)",
    math.abs(gmix[1].width - 100) < 0.1 and math.abs(gmix[2].width - 126.67) < 0.5 and math.abs(gmix[3].width - 253.33) < 0.5)

--------------------------------------------------------------------------------
-- 9. W3C DOM Level 3 Events
--------------------------------------------------------------------------------
suite("9. W3C DOM Level 3 Events")
htmlevents.clear_all()
local phases = {}
htmlevents.add_listener(root, "click", function() table.insert(phases, "cap") end, true)
htmlevents.add_listener(li2,  "click", function() table.insert(phases, "tgt") end, false)
htmlevents.add_listener(root, "click", function() table.insert(phases, "bub") end, false)
htmlevents.dispatch(li2, htmlevents.create_event("click", { bubbles = true }))
check("Event phases: capture -> target -> bubble",
    table.concat(phases, ",") == "cap,tgt,bub", table.concat(phases, ","))

local stop_log = {}
local stopper = function(ev) table.insert(stop_log, "child"); ev:stopPropagation() end
local parent_cb = function() table.insert(stop_log, "parent") end
htmlevents.add_listener(li1, "custom", stopper, false)
htmlevents.add_listener(ul,  "custom", parent_cb, false)
htmlevents.dispatch(li1, htmlevents.create_event("custom", { bubbles = true }))
check("stopPropagation() halts bubbling to ancestors",
    table.concat(stop_log, ",") == "child")

local prev_ev = htmlevents.create_event("submit", { bubbles = true, cancelable = true })
htmlevents.add_listener(li1, "submit", function(ev) ev:preventDefault() end, false)
local not_canceled = htmlevents.dispatch(li1, prev_ev)
check("preventDefault() sets defaultPrevented and returns false",
    prev_ev.defaultPrevented == true and not_canceled == false)

--------------------------------------------------------------------------------
-- 10. Networking, URL Resolution & VFS (htmlnet & dirtools)
--------------------------------------------------------------------------------
suite("10. Networking, URL Resolution & VFS")
check("RFC 3986 relative, root-relative & protocol-relative URL resolution",
    htmlnet.resolve_url("https://example.com/docs/page.html", "../css/app.css") == "https://example.com/css/app.css" and
    htmlnet.resolve_url("https://example.com/docs/page.html", "/img/a.png") == "https://example.com/img/a.png" and
    htmlnet.resolve_url("https://example.com/docs/page.html", "//cdn.example.com/x.js") == "https://cdn.example.com/x.js")
local d_res = htmlnet.request("data:text/plain,Hello%20LuaJIT")
check("data: URI percent decoding", d_res.ok and d_res.body == "Hello LuaJIT")
local d_b64 = htmlnet.request("data:text/plain;base64,SGVsbG8=")
check("data: URI base64 decoding", d_b64.ok and d_b64.body == "Hello")
check("htmlnet loads native LuaSocket HTTP transport",
    htmlnet.transports.http == true and htmlnet.transports.ltn12 == true,
    tostring(htmlnet.transports.http_error))
check("htmlnet preserves Windows drive paths in resolve_url",
    htmlnet.resolve_url("projects/browser/data/html/sample01.html", "F:\\dev\\test.html") == "F:\\dev\\test.html")
check("htmlnet avoids double-prefixing identical base/rel",
    htmlnet.resolve_url("projects/browser/data/html/sample01.html", "projects/browser/data/html/sample01.html") == "projects/browser/data/html/sample01.html")
htmlnet.set_cookie("example.com", "theme=dark; Path=/; HttpOnly")
check("htmlnet cookie jar stores and formats Cookie header",
    htmlnet.get_cookie_header("example.com") == "theme=dark")
local detected_app = dirtools.get_app_path("luajit%-html%-engine")
check("dirtools.get_app_path preserves -expanded folder suffix",
    detected_app == "" or detected_app:find("luajit-html-engine-expanded", 1, true) ~= nil, detected_app)

--------------------------------------------------------------------------------
-- Headless Sokol / Fontstash Stub Harness for Suites 11, 12 & 13
--------------------------------------------------------------------------------
local draw_ops = {}
local ffi = require("ffi")

local function make_sokol_stubs()
    ffi.cdef [[
        typedef struct FONScontext FONScontext;
        typedef struct { int width; int height; } sfons_desc_t;
        typedef struct { uint32_t id; } sg_sampler;
        typedef struct { int min_filter; int mag_filter; int wrap_u; int wrap_v; } sg_sampler_desc;
        typedef struct { uint32_t id; } sg_image;
        typedef struct { int width; int height; int pixel_format; struct { struct { const void* ptr; size_t size; } subimage[6][16]; } data; } sg_image_desc;
        typedef struct { float x, y; } sgp_vec2;
        typedef struct { sgp_vec2 a, b; } sgp_line;
        typedef struct { float x, y, w, h; } sgp_rect;
    ]]
    local stub_sg = {
        SAPP_EVENTTYPE_MOUSE_DOWN   = 10,
        SAPP_EVENTTYPE_MOUSE_UP     = 11,
        SAPP_EVENTTYPE_MOUSE_SCROLL = 12,
        SAPP_EVENTTYPE_MOUSE_MOVE   = 13,
        SAPP_EVENTTYPE_MOUSE_ENTER  = 14,
        SAPP_EVENTTYPE_MOUSE_LEAVE  = 15,
        SAPP_EVENTTYPE_KEY_DOWN     = 1,
        SAPP_EVENTTYPE_KEY_UP       = 2,
        SAPP_EVENTTYPE_CHAR         = 3,
        SAPP_EVENTTYPE_TOUCHES_BEGAN = 16,
        SAPP_EVENTTYPE_TOUCHES_MOVED = 17,
        SAPP_EVENTTYPE_TOUCHES_ENDED = 18,
        SAPP_EVENTTYPE_CLIPBOARD_PASTED = 20,
        SAPP_MOUSEBUTTON_LEFT       = 0,
        SAPP_MOUSEBUTTON_RIGHT      = 1,
        SAPP_MOUSEBUTTON_MIDDLE     = 2,
        SAPP_MODIFIER_CTRL          = 2,
        SAPP_MODIFIER_ALT           = 4,
        SAPP_MODIFIER_SUPER         = 8,
        SG_FILTER_LINEAR = 1, SG_WRAP_CLAMP_TO_EDGE = 1, SG_PIXELFORMAT_RGBA8 = 1,
        sg_make_sampler = function() return ffi.new("sg_sampler", { 1 }) end,
        sg_make_image   = function() return ffi.new("sg_image", { 1 }) end,
        sgp_push_transform = function() end,
        sgp_pop_transform  = function() end,
        sgp_translate      = function(tx, ty) draw_ops._tx = tx; draw_ops._ty = ty end,
        sgp_draw_lines     = function(lines, n)
            for i = 0, (n or 1) - 1 do
                table.insert(draw_ops, { op = "line", x1 = lines[i].a.x, y1 = lines[i].a.y, x2 = lines[i].b.x, y2 = lines[i].b.y })
            end
        end,
        sgp_draw_filled_triangles_strip = function(pts, n)
            table.insert(draw_ops, { op = "rrect", x = draw_ops._tx or 0, y = draw_ops._ty or 0, c = draw_ops._color })
        end,
        sgp_set_color = function(r, g, b, a)
            draw_ops._color = { r, g, b, a }
        end,
        sgp_draw_filled_rect = function(x, y, w, h)
            table.insert(draw_ops, { op = "rect", x = x, y = y, w = w, h = h, c = draw_ops._color })
        end,
        sgp_draw_line = function(x1, y1, x2, y2)
            table.insert(draw_ops, { op = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2 })
        end,
        sgp_scissor = function() end,
        sgp_reset_scissor = function() end,
        sgp_set_image = function() end,
        sgp_reset_image = function() end,
        sgp_set_sampler = function() end,
        sgp_reset_sampler = function() end,
        sgp_draw_textured_rect = function(ch, dst, src)
            table.insert(draw_ops, { op = "img", x = dst.x, y = dst.y, w = dst.w, h = dst.h })
        end,
        sfons_create = function() return ffi.cast('FONScontext*', 0) end,
        sfons_flush = function() end,
        sfons_rgba = function(r, g, b, a) return r * 16777216 + g * 65536 + b * 256 + a end,
        fonsAddFont = function(_, name)
            local map = { sans = 0, ["sans-bold"] = 1, ["sans-italic"] = 2, ["sans-bolditalic"] = 3 }
            return map[name] or 0
        end,
        fonsSetFont = function(_, f) draw_ops._font = f end,
        fonsSetSize = function(_, s) draw_ops._size = s end,
        fonsSetColor = function(_, c) draw_ops._tcol = c end,
        fonsSetAlign = function(_, a) draw_ops._align = a end,
        fonsClearState = function() end,
        fonsVertMetrics = function(_, asc, desc, lh)
            local sz = draw_ops._size or 14
            if asc  then asc[0]  = sz * 0.8 end
            if desc then desc[0] = -sz * 0.2 end
            if lh   then lh[0]   = sz * 1.2 end
        end,
        fonsTextBounds = function(_, x, y, str, _, bounds)
            local s = (type(str) == "cdata") and ffi.string(str) or tostring(str or "")
            local sz = draw_ops._size or 14
            local w = #s * (sz * 0.55)
            if bounds then
                bounds[0] = x; bounds[1] = y; bounds[2] = x + w; bounds[3] = y + sz
            end
            return w
        end,
        fonsDrawText = function(_, x, y, str)
            local s = (type(str) == "cdata") and ffi.string(str) or tostring(str or "")
            table.insert(draw_ops, { op = "text", x = x, y = y, text = s, font = draw_ops._font, size = draw_ops._size })
        end,
        FONS_ALIGN_LEFT = 1, FONS_ALIGN_CENTER = 2, FONS_ALIGN_RIGHT = 4, FONS_ALIGN_TOP = 8,
    }
    _G.sg  = stub_sg
    _G.sgp = stub_sg
    _G.sgl = { sgl_defaults = function() end }
    _G.fs  = stub_sg
    package.loaded["sokol_app"] = {
        sapp_widthf  = function() return 1000 end,
        sapp_heightf = function() return 700 end,
        sapp_dpi_scale = function() return 1.0 end,
    }
    package.loaded["sokol_gp"] = stub_sg
    package.loaded["stb"] = {
        stbi_load = function() return nil end,
        stbi_image_free = function() end,
    }

end

make_sokol_stubs()

local rapi    = require("engine.libs.htmlrender-api")
local htmlr   = require("engine.libs.htmlrenderer")
local htmle   = require("engine.libs.htmlelements")
local htmldom = require("engine.libs.htmldom")
local layout  = require("engine.libs.htmllayout")

local mock_ctx = { renderCtx = {} }
rapi.setup(mock_ctx)
htmlr.rendersize(960, 620)

local function load_and_render(path, view_left, view_top)
    htmle.dirty = true
    htmlr.load(mock_ctx, path)
    draw_ops = {}
    htmlr.render({ left = view_left or 20, top = view_top or 48 })
    return draw_ops
end

local function find_dom_by_id(node, id)
    if type(node) ~= "table" then return nil end
    if node.xarg and node.xarg.id == id then return node end
    for i = 1, #node do
        local r = find_dom_by_id(node[i], id)
        if r then return r end
    end
    return nil
end

local function screen_center(dom_node)
    local ele = layout.getelement(dom_node.eid)
    local sx, sy = rapi.get_scroll()
    return (rapi.window.x or 0) + ele.pos.left + ele.width * 0.5 - sx,
           (rapi.window.y or 0) + ele.pos.top  + ele.height * 0.5 - sy,
           ele
end

--------------------------------------------------------------------------------
-- 11. Interactive Mouse, Sliders, Checkboxes, Radios, Select & Keyboard Suite
--------------------------------------------------------------------------------
suite("11. Interactive Mouse, Sliders & Form Controls")
load_and_render("projects/browser/data/html/tests/compliance-06-interactive-controls.html", 20, 48)

-- 11a. Range Slider: click + drag with pointer capture + step snapping + events
local s_vol = find_dom_by_id(htmldom.xmldoc, "slider-vol")
local s_zoom = find_dom_by_id(htmldom.xmldoc, "slider-zoom")
local s_locked = find_dom_by_id(htmldom.xmldoc, "slider-locked")
local vol_events = {}
htmlevents.add_listener(s_vol, "input",  function() table.insert(vol_events, "input:" .. s_vol.xarg.value) end)
htmlevents.add_listener(s_vol, "change", function() table.insert(vol_events, "change:" .. s_vol.xarg.value) end)

local vx, vy, vele = screen_center(s_vol)
-- Click near right end of slider track (x = right edge)
local right_x = (rapi.window.x or 0) + vele.pos.left + vele.width - 2
layout.dispatch_mouse_down(right_x, vy, 0)
local val_after_click = tonumber(s_vol.xarg.value)
local robj_vol = layout.getrenderobj(s_vol.eid)
check("Slider mousedown on track right edge moves value to max (100) & syncs ratio",
    val_after_click == 100 and math.abs(robj_vol.ratio - 1.0) < 0.01,
    "val=" .. tostring(val_after_click) .. " ratio=" .. tostring(robj_vol and robj_vol.ratio))

-- Drag far vertically outside the 18px track (pointer capture!) to left quarter
local left_q_x = (rapi.window.x or 0) + vele.pos.left + 9 + (vele.width - 18) * 0.25
layout.dispatch_mouse_move(left_q_x, vy + 120)
local val_after_drag = tonumber(s_vol.xarg.value)
layout.dispatch_mouse_up(left_q_x, vy + 120, 0)
check("Slider drag captures pointer outside track vertically & updates value smoothly",
    val_after_drag and math.abs(val_after_drag - 25) <= 1 and math.abs(robj_vol.ratio - 0.25) < 0.02,
    "val=" .. tostring(val_after_drag))
check("Slider dispatches input on drag and change on mouseup",
    #vol_events >= 2 and vol_events[#vol_events]:find("^change:") ~= nil,
    table.concat(vol_events, ","))

-- Keyboard ArrowRight on focused slider increments by step (1)
layout.dispatch_key_down(262, 0)
check("Slider keyboard ArrowRight increments focused slider by step",
    tonumber(s_vol.xarg.value) == val_after_drag + 1, s_vol.xarg.value)

-- Stepped slider (min=50, max=200, step=25)
local zx, zy, zele = screen_center(s_zoom)
layout.dispatch_mouse_down((rapi.window.x or 0) + zele.pos.left + zele.width * 0.62, zy, 0)
layout.dispatch_mouse_up((rapi.window.x or 0) + zele.pos.left + zele.width * 0.62, zy, 0)
local zval = tonumber(s_zoom.xarg.value)
check("Stepped slider (min=50, max=200, step=25) snaps cleanly to 25-unit steps",
    zval ~= nil and ((zval - 50) % 25 == 0) and zval >= 50 and zval <= 200, zval)

-- Disabled slider ignores mouse input
local lx, ly, lele = screen_center(s_locked)
layout.dispatch_mouse_down((rapi.window.x or 0) + lele.pos.left + lele.width - 2, ly, 0)
layout.dispatch_mouse_up((rapi.window.x or 0) + lele.pos.left + lele.width - 2, ly, 0)
check("Disabled slider ignores clicks and preserves value (30)",
    tonumber(s_locked.xarg.value) == 30, s_locked.xarg.value)

-- 11b. Checkbox click + render sync + disabled + <label for>
local cb_clip = find_dom_by_id(htmldom.xmldoc, "cb-clip")
local cb_dis  = find_dom_by_id(htmldom.xmldoc, "cb-disabled")
local cx, cy = screen_center(cb_clip)
layout.dispatch_mouse_down(cx, cy, 0)
layout.dispatch_mouse_up(cx, cy, 0)
local cb_robj = layout.getrenderobj(cb_clip.eid)
check("Checkbox click toggles DOM checked state AND syncs render object",
    cb_clip.xarg.checked == nil and cb_robj.checked == false)

-- Click again to re-check
layout.dispatch_mouse_down(cx, cy, 0)
layout.dispatch_mouse_up(cx, cy, 0)
check("Second checkbox click restores checked=true & robj.checked=true",
    cb_clip.xarg.checked ~= nil and cb_robj.checked == true)

-- Disabled checkbox stays checked
local dcx, dcy = screen_center(cb_dis)
layout.dispatch_mouse_down(dcx, dcy, 0)
layout.dispatch_mouse_up(dcx, dcy, 0)
check("Disabled checkbox ignores mouse click",
    cb_dis.xarg.checked ~= nil and layout.getrenderobj(cb_dis.eid).checked == true)

-- Linked <label for="cb-vsync"> toggles checkbox on click
local cb_vsync = find_dom_by_id(htmldom.xmldoc, "cb-vsync")
local lbl_vsync = nil
local function find_label_for(node, target_id)
    if type(node) ~= "table" then return nil end
    if node.label == "label" and node.xarg and node.xarg["for"] == target_id then return node end
    for i = 1, #node do
        local r = find_label_for(node[i], target_id)
        if r then return r end
    end
end
lbl_vsync = find_label_for(htmldom.xmldoc, "cb-vsync")
local lvx, lvy = screen_center(lbl_vsync)
layout.dispatch_mouse_down(lvx, lvy, 0)
layout.dispatch_mouse_up(lvx, lvy, 0)
check("Clicking <label for=...> toggles associated checkbox & syncs render object",
    cb_vsync.xarg.checked ~= nil and layout.getrenderobj(cb_vsync.eid).checked == true)

-- 11c. Radio button group exclusivity + render sync
local rad_sokol = find_dom_by_id(htmldom.xmldoc, "rad-sokol")
local rad_vk    = find_dom_by_id(htmldom.xmldoc, "rad-vk")
local rvx, rvy = screen_center(rad_vk)
layout.dispatch_mouse_down(rvx, rvy, 0)
layout.dispatch_mouse_up(rvx, rvy, 0)
check("Radio click selects target & unchecks other radios with same name",
    rad_vk.xarg.checked ~= nil and layout.getrenderobj(rad_vk.eid).checked == true and
    rad_sokol.xarg.checked == nil and layout.getrenderobj(rad_sokol.eid).checked == false)

-- 11d. <select> dropdown popup open + option pick + render sync
local sel = find_dom_by_id(htmldom.xmldoc, "sel-engine")
local sx_c, sy_c, sel_ele = screen_center(sel)
local sel_changes = 0
htmlevents.add_listener(sel, "change", function() sel_changes = sel_changes + 1 end)
-- Click select box to open popup
layout.dispatch_mouse_down(sx_c, sy_c, 0)
layout.dispatch_mouse_up(sx_c, sy_c, 0)
-- Click 3rd option ("CSS Grid Level 1") inside popup (item_h = 24, 3rd item center = bottom + 2*24 + 12)
local opt3_y = (rapi.window.y or 0) + sel_ele.pos.top + sel_ele.height + 2 * 24 + 12
layout.dispatch_mouse_down(sx_c, opt3_y, 0)
layout.dispatch_mouse_up(sx_c, opt3_y, 0)
local sel_robj = layout.getrenderobj(sel.eid)
check("<select> popup click picks option, updates value & label, fires change",
    sel.xarg.value == "grid" and sel_robj.text == "CSS Grid Level 1" and sel_changes == 1,
    "val=" .. tostring(sel.xarg.value) .. " txt=" .. tostring(sel_robj.text))

-- 11e. Text & Password input typing, Backspace & maxlength
local txt_user = find_dom_by_id(htmldom.xmldoc, "txt-user")
local txt_pass = find_dom_by_id(htmldom.xmldoc, "txt-pass")
local ux, uy = screen_center(txt_user)
layout.dispatch_mouse_down(ux, uy, 0)
layout.dispatch_mouse_up(ux, uy, 0)
layout.dispatch_key_char(string.byte("j"))
layout.dispatch_key_char(string.byte("i"))
layout.dispatch_key_char(string.byte("t"))
layout.dispatch_key_down(259, 0) -- Backspace removes 't'
check("Text input focus, typing, and Backspace editing syncs value & render text",
    txt_user.xarg.value == "luaji" and layout.getrenderobj(txt_user.eid).text == "luaji",
    txt_user.xarg.value)

local px, py = screen_center(txt_pass)
layout.dispatch_mouse_down(px, py, 0)
layout.dispatch_mouse_up(px, py, 0)
layout.dispatch_key_char(string.byte("9"))
check("Password input keeps real value in DOM but masks render text with '*'",
    txt_pass.xarg.value == "pass9" and layout.getrenderobj(txt_pass.eid).text == "*****",
    tostring(txt_pass.xarg.value) .. " / " .. tostring(layout.getrenderobj(txt_pass.eid).text))

-- 11f. <input type="reset"> restores all form controls to initial defaults
local btn_reset = find_dom_by_id(htmldom.xmldoc, "btn-reset")
local rx, ry = screen_center(btn_reset)
layout.dispatch_mouse_down(rx, ry, 0)
layout.dispatch_mouse_up(rx, ry, 0)
check("Form reset button restores slider, radio, select, and text inputs to defaults",
    tonumber(s_vol.xarg.value) == 40 and
    rad_sokol.xarg.checked ~= nil and rad_vk.xarg.checked == nil and
    sel.xarg.value == "flex" and txt_user.xarg.value == "lua",
    string.format("vol=%s sel=%s user=%s", tostring(s_vol.xarg.value), tostring(sel.xarg.value), tostring(txt_user.xarg.value)))

-- 11g. <details>/<summary> click toggle
local det = find_dom_by_id(htmldom.xmldoc, "det-info")
local sum = find_dom_by_id(htmldom.xmldoc, "sum-info")
local smx, smy = screen_center(sum)
layout.dispatch_mouse_down(smx, smy, 0)
layout.dispatch_mouse_up(smx, smy, 0)
check("<summary> click toggles parent <details open> attribute",
    det.xarg.open == "open")

--------------------------------------------------------------------------------
-- 12. Painter's Algorithm, Stacking Order & Scroll-Adjusted Hit-Testing
--------------------------------------------------------------------------------
suite("12. Stacking Order & Scroll-Adjusted Hit-Testing")
-- Scroll down and verify hit-testing still hits slider accurately
layout.set_scroll(0, 60)
local _, sy_scrolled = layout.get_scroll()
local svx, svy = screen_center(s_vol) -- accounts for current scroll_y!
local hit_after_scroll = layout.hit_test_dom(svx, svy)
check("Scroll-adjusted hit-testing locates slider accurately after scrolling",
    sy_scrolled > 0 and hit_after_scroll == s_vol,
    "scroll=" .. tostring(sy_scrolled) .. " hit=" .. tostring(hit_after_scroll and hit_after_scroll.xarg and hit_after_scroll.xarg.id))
layout.set_scroll(0, 0)

-- Verify sample01.html painter's order (body orange background is Op #1)
local s1_ops = load_and_render("projects/browser/data/html/sample01.html", 20, 48)
check("sample01.html paints orange body background FIRST behind foreground content",
    #s1_ops > 10 and (s1_ops[1].op == "rect" or s1_ops[1].op == "rrect") and s1_ops[1].c and s1_ops[1].c[1] > 0.9,
    tostring(s1_ops[1] and s1_ops[1].op))

-- Verify 2-frame layout stability (zero coordinate drift)
local frame1_snapshot = {}
for i, o in ipairs(s1_ops) do frame1_snapshot[i] = string.format("%s:%.1f:%.1f", o.op, o.x or o.x1 or 0, o.y or o.y1 or 0) end
draw_ops = {}
htmlr.render({ left = 20, top = 48 })
local drifted = 0
for i, o in ipairs(draw_ops) do
    local s = string.format("%s:%.1f:%.1f", o.op, o.x or o.x1 or 0, o.y or o.y1 or 0)
    if s ~= frame1_snapshot[i] then drifted = drifted + 1 end
end
check("Multi-frame render stability (0 coordinate drift across frames)",
    #draw_ops == #frame1_snapshot and drifted == 0, "drifted=" .. tostring(drifted))

--------------------------------------------------------------------------------
-- 12b. Index Page Link Navigation & Back/Forward History
local nav_history = {}
local nav_idx = 0
local nav_current = ""
local function sim_navigate(url, push_history, is_resolved)
    local resolved = (is_resolved or push_history == false)
        and url
        or htmlnet.resolve_url(nav_current, url)
    nav_current = resolved
    if push_history ~= false then
        while #nav_history > nav_idx do table.remove(nav_history) end
        table.insert(nav_history, resolved)
        nav_idx = #nav_history
    end
    load_and_render(resolved, 20, 48)
end
htmlevents.on_navigate = function(href) sim_navigate(href, true, false) end

sim_navigate("projects/browser/data/html/index.html", true, true)
local link_c01 = find_dom_by_id(htmldom.xmldoc, "link-c01")
local l1x, l1y = screen_center(link_c01)
layout.dispatch_mouse_down(l1x, l1y, 0)
layout.dispatch_mouse_up(l1x, l1y, 0)
check("Clicking Compliance 01 link on index.html navigates to compliance-01",
    nav_current == "projects/browser/data/html/tests/compliance-01-html5-semantic.html" and nav_idx == 2,
    nav_current)

local link_next = find_dom_by_id(htmldom.xmldoc, "nav-next")
local nx, ny = screen_center(link_next)
layout.dispatch_mouse_down(nx, ny, 0)
layout.dispatch_mouse_up(nx, ny, 0)
check("Clicking Next link on compliance-01 navigates to compliance-02",
    nav_current == "projects/browser/data/html/tests/compliance-02-css3-cascade-selectors.html" and nav_idx == 3,
    nav_current)

-- Simulate Back button click twice -> compliance-01 -> index.html
nav_idx = nav_idx - 1; sim_navigate(nav_history[nav_idx], false, true)
local after_back1 = nav_current
nav_idx = nav_idx - 1; sim_navigate(nav_history[nav_idx], false, true)
local after_back2 = nav_current
check("Back navigation walks history cleanly back to compliance-01 and index.html",
    after_back1 == "projects/browser/data/html/tests/compliance-01-html5-semantic.html" and
    after_back2 == "projects/browser/data/html/index.html",
    tostring(after_back1) .. " -> " .. tostring(after_back2))

-- Clicking ../index.html link from compliance-02 resolves back to index.html
nav_idx = 3; sim_navigate(nav_history[nav_idx], false, true)
local link_idx = find_dom_by_id(htmldom.xmldoc, "nav-index")
local ix, iy = screen_center(link_idx)
layout.dispatch_mouse_down(ix, iy, 0)
layout.dispatch_mouse_up(ix, iy, 0)
check("Clicking Index (../index.html) link from tests/ resolves cleanly to index.html",
    nav_current == "projects/browser/data/html/index.html", nav_current)
htmlevents.on_navigate = nil

-- 13. Full-Page Render Regression Suite (All 24 HTML Documents)
--------------------------------------------------------------------------------
suite("13. Full-Page Render Regression Suite")
local all_pages = {
    "projects/browser/data/html/index.html",
    "projects/browser/data/html/sample01.html",
    "projects/browser/data/html/sample02-forms.html",
    "projects/browser/data/html/tests/01-simple-document.html",
    "projects/browser/data/html/tests/02-inline-vs-block.html",
    "projects/browser/data/html/tests/03-attributes-quoting.html",
    "projects/browser/data/html/tests/04-classes-and-ids.html",
    "projects/browser/data/html/tests/05-css-basic-style.html",
    "projects/browser/data/html/tests/06-lists-nesting.html",
    "projects/browser/data/html/tests/07-whitespace-handling.html",
    "projects/browser/data/html/tests/08-forms-basic.html",
    "projects/browser/data/html/tests/09-images-links.html",
    "projects/browser/data/html/tests/10-text-formatting.html",
    "projects/browser/data/html/tests/css-fonts01.html",
    "projects/browser/data/html/tests/css-selectors-class.html",
    "projects/browser/data/html/tests/css-selectors-element.html",
    "projects/browser/data/html/tests/css-selectors-id.html",
    "projects/browser/data/html/tests/css-selectors-multi.html",
    "projects/browser/data/html/tests/css-simple01.html",
    "projects/browser/data/html/tests/compliance-01-html5-semantic.html",
    "projects/browser/data/html/tests/compliance-02-css3-cascade-selectors.html",
    "projects/browser/data/html/tests/compliance-03-flexbox-layout.html",
    "projects/browser/data/html/tests/compliance-04-grid-layout.html",
    "projects/browser/data/html/tests/compliance-05-dom-events-js.html",
    "projects/browser/data/html/tests/compliance-06-interactive-controls.html",
}

local page_errors = {}
local script_leaks = 0
for _, page in ipairs(all_pages) do
    local ok, ops_or_err = pcall(load_and_render, page, 20, 48)
    if not ok or type(ops_or_err) ~= "table" or #ops_or_err == 0 then
        table.insert(page_errors, page .. " -> " .. tostring(ops_or_err))
    else
        -- Ensure no raw <script> JS code leaks into visible text draw calls
        if page:find("compliance-05", 1, true) then
            for _, op in ipairs(ops_or_err) do
                if op.op == "text" and op.text and op.text:find("console.log", 1, true) then
                    script_leaks = script_leaks + 1
                end
            end
        end
    end
end
check(string.format("All %d HTML test documents parse, lay out & render cleanly", #all_pages),
    #page_errors == 0, table.concat(page_errors, "; "))
check("Zero <script> source code leaks into rendered text ops",
    script_leaks == 0, "leaks=" .. tostring(script_leaks))


--------------------------------------------------------------------------------
-- 14. Real-World Web & CSS Type-Safety Resilience (Google-style markup/CSS)
--------------------------------------------------------------------------------
suite("14. Real-World Web & CSS Type-Safety Resilience")

-- 14a. CSS math functions min(), max(), clamp() and ignored keywords
check("cssunits supports min(), max(), clamp() and rejects auto/inherit/fit-content",
    cssunits.resolve_length("min(584px, 90vw)", { viewport_w = 1000 }) == 584 and
    cssunits.resolve_length("max(120px, 10%)", { parent_size = 800 }) == 120 and
    cssunits.resolve_length("clamp(12px, 2vw, 24px)", { viewport_w = 1000 }) == 20 and
    cssunits.resolve_length("auto", {}) == nil and
    cssunits.resolve_length("inherit", {}) == nil and
    cssunits.resolve_length("fit-content", {}) == nil)

-- 14b. Real-world Google-style page with keyword height/width/line-height, margin: 0 auto,
--      opacity: inherit, z-index: auto, border: none, <center>, <nobr>, <font>, <svg>, <template>
local google_like_html = [[<!doctype html>
<html>
<head>
  <title>Search Engine</title>
  <style>
    html, body { height: 100%; margin: 0; padding: 0; font-size: small; line-height: normal; }
    body { font-family: arial, sans-serif; color: #202124; background: #fff; }
    a { color: #1a0dab; line-height: 24px; text-decoration: none; }
    .bar { width: min(584px, 90vw); height: auto; margin: 0 auto; border: 1px solid #dfe1e5; border-radius: 24px; padding: 8px 16px; z-index: auto; opacity: inherit; }
    .zero-ws { font-size: 0; line-height: 1.5; }
    .btn { font-size: 14px; font-weight: 600; font-style: italic; line-height: 120%; border: none; height: fit-content; width: auto; }
    p { margin: 0 auto; line-height: inherit; }
  </style>
</head>
<body>
  <div id="topbar"><nobr><a href="https://mail.example.com">Mail</a> <a href="https://images.example.com">Images</a></nobr></div>
  <center>
    <svg width="24" height="24"><title>HiddenSVGTitle</title><path d="M0 0 L10 10"/></svg>
    <template><p>HiddenTemplateText</p></template>
    <form action="/search">
      <div class="bar"><input id="q" type="text" value="luajit"></div>
      <div class="zero-ws">
        <input class="btn" type="submit" value="Search">
        <input class="btn" type="submit" value="Feeling Lucky">
      </div>
    </form>
    <p id="footer-p"><font size="-1" color="#70757a">Powered by LuaJIT<wbr>HTML</font></p>
  </center>
</body>
</html>]]

local ok_rw, rw_err = pcall(function()
    htmle.dirty = true
    htmlr.loaddata(mock_ctx, google_like_html)
    draw_ops = {}
    htmlr.render({ left = 20, top = 48 })
    layout.dispatch_mouse_move(200, 120)
    layout.dispatch_scroll(0, -2)
    htmlr.render({ left = 20, top = 48 })
end)
check("Real-world Google-style HTML+CSS parses, lays out & renders with zero type errors",
    ok_rw and #draw_ops > 0, tostring(rw_err or ("ops=" .. tostring(#draw_ops))))

local fp = find_dom_by_id(htmldom.xmldoc, "footer-p")
local q_in = find_dom_by_id(htmldom.xmldoc, "q")
check("Typed style invariants hold after cascade (linesize/height/width numeric, margin/padding/border tables)",
    fp and fp.style and
    type(fp.style.linesize) == "number" and
    type(fp.style.height) == "number" and
    type(fp.style.width) == "number" and
    type(fp.style.margin) == "table" and
    type(fp.style.padding) == "table" and
    type(fp.style.border) == "table" and
    q_in and q_in.style and type(q_in.style.linesize) == "number")

local svg_leak, tmpl_leak = false, false
for _, op in ipairs(draw_ops) do
    if op.op == "text" and op.text then
        if op.text:find("HiddenSVGTitle", 1, true) then svg_leak = true end
        if op.text:find("HiddenTemplateText", 1, true) then tmpl_leak = true end
    end
end
check("Inline <svg> metadata and <template> contents do not leak into rendered text",
    (not svg_leak) and (not tmpl_leak), "svg_leak=" .. tostring(svg_leak) .. ", tmpl_leak=" .. tostring(tmpl_leak))


--------------------------------------------------------------------------------
-- 15. LuaJIT <-> Duktape DOM Bridge & Script Lifecycle Hook
--------------------------------------------------------------------------------
suite("15. LuaJIT <-> Duktape DOM Bridge & Script Lifecycle")

local hook_order = {}
local synced_url = nil
htmldom.on_before_scripts = function(url, frame)
    table.insert(hook_order, "sync")
    synced_url = url
end
htmldom.js_runner = function(code, filename)
    table.insert(hook_order, "script:" .. tostring(filename))
end

local bridge_html = [[<!doctype html>
<html>
  <head><title>Bridge Test</title></head>
  <body>
    <form name="f" action="/search">
      <input id="tsuid_demo_1" name="q" type="text" value="hello">
      <input id="gbv" type="hidden" value="1">
    </form>
    <script>document.getElementById("tsuid_demo_1").onclick = function(){};</script>
  </body>
</html>]]

htmle.dirty = true
htmlr.loaddata(mock_ctx, bridge_html)
htmldom.on_before_scripts = nil
htmldom.js_runner = nil

check("on_before_scripts fires BEFORE inline <script> execution",
    hook_order[1] == "sync" and hook_order[2] == "script:<inline-script-1>",
    table.concat(hook_order, ", "))

-- Verify lj_dom_element bridge serializers with a minimal duktape stub
local duk_pushed = {}
local prev_duk = package.loaded["duktape"]
package.loaded["duktape"] = {
    duk_push_string  = function(_, s) duk_pushed[#duk_pushed + 1] = s end,
    duk_push_null    = function() duk_pushed[#duk_pushed + 1] = nil end,
    duk_push_boolean = function(_, b) duk_pushed[#duk_pushed + 1] = (b ~= 0) end,
    duk_push_int     = function(_, n) duk_pushed[#duk_pushed + 1] = n end,
    duk_to_string    = function(_, i) return duk_pushed[i + 1] or "" end,
    duk_get_int      = function(_, i) return duk_pushed[i + 1] or 0 end,
    duk_get_number   = function(_, i) return duk_pushed[i + 1] or 0 end,
}
package.loaded["projects.browser.jsapi.lj_dom_element"] = nil
require("projects.browser.jsapi.lj_dom_element")

duk_pushed = {}
htmldom.getDocumentTree(nil)
local tree_json = duk_pushed[1] or ""
check("dt_getDocumentTree serializes parsed Lua DOM elements including id & form controls",
    tree_json:find('"tsuid_demo_1"', 1, true) ~= nil and
    tree_json:find('"gbv"', 1, true) ~= nil and
    tree_json:find('"tag":"form"', 1, true) ~= nil,
    "len=" .. tostring(#tree_json))

duk_pushed = { "tsuid_demo_1" }
htmldom.findElementById(nil)
local found_json = duk_pushed[2] or ""
check("dt_findElementById locates Lua-parsed DOM element by id",
    found_json:find('"id":', 1, true) ~= nil and found_json:find('"tsuid_demo_1"', 1, true) ~= nil,
    found_json)

local qs_one = htmldom.query_selector("form input#tsuid_demo_1")
local qs_all = htmldom.query_selector_all("form input")
check("htmldom.query_selector & query_selector_all resolve CSS3 selectors on live DOM",
    qs_one ~= nil and qs_one.xarg and qs_one.xarg.id == "tsuid_demo_1" and #qs_all == 2,
    "count=" .. tostring(#qs_all))

duk_pushed = { "form input" }
htmldom.querySelectorAllBridge(nil)
local qsa_json = duk_pushed[2] or ""
check("dt_querySelectorAll executes real cssselector.query_selector_all and returns JSON",
    qsa_json:find('"tsuid_demo_1"', 1, true) ~= nil and qsa_json:find('"gbv"', 1, true) ~= nil,
    qsa_json)

package.loaded["duktape"] = prev_duk


--------------------------------------------------------------------------------
-- 16. Button Hit-Area Accuracy & Container Containment Regression Suite
--------------------------------------------------------------------------------
print("\n--- 16. Button Hit-Area & Container Containment ---")

do
    local htmllayout = require("engine.libs.htmllayout")
    local btn_html = [[<!doctype html><html><body style="padding:20px;">
        <button id="b-plain">Click Me</button>
        <button id="b-rich"><i><b>Styled Label</b></i></button>
        <button id="b-sized" style="width:180px;height:44px;">Big Button</button>
        <input id="b-submit" type="submit" value="Send Form">
    </body></html>]]
    htmlr.rendersize(960, 600)
    htmle.dirty = true
    htmlr.loaddata(mock_ctx, btn_html)
    htmlr.render({ left = 20, top = 50 })

    local ids = { "b-plain", "b-rich", "b-sized", "b-submit" }
    local all_btn_ok = true
    local btn_err = ""
    for _, bid in ipairs(ids) do
        local node = htmldom.query_selector("#" .. bid)
        local el = node and htmllayout.getelement(node.eid) or nil
        if not (node and el and el.width > 20 and el.height > 15) then
            all_btn_ok = false; btn_err = "missing/invalid #" .. bid; break
        end
        if bid == "b-sized" and (math.abs(el.width - 180) > 0.5 or math.abs(el.height - 44) > 0.5) then
            all_btn_ok = false; btn_err = string.format("b-sized %.1fx%.1f ~= 180x44", el.width, el.height); break
        end
        local sx, sy = el.pos.left + 20, el.pos.top + 50
        local inside_pts = {
            { sx + 1, sy + 1 },
            { sx + el.width * 0.5, sy + el.height * 0.5 },
            { sx + el.width - 1, sy + el.height - 1 },
            { sx + 1, sy + el.height - 1 },
            { sx + el.width - 1, sy + 1 },
        }
        for _, pt in ipairs(inside_pts) do
            local hit = htmllayout.hit_test_dom(pt[1], pt[2])
            if hit ~= node then
                all_btn_ok = false
                btn_err = string.format("inside #%s hit <%s>", bid, tostring(hit and hit.label))
                break
            end
        end
        if not all_btn_ok then break end
        local outside_pts = {
            { sx - 2, sy + el.height * 0.5 },
            { sx + el.width + 2, sy + el.height * 0.5 },
            { sx + el.width * 0.5, sy - 2 },
            { sx + el.width * 0.5, sy + el.height + 2 },
        }
        for _, pt in ipairs(outside_pts) do
            local hit = htmllayout.hit_test_dom(pt[1], pt[2])
            if hit == node then
                all_btn_ok = false
                btn_err = string.format("outside #%s unexpectedly hit button", bid)
                break
            end
        end
        if not all_btn_ok then break end
    end
    check("<button> & <input type=submit> hit-test matches exact rendered box across corners, center & nested tags", all_btn_ok, btn_err)

    local b_plain = htmldom.query_selector("#b-plain")
    local el_plain = b_plain and htmllayout.getelement(b_plain.eid) or nil
    local clicked = 0
    if b_plain and el_plain then
        htmlevents.add_listener(b_plain, "click", function() clicked = clicked + 1 end, false)
        local sx, sy = el_plain.pos.left + 20, el_plain.pos.top + 50
        htmllayout.dispatch_mouse_down(sx + el_plain.width * 0.5, sy + el_plain.height * 0.5, 0)
        htmllayout.dispatch_mouse_up(sx + 2, sy + el_plain.height * 0.5, 0)
    end
    check("<button> click fires reliably when pressing center text and releasing near button edge", clicked == 1, "clicked=" .. tostring(clicked))

    -- Verify zero container overflows across all 25 HTML pages at desktop (1400x830) & narrow (760x600) viewports
    local all_pages = {
        "projects/browser/data/html/index.html",
        "projects/browser/data/html/sample01.html",
        "projects/browser/data/html/sample02-forms.html",
        "projects/browser/data/html/tests/compliance-01-html5-semantic.html",
        "projects/browser/data/html/tests/compliance-02-css3-cascade-selectors.html",
        "projects/browser/data/html/tests/compliance-03-flexbox-layout.html",
        "projects/browser/data/html/tests/compliance-04-grid-layout.html",
        "projects/browser/data/html/tests/compliance-05-dom-events-js.html",
        "projects/browser/data/html/tests/compliance-06-interactive-controls.html",
        "projects/browser/data/html/tests/01-simple-document.html",
        "projects/browser/data/html/tests/02-inline-vs-block.html",
        "projects/browser/data/html/tests/03-attributes-quoting.html",
        "projects/browser/data/html/tests/04-classes-and-ids.html",
        "projects/browser/data/html/tests/05-css-basic-style.html",
        "projects/browser/data/html/tests/06-lists-nesting.html",
        "projects/browser/data/html/tests/07-whitespace-handling.html",
        "projects/browser/data/html/tests/08-forms-basic.html",
        "projects/browser/data/html/tests/09-images-links.html",
        "projects/browser/data/html/tests/10-text-formatting.html",
        "projects/browser/data/html/tests/css-fonts01.html",
        "projects/browser/data/html/tests/css-selectors-class.html",
        "projects/browser/data/html/tests/css-selectors-element.html",
        "projects/browser/data/html/tests/css-selectors-id.html",
        "projects/browser/data/html/tests/css-selectors-multi.html",
        "projects/browser/data/html/tests/css-simple01.html",
    }
    local ov_count = 0
    local first_ov = ""
    for _, vp in ipairs({ { 1400, 830 }, { 760, 600 } }) do
        for _, page in ipairs(all_pages) do
            htmlr.rendersize(vp[1], vp[2])
            htmle.dirty = true
            htmlr.load(mock_ctx, page)
            htmlr.render({ left = 20, top = 50 })
            local by_id = {}
            local i = 1
            while true do
                local el = htmllayout.getelement(i)
                if not el then break end
                by_id[el.id] = el
                i = i + 1
            end
            for idx = 1, i - 1 do
                local el = by_id[idx]
                local tag = el.dom_node and el.dom_node.label or el.etype or "?"
                local p = el.pid and by_id[el.pid] or nil
                if p and p.width > 0 and el.width > 0 and tag ~= "html" and tag ~= "body" and (not el.style or el.style.display ~= "none") then
                    if (el.pos.left + el.width) > (p.pos.left + p.width) + 1.0 or
                       (el.pos.top + el.height) > (p.pos.top + p.height) + 1.0 or
                       el.pos.left < p.pos.left - 1.0 or
                       el.pos.top < p.pos.top - 1.0 then
                        ov_count = ov_count + 1
                        if first_ov == "" then
                            first_ov = string.format("%s [%dx%d]: <%s> > <%s>", page:match("[^/]+$"), vp[1], vp[2], tag, tostring(p.etype))
                        end
                    end
                end
            end
        end
    end
    check("Zero container overflows across all 25 HTML pages at 1400x830 and 760x600", ov_count == 0,
        "overflows=" .. tostring(ov_count) .. " " .. first_ov)

    -- Specific containment checks for Compliance 02 (.list in .card), Compliance 03 (flex margin gap), Compliance 06 (.row in .panel)
    htmlr.rendersize(1400, 830)
    htmle.dirty = true
    htmlr.load(mock_ctx, "projects/browser/data/html/tests/compliance-02-css3-cascade-selectors.html")
    htmlr.render({ left = 20, top = 50 })
    local card = htmldom.query_selector(".card")
    local list = htmldom.query_selector(".list")
    local cel = card and htmllayout.getelement(card.eid)
    local lel = list and htmllayout.getelement(list.eid)
    check("Compliance 02 .card box fully encloses <ul class=list> rows",
        cel ~= nil and lel ~= nil and (lel.pos.top + lel.height) <= (cel.pos.top + cel.height),
        cel and lel and string.format("list_B=%.1f card_B=%.1f", lel.pos.top + lel.height, cel.pos.top + cel.height) or "nil")

    htmle.dirty = true
    htmlr.load(mock_ctx, "projects/browser/data/html/tests/compliance-03-flexbox-layout.html")
    htmlr.render({ left = 20, top = 50 })
    local frow = htmldom.query_selector(".flex-row")
    local fwrap = htmldom.query_selector(".flex-wrap-box")
    local frel = frow and htmllayout.getelement(frow.eid)
    local fwel = fwrap and htmllayout.getelement(fwrap.eid)
    check("Compliance 03 .flex-row respects margin-bottom above .flex-wrap-box",
        frel ~= nil and fwel ~= nil and fwel.pos.top >= (frel.pos.top + frel.height + 15),
        frel and fwel and string.format("row_B=%.1f wrap_T=%.1f", frel.pos.top + frel.height, fwel.pos.top) or "nil")

    htmle.dirty = true
    htmlr.load(mock_ctx, "projects/browser/data/html/tests/compliance-06-interactive-controls.html")
    htmlr.render({ left = 20, top = 50 })
    local panels = htmldom.query_selector_all(".panel")
    local c6_ok = (#panels == 3)
    local c6_msg = "panels=" .. tostring(#panels)
    for _, pnl in ipairs(panels) do
        local pel = htmllayout.getelement(pnl.eid)
        local rows = htmldom.query_selector_all(".row", pnl)
        for _, row in ipairs(rows) do
            local rel = htmllayout.getelement(row.eid)
            if not (pel and rel and (rel.pos.top + rel.height) <= (pel.pos.top + pel.height) and (rel.pos.left + rel.width) <= (pel.pos.left + pel.width)) then
                c6_ok = false
                c6_msg = "row overflowed panel"
                break
            end
        end
    end
    check("Compliance 06 all 3 .panel boxes fully enclose every .row & form control", c6_ok, c6_msg)
end

print(string.format("\nCompliance Summary: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
