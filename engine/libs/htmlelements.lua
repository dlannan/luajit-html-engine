--------------------------------------------------------------------------------
-- Expanded HTML5 Element Registry for luajit-html-engine
-- Covers 70+ standard HTML5 elements across headings, text, semantic layout,
-- forms, tables, lists, media, canvas, metadata, styles, and scripts.
--------------------------------------------------------------------------------
local htmlelements   = {}
local dirty_elements = true
local common         = require("engine.libs.elements-common")
local libstyle       = require("engine.libs.elements-style")
local layout         = require("engine.libs.htmllayout")

local headings       = require("engine.libs.elements.headings")
local semantic_block = require("engine.libs.elements.semantic_block")
local inline_format  = require("engine.libs.elements.inline_format")
local pre_code       = require("engine.libs.elements.pre_code")
local dl_list        = require("engine.libs.elements.dl_list")
local table_section  = require("engine.libs.elements.table_section")
local select_el      = require("engine.libs.elements.select")
local fieldset_el    = require("engine.libs.elements.fieldset")
local progress_el    = require("engine.libs.elements.progress")
local meta_head      = require("engine.libs.elements.meta_head")
local svg_legacy     = require("engine.libs.elements.svg_legacy")

-- Headings
htmlelements["h1"] = headings
htmlelements["h2"] = headings
htmlelements["h3"] = headings
htmlelements["h4"] = headings
htmlelements["h5"] = headings
htmlelements["h6"] = headings

-- Text & Inline Formatting
htmlelements["a"]          = require("engine.libs.elements.anchor")
htmlelements["span"]       = require("engine.libs.elements.span")
htmlelements["text"]       = require("engine.libs.elements.text")
htmlelements["p"]          = require("engine.libs.elements.text_paragraph")
htmlelements["i"]          = require("engine.libs.elements.text_italics")
htmlelements["em"]         = require("engine.libs.elements.text_italics")
htmlelements["b"]          = require("engine.libs.elements.text_bold")
htmlelements["strong"]     = require("engine.libs.elements.text_bold")
htmlelements["u"]          = require("engine.libs.elements.text_underline")
htmlelements["s"]          = require("engine.libs.elements.text_strikethrough")
htmlelements["br"]         = require("engine.libs.elements.br")
htmlelements["hr"]         = require("engine.libs.elements.hr")
htmlelements["blockquote"] = require("engine.libs.elements.blockquote")
htmlelements["pre"]        = pre_code
htmlelements["code"]       = pre_code
htmlelements["kbd"]        = pre_code
htmlelements["samp"]       = pre_code

for _, tag in ipairs({ "small", "mark", "sub", "sup", "del", "ins", "abbr", "cite", "q", "time", "var" }) do
    htmlelements[tag] = inline_format
end

-- Semantic HTML5 Block Containers
htmlelements["body"] = require("engine.libs.elements.body")
htmlelements["html"] = require("engine.libs.elements.html")
htmlelements["div"]  = require("engine.libs.elements.div")
for _, tag in ipairs({ "section", "article", "nav", "header", "footer", "main", "aside", "figure", "figcaption", "address", "details", "summary", "dialog" }) do
    htmlelements[tag] = semantic_block
end

-- Lists
htmlelements["ol"] = require("engine.libs.elements.list_ordered")
htmlelements["ul"] = require("engine.libs.elements.list_unordered")
htmlelements["li"] = require("engine.libs.elements.list_li")
htmlelements["dl"] = dl_list
htmlelements["dt"] = dl_list
htmlelements["dd"] = dl_list

-- Tables
htmlelements["table"]    = require("engine.libs.elements.table")
htmlelements["th"]       = require("engine.libs.elements.table_th")
htmlelements["tr"]       = require("engine.libs.elements.table_tr")
htmlelements["td"]       = require("engine.libs.elements.table_td")
htmlelements["thead"]    = table_section
htmlelements["tbody"]    = table_section
htmlelements["tfoot"]    = table_section
htmlelements["caption"]  = table_section
htmlelements["colgroup"] = table_section
htmlelements["col"]      = table_section

-- Forms, Controls & Media
htmlelements["img"]      = require("engine.libs.elements.img")
htmlelements["canvas"]   = require("engine.libs.elements.canvas")
htmlelements["button"]   = require("engine.libs.elements.button")
htmlelements["form"]     = require("engine.libs.elements.form")
htmlelements["label"]    = require("engine.libs.elements.label")
htmlelements["input"]    = require("engine.libs.elements.input")
htmlelements["textarea"] = require("engine.libs.elements.textarea")
htmlelements["select"]   = select_el
htmlelements["option"]   = select_el
htmlelements["optgroup"] = select_el
htmlelements["fieldset"] = fieldset_el
htmlelements["legend"]   = fieldset_el
htmlelements["progress"] = progress_el
htmlelements["meter"]    = progress_el

-- Script, Style, Metadata & Head
htmlelements["script"]   = require("engine.libs.elements.script")
htmlelements["style"]    = require("engine.libs.elements.style")
htmlelements["link"]     = require("engine.libs.elements.link")
htmlelements["head"]     = require("engine.libs.elements.head")
htmlelements["title"]    = require("engine.libs.elements.head_title")
htmlelements["meta"]     = meta_head
htmlelements["base"]     = meta_head
htmlelements["noscript"] = meta_head
htmlelements["template"] = svg_legacy.template

-- Inline SVG & Legacy HTML Tags
htmlelements["svg"]      = svg_legacy.svg
for _, tag in ipairs({ "path", "g", "defs", "use", "rect", "circle", "ellipse", "line", "polyline", "polygon", "clippath", "lineargradient", "radialgradient", "stop", "mask", "symbol", "desc", "metadata", "filter", "fegaussianblur", "feoffset", "feblend", "fecolormatrix" }) do
    htmlelements[tag] = svg_legacy.svg_child
end
htmlelements["center"]   = svg_legacy.center
htmlelements["nobr"]     = svg_legacy.nobr
htmlelements["font"]     = svg_legacy.font
htmlelements["wbr"]      = svg_legacy.wbr

return {
    FONT_SIZES     = libstyle.FONT_SIZES,
    addtextobject  = layout.addtextobject,
    defaultmargin  = libstyle.defaultmargin,
    defaultpadding = libstyle.defaultpadding,
    defaultborder  = libstyle.defaultborder,
    elements       = htmlelements,
    init           = layout.init,
    drawall        = layout.drawall,
    reset          = layout.reset,
    dirty          = dirty_elements,
}
