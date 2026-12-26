--------------------------------------------------------------------------------
-- Expanded HTML5 / CSS3 DOM Pipeline for luajit-html-engine
-- Implements:
--   * Full CSS3 cascade with selector specificity, !important, inline styles,
--     CSS custom properties (var()), @media queries, and selective inheritance
--   * Preserves element-mutated typography/list/notextprocess state cleanly
--   * Text nodes always stay inline and never re-parse container box shorthands
--   * External stylesheet & script loading via htmlnet.lua
--   * Real inline/external <script> collection & Duktape execution hook
--------------------------------------------------------------------------------
local tinsert      = table.insert
local tremove      = table.remove

local xmlp         = require("engine.libs.xmlparser")
local htmle        = require("engine.libs.htmlelements")
local htmlelements = htmle.elements
local layout       = require("engine.libs.htmllayout")
local libstyle     = require("engine.libs.elements-style")
local htmlevents   = require("engine.libs.htmlevents")
local htmlnet      = require("engine.libs.htmlnet")
local cssselector  = require("engine.libs.styles.cssselector")
local pcss         = require("lua.cssparse")
local utils        = require("lua.utils")

local dom = {
    root       = nil,
    elookup    = {},
    nodeid     = 0,
    styles     = {},
    selectors  = {},
    rules      = {},
    keyframes  = {},
    scripts    = {},
    title      = "Untitled",
    base_url   = "",
    js_runner         = nil, -- callback(code, filename) wired by browser.lua
    on_before_scripts = nil, -- callback(url, frame) wired by browser.lua
}

-- Inheritable CSS properties per CSS Cascading Level 4.
-- Note: font-size, font-weight, and font-style are inherited via their resolved
-- numeric fields (textsize, fontweight, fontstyle) so UA element defaults like
-- <h1>, <b>, <i> are not clobbered by an ancestor's raw string declaration.
local INHERITED_PROPS = {
    ["color"]           = true,
    ["font-family"]     = true,
    ["text-align"]      = true,
    ["text-transform"]  = true,
    ["letter-spacing"]  = true,
    ["word-spacing"]    = true,
    ["white-space"]     = true,
    ["visibility"]      = true,
    ["cursor"]          = true,
    ["list-style-type"] = true,
}

-- CSS properties whose runtime fields on `style` hold strict Lua numbers or
-- tables ({top,right,bottom,left} or RGBA). Raw cascaded CSS strings for these
-- keys are stored in `style._css` so UA element defaults / pre-open helpers
-- never crash by indexing a string or comparing a string with a number.
local TYPED_CSS_PROPS = {
    ["margin"]           = true,
    ["padding"]          = true,
    ["border"]           = true,
    ["width"]            = true,
    ["height"]           = true,
    ["border-radius"]    = true,
    ["opacity"]          = true,
    ["z-index"]          = true,
    ["color"]            = true,
    ["background-color"] = true,
}

local styleempty = {
    textsize   = htmle.FONT_SIZES.p,
    linesize   = htmle.FONT_SIZES.p * 1.5,
    width      = 0,
    height     = 0,
    margin     = { top = 0, bottom = 0, left = 0, right = 0 },
    padding    = { top = 0, bottom = 0, left = 0, right = 0 },
    border     = { top = 0, bottom = 0, left = 0, right = 0 },
    opacity    = 1.0,
    visibility = "visible",
    position   = "static",
    css_vars   = {},
}

local stylestack = {}
local curr_node  = nil

--------------------------------------------------------------------------------
dom.reset = function()
    dom.root      = { parent = nil, children = {}, eid = nil }
    dom.elookup   = {}
    dom.nodeid    = 0
    dom.styles    = {}
    dom.selectors = {}
    dom.rules     = {}
    dom.keyframes = {}
    dom.scripts   = {}
    dom.title     = "Untitled"
    stylestack    = {}
    stylestack[1] = deepcopy(styleempty)
    curr_node     = dom.root
    htmlevents.clear_all()
    return dom.root
end

