--------------------------------------------------------------------------------
-- W3C DOM Level 3 Event System & Interactive State Manager for luajit-html-engine
-- Implements:
--   * Capturing -> At-Target -> Bubbling event dispatch
--   * stopPropagation(), stopImmediatePropagation(), preventDefault()
--   * Interactive pseudo-class state (:hover chain, :active, :focus)
--   * jQuery-style Lua query(selector):on(type, fn) API
--   * Duktape JS event callback bridge
--------------------------------------------------------------------------------
local cssselector = require("engine.libs.styles.cssselector")
local tinsert     = table.insert
local tremove     = table.remove

local events = {
    listeners     = {},   -- [node] = { [event_type] = { { fn, capture }, ... } }
    hover_set     = {},   -- set of currently hovered DOM nodes
    active_node   = nil,
    focus_node    = nil,
    dom_root      = nil,
    js_dispatcher = nil,  -- optional callback(node_id, event_obj) into Duktape
    on_navigate   = nil,  -- optional callback(href) when <a> is clicked
    on_submit     = nil,  -- optional callback(form_node)
    on_state_dirty = nil, -- optional callback() when :hover/:focus/:active changes
}

--------------------------------------------------------------------------------
-- Create a W3C-like Event object
--------------------------------------------------------------------------------
function events.create_event(etype, init)
    init = init or {}
    local ev = {
        type                  = etype,
        bubbles               = (init.bubbles ~= nil) and init.bubbles or true,
        cancelable            = (init.cancelable ~= nil) and init.cancelable or true,
        target                = init.target,
        currentTarget         = nil,
        eventPhase            = 0, -- 1=CAPTURING, 2=AT_TARGET, 3=BUBBLING
        defaultPrevented      = false,
        propagationStopped    = false,
        immediateStopped      = false,
        clientX               = init.clientX or 0,
        clientY               = init.clientY or 0,
        button                = init.button or 0,
        key                   = init.key or "",
        keyCode               = init.keyCode or 0,
        charCode              = init.charCode or 0,
        deltaX                = init.deltaX or 0,
        deltaY                = init.deltaY or 0,
        detail                = init.detail,
    }
    function ev:preventDefault()
        if self.cancelable then self.defaultPrevented = true end
    end
    function ev:stopPropagation()
        self.propagationStopped = true
    end
    function ev:stopImmediatePropagation()
        self.propagationStopped = true
        self.immediateStopped = true
    end
    return ev
end

--------------------------------------------------------------------------------
-- Attach / Remove event listeners on a DOM node
--------------------------------------------------------------------------------
function events.add_listener(node, etype, fn, capture)
    if not node or not etype or type(fn) ~= "function" then return end
    events.listeners[node] = events.listeners[node] or {}
    events.listeners[node][etype] = events.listeners[node][etype] or {}
    tinsert(events.listeners[node][etype], { fn = fn, capture = (capture == true) })
end

function events.remove_listener(node, etype, fn, capture)
    if not (node and events.listeners[node] and events.listeners[node][etype]) then return end
    local list = events.listeners[node][etype]
    for i = #list, 1, -1 do
        if list[i].fn == fn and list[i].capture == (capture == true) then
            tremove(list, i)
        end
    end
end

function events.clear_all()
    events.listeners   = {}
    events.hover_set   = {}
    events.active_node = nil
    events.focus_node  = nil
end

--------------------------------------------------------------------------------
-- Build ancestor path from root down to target node
--------------------------------------------------------------------------------
local function build_path(target)
    local path = {}
    local cur = target
    while cur do
        tinsert(path, 1, cur)
        cur = cur.parent
    end
    return path
end

local function invoke_node_listeners(node, ev, capture_phase)
    local by_node = events.listeners[node]
    if by_node and by_node[ev.type] then
        local snapshot = {}
        for i, entry in ipairs(by_node[ev.type]) do snapshot[i] = entry end
        for _, entry in ipairs(snapshot) do
            if ev.immediateStopped then break end
            if ev.eventPhase == 2 or entry.capture == capture_phase then
                entry.fn(ev)
            end
        end
    end
    -- Bridge to Duktape JS listeners on matching node ID
    if not ev.immediateStopped and events.js_dispatcher and node.id then
        events.js_dispatcher(node.id, ev, capture_phase)
    end
end

