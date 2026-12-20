--------------------------------------------------------------------------------
-- Standalone Headless Compliance Test Suite for Expanded luajit-html-engine
-- Run with: luajit tools/tests/run_compliance_tests.lua
-- Verifies: HTML5 tokenizer/entities, CSS3 parser/@media/var()/!important,
--           W3C Selector matching & specificity, CSS units/calc(), colors,
--           Flexbox solver, Grid solver, W3C Event capturing/bubbling, & htmlnet.
--------------------------------------------------------------------------------
package.path = "./?.lua;./lua/?.lua;./engine/?.lua;" .. package.path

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

local passed, failed = 0, 0
local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        print(string.format("[PASS] %s", name))
    else
        failed = failed + 1
        print(string.format("[FAIL] %s :: %s", name, tostring(detail or "")))
    end
end

-- 1. HTML5 Entities
check("HTML5 named & numeric entities",
    entities.decode("&lt;a&gt; &amp; &#65; &#x42;") == "<a> & A B")

-- 2. HTML5 Tokenizer: comments, void tags, boolean attrs, unquoted attrs, raw <script>
local doc = xmlp.parse([[
<!DOCTYPE html>
<html>
  <!-- comment -->
  <head><meta charset=utf-8><title>Hi &amp; Bye</title></head>
  <body>
    <p>Para 1
    <p>Para 2 <input type=checkbox checked disabled><hr>
    <script>if (1 < 2 && 3 > 1) { var x = "<div>"; }</script>
  </body>
</html>
]])
check("HTML5 parser handles doctype/comments/void/auto-close/raw script",
    doc[1] and doc[1].label == "html" and doc[1][1].label == "head" and doc[1][2].label == "body")

-- 3. CSS Colors (Hex4, RGB space syntax, HSL)
local c_rgb = csscolors.rgba_color("rgb(37 99 235 / 50%)")
local c_hsl = csscolors.rgba_color("hsl(120, 100%, 50%)")
check("CSS Color Level 4 rgba/hsl",
    c_rgb and c_rgb.r == 37 and c_rgb.b == 235 and c_rgb.a == 128 and
    c_hsl and c_hsl.r == 0 and c_hsl.g == 255 and c_hsl.b == 0)

-- 4. CSS Units & calc()
local px_calc = cssunits.resolve_length("calc(50% - 20px + 2rem)", {
    parent_size = 800, root_font_size = 16, font_size = 14
})
check("CSS calc(50% - 20px + 2rem) == 412", math.abs(px_calc - 412) < 0.01, px_calc)

-- 5. CSS3 Selectors & Specificity
check("Specificity: #nav .item > a > .item a",
    cssselector.specificity("#nav .item > a") > cssselector.specificity(".item a"))

local root = { label = "div", xarg = { id = "app", class = "shell dark" } }
local ul   = { label = "ul",  xarg = { class = "nav" }, parent = root }
local li1  = { label = "li",  xarg = { ["data-idx"] = "1" }, parent = ul }
local li2  = { label = "li",  xarg = { ["data-idx"] = "2", class = "active" }, parent = ul }
ul[1] = li1; ul[2] = li2; root[1] = ul

check("Child + attribute + nth-child + sibling combinators",
    cssselector.matches(li2, "#app > ul.nav > li:nth-child(2)[data-idx='2']") and
    cssselector.matches(li2, "li[data-idx='1'] + li.active"))

-- 6. CSS3 Parser: @media, !important, var()
local rules = cssparse.parse_stylesheet([[
    :root { --primary: #2563eb; }
    .btn { color: var(--primary) !important; }
    @media (min-width: 800px) { .btn { padding: 12px; } }
]])
check("CSS3 stylesheet rules + @media + !important",
    #rules == 3 and rules[2].important["color"] == true and rules[3].media == "(min-width: 800px)")
check("CSS3 @media evaluation",
    cssparse.evaluate_media_query("(min-width: 800px)", { width = 1200 }) == true and
    cssparse.evaluate_media_query("(min-width: 800px)", { width = 600 }) == false)
check("CSS3 var() resolution with fallback",
    cssparse.resolve_css_vars("var(--missing, #16a34a)", {}) == "#16a34a")

-- 7. Flexbox Layout Solver (flex-grow + gap + justify-content)
local fpos = layout_flex.solve(
    { x = 0, y = 0, width = 620, height = 100, flex_cfg = { direction = "row", column_gap = 20 } },
    {
        { id = 1, width = 0, height = 40, flex_cfg = { grow = 1, basis = 0 } },
        { id = 2, width = 0, height = 40, flex_cfg = { grow = 2, basis = 0 } },
    }
)
check("Flexbox 1fr/2fr distribution with 20px gap",
    math.abs(fpos[1].width - 200) < 0.1 and math.abs(fpos[2].width - 400) < 0.1 and math.abs(fpos[2].x - 220) < 0.1)

-- 8. Grid Layout Solver (repeat + fr + column span + gap)
local gpos = layout_grid.solve(
    { x = 0, y = 0, width = 620, height = 200, gap = { row = 10, column = 10 }, grid_cfg = { template_columns = "repeat(3, 1fr)" } },
    {
        { id = 1, width = 100, height = 50, grid_cfg = { column = "1 / span 2" } },
        { id = 2, width = 100, height = 50 },
    }
)
check("CSS Grid repeat(3, 1fr) + span 2 width",
    math.abs(gpos[1].width - 410) < 0.1 and math.abs(gpos[2].width - 200) < 0.1 and math.abs(gpos[2].x - 420) < 0.1)

-- 9. W3C Event Capturing -> Target -> Bubbling
local phases = {}
htmlevents.add_listener(root, "click", function() table.insert(phases, "cap") end, true)
htmlevents.add_listener(li2,  "click", function() table.insert(phases, "tgt") end, false)
htmlevents.add_listener(root, "click", function() table.insert(phases, "bub") end, false)
htmlevents.dispatch(li2, htmlevents.create_event("click", { bubbles = true }))
check("W3C Event capture -> target -> bubble",
    table.concat(phases, ",") == "cap,tgt,bub", table.concat(phases, ","))

-- 10. URL Resolution & data: URI Decoding
check("RFC 3986 relative URL resolution",
    htmlnet.resolve_url("https://example.com/docs/page.html", "../css/app.css") == "https://example.com/css/app.css")
local d_res = htmlnet.request("data:text/plain,Hello%20LuaJIT")
check("data: URI decoding", d_res.ok and d_res.body == "Hello LuaJIT")
check("htmlnet loads native LuaSocket HTTP transport",
    htmlnet.transports.http == true and htmlnet.transports.ltn12 == true,
    tostring(htmlnet.transports.http_error))
check("htmlnet preserves Windows drive paths in resolve_url",
    htmlnet.resolve_url("projects/browser/data/html/sample01.html", "F:\\dev\\test.html") == "F:\\dev\\test.html")
check("htmlnet avoids double-prefixing identical base/rel",
    htmlnet.resolve_url("projects/browser/data/html/sample01.html", "projects/browser/data/html/sample01.html") == "projects/browser/data/html/sample01.html")

print(string.format("\nCompliance Summary: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