--------------------------------------------------------------------------------
dom.delnode = function(node)
    if node == nil then return nil end
    local oldnode = nil
    if node.parent and node.parent.children then
        local remove = nil
        for i, v in ipairs(node.parent.children) do
            if v == node or (node.eid and v.eid == node.eid) then
                remove = i
                oldnode = v
                break
            end
        end
        if remove then tremove(node.parent.children, remove) end
    end
    return oldnode
end

dom.delelement = function(eid)
    return dom.delnode(dom.elookup[eid])
end

dom.getelement = function(eid)
    return dom.elookup[eid]
end

dom.getparent = function(node)
    return node and node.parent or nil
end

dom.addstylesource = function(styledata)
    tinsert(dom.styles, styledata)
    return #dom.styles
end

--------------------------------------------------------------------------------
-- Traverse DOM nodes in pre-order / post-order while linking `.parent` pointers
--------------------------------------------------------------------------------
dom.traversenodes = function(ctx, node, funcs, parent)
    if node and type(node) == "table" then
        if parent and node.parent == nil then
            node.parent = parent
        end
        if funcs.pre then funcs.pre(ctx, node) end
        for k = 1, #node do
            local v = node[k]
            if type(v) == "table" then
                v.parent = node
                dom.traversenodes(ctx, v, funcs, node)
            end
        end
        if funcs.post then funcs.post(ctx, node) end
    end
end

--------------------------------------------------------------------------------
-- Decode CSS stylesheets into ordered CSS3 rules + @font-face + @keyframes
--------------------------------------------------------------------------------
dom.processstyles = function()
    dom.rules = {}
    dom.selectors = {}
    dom.keyframes = {}
    local order = 0

    for _, v in ipairs(dom.styles) do
        if type(v.data) == "string" and #v.data > 0 then
            local fonts = pcss.preprocess_fonts(v.data)
            for _, fv in ipairs(fonts) do
                if dom.renderCtx and dom.renderCtx.add_font then
                    dom.renderCtx.add_font(fv.family, fv.src)
                end
            end

            local rules, kf, next_order = pcss.parse_stylesheet(v.data, order)
            order = next_order
            for _, r in ipairs(rules) do
                tinsert(dom.rules, r)
            end
            for k, kf_body in pairs(kf) do
                dom.keyframes[k] = kf_body
            end

            local legacy = pcss.parse_css(v.data)
            utils.tmerge(dom.selectors, legacy)
        end
    end
end

--------------------------------------------------------------------------------
-- Execute collected inline & external <script> tags via registered Duktape runner
--------------------------------------------------------------------------------
dom.processscripts = function()
    if type(dom.js_runner) ~= "function" then return end
    for idx, sc in ipairs(dom.scripts) do
        if sc.code and #sc.code > 0 then
            dom.js_runner(sc.code, sc.src or ("<inline-script-" .. tostring(idx) .. ">"))
        end
    end
end

--------------------------------------------------------------------------------
-- Collect <style>, <link rel="stylesheet">, <title>, <base>, and <script>
--------------------------------------------------------------------------------
local stylefuncs = {}
stylefuncs.pre = function(ctx, xml)
    if not xml.label then return end
    local lbl = xml.label:lower()
    local xarg = xml.xarg or {}

    if lbl == "base" and xarg.href then
        dom.base_url = xarg.href
        htmlnet.base_url = xarg.href
    elseif lbl == "title" and type(xml[1]) == "string" then
        dom.title = xml[1]:match("^%s*(.-)%s*$")
    elseif lbl == "style" then
        local chunks = {}
        for k = 1, #xml do
            if type(xml[k]) == "string" then
                tinsert(chunks, xml[k])
            end
        end
        if #chunks > 0 then
            dom.addstylesource({
                data    = table.concat(chunks, "\n"),
                srctype = "style",
                node    = xml.parent,
            })
        end
    elseif lbl == "link" then
        local rel = (xarg.rel or "stylesheet"):lower()
        if xarg.href and rel:find("stylesheet", 1, true) then
            local resp = htmlnet.get(xarg.href)
            local css_data = (resp and resp.ok) and resp.body or utils.loaddata(xarg.href)
            if css_data then
                dom.addstylesource({
                    data    = css_data,
                    srctype = "link",
                    href    = xarg.href,
                    node    = xml.parent,
                })
            end
        end
    elseif lbl == "script" then
        local stype = (xarg.type or "text/javascript"):lower()
        if stype == "" or stype:find("javascript", 1, true) or stype == "module" then
            if xarg.src then
                local resp = htmlnet.get(xarg.src)
                if resp and resp.ok and resp.body then
                    tinsert(dom.scripts, { src = xarg.src, code = resp.body })
                end
            else
                local chunks = {}
                for k = 1, #xml do
                    if type(xml[k]) == "string" then
                        tinsert(chunks, xml[k])
                    end
                end
                if #chunks > 0 then
                    tinsert(dom.scripts, { src = nil, code = table.concat(chunks, "\n") })
                end
            end
        end
    end