--------------------------------------------------------------------------------
-- W3C Capturing -> At-Target -> Bubbling Event Dispatch
--------------------------------------------------------------------------------
function events.dispatch(target, ev)
    if not target or not ev then return false end
    ev.target = target
    local path = build_path(target)
    local n = #path

    -- Phase 1: CAPTURING_PHASE (root -> parent of target)
    ev.eventPhase = 1
    for i = 1, n - 1 do
        if ev.propagationStopped then break end
        ev.currentTarget = path[i]
        invoke_node_listeners(path[i], ev, true)
    end

    -- Phase 2: AT_TARGET
    if not ev.propagationStopped then
        ev.eventPhase = 2
        ev.currentTarget = target
        invoke_node_listeners(target, ev, false)
    end

    -- Phase 3: BUBBLING_PHASE (parent of target -> root)
    if ev.bubbles and not ev.propagationStopped then
        ev.eventPhase = 3
        for i = n - 1, 1, -1 do
            if ev.propagationStopped then break end
            ev.currentTarget = path[i]
            invoke_node_listeners(path[i], ev, false)
        end
    end

    -- Default browser actions (if not preventDefault())
    if not ev.defaultPrevented then
        if ev.type == "click" then
            -- Walk up to find <a> href or <input type="checkbox/radio">
            local cur = target
            while cur do
                local lbl = cur.label and cur.label:lower() or ""
                if lbl == "a" and cur.xarg and cur.xarg.href and events.on_navigate then
                    events.on_navigate(cur.xarg.href)
                    break
                elseif lbl == "input" and cur.xarg then
                    local itype = (cur.xarg.type or "text"):lower()
                    if itype == "checkbox" then
                        if cur.xarg.checked ~= nil then cur.xarg.checked = nil else cur.xarg.checked = "checked" end
                        if events.on_state_dirty then events.on_state_dirty() end
                        events.dispatch(cur, events.create_event("change", { bubbles = true }))
                        break
                    elseif itype == "submit" and events.on_submit then
                        local p = cur.parent
                        while p and p.label ~= "form" do p = p.parent end
                        if p then events.on_submit(p) end
                        break
                    end
                end
                cur = cur.parent
            end
        end
    end

    return not ev.defaultPrevented
end

--------------------------------------------------------------------------------
-- Interactive Hover / Focus / Active State Helpers
--------------------------------------------------------------------------------
function events.update_hover(target_node, x, y)
    local new_hover = {}
    local cur = target_node
    while cur do
        new_hover[cur] = true
        cur = cur.parent
    end

    local changed = false
    for old_n in pairs(events.hover_set) do
        if not new_hover[old_n] then
            changed = true
            events.dispatch(old_n, events.create_event("mouseleave", { bubbles = false, clientX = x, clientY = y }))
        end
    end
    for new_n in pairs(new_hover) do
        if not events.hover_set[new_n] then
            changed = true
            events.dispatch(new_n, events.create_event("mouseenter", { bubbles = false, clientX = x, clientY = y }))
        end
    end

    events.hover_set = new_hover
    if target_node then
        events.dispatch(target_node, events.create_event("mousemove", { bubbles = true, clientX = x, clientY = y }))
    end
    if changed and events.on_state_dirty then events.on_state_dirty() end
end

function events.set_focus(node)
    if events.focus_node == node then return end
    local prev = events.focus_node
    events.focus_node = node
    if prev then
        events.dispatch(prev, events.create_event("blur", { bubbles = false }))
    end
    if node then
        events.dispatch(node, events.create_event("focus", { bubbles = false }))
    end
    if events.on_state_dirty then events.on_state_dirty() end
end

function events.handle_mousedown(target_node, x, y, button)
    events.active_node = target_node
    if target_node then
        events.set_focus(target_node)
        events.dispatch(target_node, events.create_event("mousedown", { bubbles = true, clientX = x, clientY = y, button = button }))
    end
end

function events.handle_mouseup(target_node, x, y, button)
    local was_active = events.active_node
    events.active_node = nil
    if target_node then
        events.dispatch(target_node, events.create_event("mouseup", { bubbles = true, clientX = x, clientY = y, button = button }))
        if was_active == target_node then
            events.dispatch(target_node, events.create_event("click", { bubbles = true, clientX = x, clientY = y, button = button }))
        end
    end
end

function events.get_state()
    return {
        hover_set   = events.hover_set,
        focus_node  = events.focus_node,
        active_node = events.active_node,
    }
end

--------------------------------------------------------------------------------
-- jQuery-style Lua query(selector):on(event, fn) API
--------------------------------------------------------------------------------
local function collect_matches(node, selector, out)
    if type(node) ~= "table" then return end
    if node.label and cssselector.matches(node, selector, events.get_state()) then
        tinsert(out, node)
    end
    for i = 1, #node do
        if type(node[i]) == "table" then
            collect_matches(node[i], selector, out)
        end
    end
end

function events.query(selector, root)
    local matched = {}
    local start_root = root or events.dom_root
    if start_root then
        collect_matches(start_root, selector, matched)
    end
    local wrapper = { nodes = matched }
    function wrapper:on(etype, fn)
        for _, n in ipairs(self.nodes) do
            events.add_listener(n, etype, fn, false)
        end
        return self
    end
    function wrapper:off(etype, fn)
        for _, n in ipairs(self.nodes) do
            events.remove_listener(n, etype, fn, false)
        end
        return self
    end
    function wrapper:trigger(etype, init)
        for _, n in ipairs(self.nodes) do
            events.dispatch(n, events.create_event(etype, init))
        end
        return self
    end
    return wrapper
end

return events