end
stylefuncs.post = function(ctx, xml) end

--------------------------------------------------------------------------------
-- Compute Cascaded CSS3 Style for a DOM Element
-- Implements: Inheritance -> Matched Rules sorted by (specificity, order)
--             -> Inline style="..." -> !important overrides -> var() resolution
--------------------------------------------------------------------------------
local function compute_cascaded_style(xml, parent_style, viewport)
    local style = deepcopy(styleempty)
    style.pstyle = parent_style
    style.css_vars = {}
    style._css = {}
    if parent_style then
        if parent_style.css_vars then
            for vk, vv in pairs(parent_style.css_vars) do
                style.css_vars[vk] = vv
            end
        end
        style.textsize      = tonumber(parent_style.textsize) or style.textsize
        style.linesize      = tonumber(parent_style.linesize) or style.linesize
        style.fontweight    = parent_style.fontweight
        style.fontstyle     = parent_style.fontstyle
        style.fontface      = parent_style.fontface
        style.notextprocess = parent_style.notextprocess
        if parent_style.list then
            style.list = deepcopy(parent_style.list)
        end
        for prop in pairs(INHERITED_PROPS) do
            if parent_style[prop] ~= nil then
                if prop == "color" then
                    if type(parent_style.color) == "table" then
                        style.color = parent_style.color
                    end
                else
                    style[prop] = parent_style[prop]
                end
            end
        end
    end

    local state = htmlevents.get_state()
    local matched = {}

    -- Match all stylesheet rules respecting @media queries
    for _, rule in ipairs(dom.rules) do
        if (not rule.media or pcss.evaluate_media_query(rule.media, viewport)) and
           cssselector.matches_parsed(xml, rule.parsed, state) then
            tinsert(matched, rule)
        end
    end

    -- Sort matched rules by ascending (specificity, source order)
    table.sort(matched, function(a, b)
        if a.specificity ~= b.specificity then
            return a.specificity < b.specificity
        end
        return a.order < b.order
    end)

    -- Collect cascaded declarations into raw_css (respecting specificity, inline, !important)
    local raw_css = style._css
    local imp_props = {}
    for _, rule in ipairs(matched) do
        for vk, vv in pairs(rule.custom_vars or {}) do
            style.css_vars[vk] = vv
        end
        for k, v in pairs(rule.declarations) do
            if k:sub(1, 2) ~= "--" then
                if rule.important[k] then
                    imp_props[k] = v
                elseif imp_props[k] == nil then
                    raw_css[k] = v
                end
            end
        end
    end

    -- Apply inline style="..." attribute (higher specificity than stylesheet rules)
    local inline_str = xml.xarg and xml.xarg.style
    if type(inline_str) == "string" and #inline_str > 0 then
        local idecls, iimp, ivars = pcss.parse_inline_style(inline_str)
        for vk, vv in pairs(ivars) do
            style.css_vars[vk] = vv
        end
        for k, v in pairs(idecls) do
            if k:sub(1, 2) ~= "--" then
                if iimp[k] then
                    imp_props[k] = v
                elseif imp_props[k] == nil then
                    raw_css[k] = v
                end
            end
        end
    end

    -- Apply !important declarations last
    for k, v in pairs(imp_props) do
        raw_css[k] = v
    end

    -- Resolve var(--name, fallback) references and mirror non-colliding keys onto style
    for k, v in pairs(raw_css) do
        if type(v) == "string" and v:find("var(", 1, true) then
            v = pcss.resolve_css_vars(v, style.css_vars)
            raw_css[k] = v
        end
        if not TYPED_CSS_PROPS[k] then
            style[k] = v
        end
    end

    return style
end

--------------------------------------------------------------------------------
-- Build a clean inherited style for an inline text node without copying
-- container box decorations (background, border, shadow, explicit width/height)
--------------------------------------------------------------------------------
local function make_text_style(currstyle)
    local style = deepcopy(styleempty)
    style.pstyle        = currstyle
    style.etype         = "text"
    style.display       = (currstyle and currstyle.display == "none") and "none" or "inline"
    style.textsize      = (currstyle and tonumber(currstyle.textsize)) or style.textsize
    style.linesize      = (currstyle and tonumber(currstyle.linesize)) or style.linesize
    style.fontweight    = currstyle and currstyle.fontweight or nil
    style.fontstyle     = currstyle and currstyle.fontstyle or nil
    style.fontface      = currstyle and currstyle.fontface or nil
    local pcol          = currstyle and currstyle.color
    style.color         = (type(pcol) == "table") and pcol or nil
    style["text-align"] = currstyle and currstyle["text-align"] or nil
    style.text_transform = currstyle and currstyle.text_transform or nil
    style.white_space   = currstyle and currstyle.white_space or nil
    style.visibility    = (currstyle and currstyle.visibility) or "visible"
    style.opacity       = (currstyle and tonumber(currstyle.opacity)) or 1.0
    style.list          = currstyle and currstyle.list or nil
    -- Preserve right margin from parent so word wrapping respects blockquote/container margins
    style.margin.right  = (currstyle and type(currstyle.margin) == "table" and tonumber(currstyle.margin.right)) or 0
    return style
end

--------------------------------------------------------------------------------
-- DOM Construction Traversal
--------------------------------------------------------------------------------
local nodefuncs = {}
nodefuncs.pre = function(ctx, xml)
    local currstyle = stylestack[#stylestack]
    local viewport = {
        width  = dom.ctx and dom.ctx.frame and dom.ctx.frame.width or 1280,
        height = dom.ctx and dom.ctx.frame and dom.ctx.frame.height or 720,
    }
    local style
    local g = {
        ctx       = ctx,
        cursor    = dom.ctx.cursor,
        frame     = dom.ctx.frame,
        lineboxes = dom.ctx.lineboxes,
    }

    local label = xml.label and string.lower(xml.label) or nil
    if label then
        xml.label = label
        xml.xarg = xml.xarg or {}
        if label == "text" then
            style = make_text_style(currstyle)
        else
            style = compute_cascaded_style(xml, currstyle, viewport)
        end
        style.etype = label

        -- Fallback to generic span handler for unknown custom HTML elements
        local iselement = htmlelements[label] or htmlelements["span"]
        if iselement and iselement.opened then
            iselement.opened(g, style, xml)
        end
        tinsert(stylestack, style)
    else
        style = deepcopy(currstyle)
    end

    -- Convert inline string children into text nodes unless skipped (script/style/etc.)
    if style.notextprocess == nil and style.display ~= "none" then
        for k = 1, #xml do
            local v = xml[k]
            if type(v) == "string" and not v:find("DOCTYPE", 1, true) then
                xml[k] = {
                    label  = "text",
                    xarg   = { text = v },
                    parent = xml,
                }
            end
        end
    end

    xml.g     = g
    xml.style = style
    if xml.eid then
        dom.elookup[xml.eid] = xml
    end
end

nodefuncs.post = function(ctx, xml)
    local label = xml.label
    if label then
        local style = stylestack[#stylestack]
        local g     = xml.g
        local iselement = htmlelements[label] or htmlelements["span"]
        if iselement and iselement.closed then
            iselement.closed(g, style, xml)
            if style.elementid then
                local element = layout.getelement(style.elementid)
                if element then
                    xml.geom = layout.getelementdim(element.id)
                end
            end
        end
        tremove(stylestack)
    end
end

--------------------------------------------------------------------------------
-- Public Document Loaders
--------------------------------------------------------------------------------
dom.loadxmlfile = function(self, filename, frame, cursor)
    -- Reset layout and cursor cleanly on every fresh document load
    layout.reset()
    if cursor then
        cursor.top          = 0.0
        cursor.left         = 0.0
        cursor.element_top  = nil
        cursor.element_left = nil
    end

    dom.ctx = {
        frame     = frame,
        cursor    = cursor,
        lineboxes = {},
    }
    dom.renderCtx = self.renderCtx
    curr_node = dom.reset()
    local resp = htmlnet.request({ url = filename, method = "GET", base_url = "" })
    local resolved_url = (resp and resp.url and #resp.url > 0) and resp.url or filename
    dom.base_url = resolved_url
    htmlnet.base_url = resolved_url

    local xml_str = (resp and resp.ok) and resp.body or utils.loaddata(filename)
    local xmldata = xmlp.parse(xml_str or "")
    dom.loadxml(xmldata)
end

dom.loadxmldata = function(self, data, frame, cursor)
    layout.reset()
    if cursor then
        cursor.top          = 0.0
        cursor.left         = 0.0
        cursor.element_top  = nil
        cursor.element_left = nil
    end
    dom.ctx = {
        frame     = frame,
        cursor    = cursor,
        lineboxes = {},
    }
    dom.renderCtx = self.renderCtx
    curr_node = dom.reset()
    if type(data) == "string" then
        data = xmlp.parse(data)
    end
    dom.loadxml(data)
end

dom.loadcborfile = function(self, cbordata, frame, cursor)
    layout.reset()
    dom.ctx = {
        frame     = frame,
        cursor    = cursor,
        lineboxes = {},
    }
    dom.renderCtx = self.renderCtx
    curr_node = dom.reset()
    if type(cbordata) == "table" then
        dom.loadxml(cbordata)
    end
end

dom.loadcbor = function(xmldata)
    dom.loadxml(xmldata)
end

dom.loadxml = function(xmldata)
    dom.xmldoc = xmldata
    htmlevents.dom_root = xmldata
    dom.traversenodes(dom.renderCtx, dom.xmldoc, stylefuncs, nil)
    dom.processstyles()
    dom.traversenodes(dom.renderCtx, dom.xmldoc, nodefuncs, nil)
    -- Clean up circular pstyle references for serialization safety
    dom.traversenodes(dom.renderCtx, dom.xmldoc, {
        pre = function(ctx, xml)
            if xml.style and xml.style.pstyle then xml.style.pstyle = nil end
        end,
        post = function() end,
    }, nil)
    if type(dom.on_before_scripts) == "function" then
        dom.on_before_scripts(dom.base_url or "", dom.ctx and dom.ctx.frame)
    end
    dom.processscripts()
end

dom.layout = function(frame, cursor)
    dom.traversenodes(dom.renderCtx, dom.xmldoc, {
        pre = function() end,
        post = function(ctx, xml)
            if xml.label then
                local iselement = htmlelements[xml.label]
                if iselement and iselement.layout then
                    iselement.layout(ctx, xml)
                end
            end
        end,
    }, nil)
end

dom.render = function(frame, cursor)
    -- Layout tree is already built; reserved for dynamic reflow hooks
end

--------------------------------------------------------------------------------
-- CSS Selector Query Helpers (used by Duktape DOM bridge & scripts)
--------------------------------------------------------------------------------
dom.query_selector = function(selector, root)
    return cssselector.query_selector(root or dom.xmldoc, selector, htmlevents.get_state())
end

dom.query_selector_all = function(selector, root)
    return cssselector.query_selector_all(root or dom.xmldoc, selector, htmlevents.get_state())
end

dom.stylenone = function()
    return deepcopy(styleempty)
end

return dom
