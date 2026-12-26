--------------------------------------------------------------------------------
-- W3C DOM Level 3 Event System & Interactive State Manager
-- Supports:
--   * Capturing -> At-Target -> Bubbling propagation phases
--   * stopPropagation(), stopImmediatePropagation(), preventDefault()
--   * :hover, :focus, :active pseudo-class state tracking
--   * Built-in default actions: <a href> navigation, <label> activation,
--     checkbox toggle, radio group exclusivity, form reset/submit, <details>
--   * Selector-based event binding helpers & Duktape JS bridge hook
--------------------------------------------------------------------------------
local tinsert     = table.insert
local tremove     = table.remove
local cssselector = require("engine.libs.styles.cssselector")

local events = {
    listeners       = {}, -- [node] = { [type] = { { fn, capture }, ... } }
    hover_set       = {}, -- [node] = true
    active_node     = nil,
    focus_node      = nil,
    dom_root        = nil,
    on_navigate     = nil, -- callback(href)
    on_submit       = nil, -- callback(form_node)
    on_state_dirty  = nil, -- callback() when :hover/:focus/:active changes
    on_control_sync = nil, -- callback(node) to sync layout render object after state change
    js_dispatcher   = nil, -- callback(node_id, ev) to forward into Duktape
}

--------------------------------------------------------------------------------
-- Event Object Constructor (DOM Level 3 compatible)
--------------------------------------------------------------------------------
function events.create_event(etype, init)
    init = init or {}
    local ev = {
        type             = tostring(etype or ""),
        target           = nil,
        currentTarget    = nil,
        eventPhase       = 0, -- 1=CAPTURING, 2=AT_TARGET, 3=BUBBLING
        bubbles          = (init.bubbles ~= false),
        cancelable       = (init.cancelable ~= false),
        defaultPrevented = false,
        propagationStopped          = false,
        immediateStopped            = false,
        clientX          = init.clientX or 0,
        clientY          = init.clientY or 0,
        button           = init.button or 0,
        key              = init.key or "",
        keyCode          = init.keyCode or 0,
        charCode         = init.charCode or 0,
        ctrlKey          = init.ctrlKey or false,
        shiftKey         = init.shiftKey or false,
        altKey           = init.altKey or false,
        detail           = init.detail or 0,
        timeStamp        = os.clock() * 1000,
    }
    function ev:stopPropagation()
        self.propagationStopped = true
    end
    function ev:stopImmediatePropagation()
        self.propagationStopped = true
        self.immediateStopped = true
    end
    function ev:preventDefault()
        if self.cancelable then
            self.defaultPrevented = true
        end
    end
    return ev
end

--------------------------------------------------------------------------------
-- Pseudo-class State Snapshot (passed into cssselector.matches)
--------------------------------------------------------------------------------
function events.get_state()
    return {
        hover_set   = events.hover_set,
        active_node = events.active_node,
        focus_node  = events.focus_node,
    }
end

--------------------------------------------------------------------------------
-- Listener Management
--------------------------------------------------------------------------------
function events.add_listener(node, etype, fn, capture)
    if not node or not etype or type(fn) ~= "function" then return end
    events.listeners[node] = events.listeners[node] or {}
    events.listeners[node][etype] = events.listeners[node][etype] or {}
    tinsert(events.listeners[node][etype], { fn = fn, capture = (capture == true) })
end

function events.remove_listener(node, etype, fn, capture)
    local by_node = events.listeners[node]
    if not by_node or not by_node[etype] then return end
    local list = by_node[etype]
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
-- DOM Tree Search Helpers (for radio groups, <label for>, and <form> reset)
--------------------------------------------------------------------------------
local function walk_tree(node, fn)
    if type(node) ~= "table" then return end
    fn(node)
    for i = 1, #node do
        if type(node[i]) == "table" then
            walk_tree(node[i], fn)
        end
    end
end

local function find_node_by_id(root, target_id)
    if not root or not target_id or target_id == "" then return nil end
    local found = nil
    walk_tree(root, function(n)
        if not found and n.xarg and n.xarg.id == target_id then
            found = n
        end
    end)
    return found
end

local function find_first_control(root)
    local found = nil
    walk_tree(root, function(n)
        if not found and n ~= root and n.label then
            local l = n.label:lower()
            if l == "input" or l == "select" or l == "textarea" or l == "button" then
                found = n
            end
        end
    end)
    return found
end

local function is_disabled(node)
    return node and node.xarg and node.xarg.disabled ~= nil
end

local function sync_node(node)
    if events.on_control_sync then events.on_control_sync(node) end
end

local function reset_form(form_node)
    if not form_node then return end
    walk_tree(form_node, function(n)
        if not n.label then return end
        local lbl = n.label:lower()
        if lbl == "input" and n.xarg then
            local itype = (n.xarg.type or "text"):lower()
            if itype == "checkbox" or itype == "radio" then
                if n._default_checked then
                    n.xarg.checked = "checked"
                else
                    n.xarg.checked = nil
                end
                sync_node(n)
            elseif itype ~= "submit" and itype ~= "reset" and itype ~= "button" then
                n.xarg.value = n._default_value or ""
                sync_node(n)
            end
        elseif lbl == "textarea" and n.xarg then
            n.xarg.value = n._default_value or ""
            sync_node(n)
        elseif lbl == "select" and n.xarg then
            local def_idx = n._default_selected_index or 1
            n._selected_index = def_idx
            if n._options then
                for idx, opt in ipairs(n._options) do
                    opt.selected = (idx == def_idx)
                    if opt.node and opt.node.xarg then
                        opt.node.xarg.selected = opt.selected and "selected" or nil
                    end
                end
                if n._options[def_idx] then
                    n.xarg.value = n._options[def_idx].value
                end
            end
            sync_node(n)
        end
    end)
    events.dispatch(form_node, events.create_event("reset", { bubbles = true }))
    if events.on_state_dirty then events.on_state_dirty() end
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

    -- Phase 1: CAPTURING_PHASE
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

    -- Phase 3: BUBBLING_PHASE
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
            local cur = target
            while cur do
                local lbl = cur.label and cur.label:lower() or ""
                if lbl == "a" and cur.xarg and cur.xarg.href and events.on_navigate then
                    events.on_navigate(cur.xarg.href)
                    break
                elseif lbl == "label" then
                    local ctrl = nil
                    if cur.xarg and cur.xarg["for"] and events.dom_root then
                        ctrl = find_node_by_id(events.dom_root, cur.xarg["for"])
                    else
                        ctrl = find_first_control(cur)
                    end
                    if ctrl and ctrl ~= target and not is_disabled(ctrl) then
                        events.set_focus(ctrl)
                        local clbl = ctrl.label and ctrl.label:lower() or ""
                        local ctype = (ctrl.xarg and ctrl.xarg.type or "text"):lower()
                        if clbl == "input" and (ctype == "checkbox" or ctype == "radio") then
                            events.dispatch(ctrl, events.create_event("click", { bubbles = true }))
                        end
                    end
                    break
                elseif lbl == "summary" then
                    local p = cur.parent
                    while p and (not p.label or p.label:lower() ~= "details") do p = p.parent end
                    if p then
                        p.xarg = p.xarg or {}
                        if p.xarg.open ~= nil then p.xarg.open = nil else p.xarg.open = "open" end
                        events.dispatch(p, events.create_event("toggle", { bubbles = false }))
                        if events.on_state_dirty then events.on_state_dirty() end
                    end
                    break
                elseif lbl == "button" and not is_disabled(cur) then
                    local btype = (cur.xarg and cur.xarg.type or "submit"):lower()
                    if btype == "reset" then
                        local p = cur.parent
                        while p and (not p.label or p.label:lower() ~= "form") do p = p.parent end
                        reset_form(p or events.dom_root)
                        break
                    elseif btype == "submit" then
                        local p = cur.parent
                        while p and (not p.label or p.label:lower() ~= "form") do p = p.parent end
                        if p then
                            local sev = events.create_event("submit", { bubbles = true })
                            if events.dispatch(p, sev) and events.on_submit then
                                events.on_submit(p)
                            end
                        end
                        break
                    end
                elseif lbl == "input" and cur.xarg and not is_disabled(cur) then
                    local itype = (cur.xarg.type or "text"):lower()
                    if itype == "checkbox" then
                        if cur.xarg.checked ~= nil then cur.xarg.checked = nil else cur.xarg.checked = "checked" end
                        sync_node(cur)
                        if events.on_state_dirty then events.on_state_dirty() end
                        events.dispatch(cur, events.create_event("input",  { bubbles = true }))
                        events.dispatch(cur, events.create_event("change", { bubbles = true }))
                        break
                    elseif itype == "radio" then
                        local group_name = cur.xarg.name
                        local scope = cur.parent
                        while scope and (not scope.label or scope.label:lower() ~= "form") do
                            scope = scope.parent
                        end
                        scope = scope or events.dom_root
                        if group_name and #group_name > 0 and scope then
                            walk_tree(scope, function(other)
                                if other ~= cur and other.label and other.label:lower() == "input" and other.xarg then
                                    if (other.xarg.type or ""):lower() == "radio" and other.xarg.name == group_name then
                                        if other.xarg.checked ~= nil then
                                            other.xarg.checked = nil
                                            sync_node(other)
                                        end
                                    end
                                end
                            end)
                        end
                        local was_checked = (cur.xarg.checked ~= nil)
                        cur.xarg.checked = "checked"
                        sync_node(cur)
                        if events.on_state_dirty then events.on_state_dirty() end
                        if not was_checked then
                            events.dispatch(cur, events.create_event("input",  { bubbles = true }))
                            events.dispatch(cur, events.create_event("change", { bubbles = true }))
                        end
                        break
                    elseif itype == "reset" then
                        local p = cur.parent
                        while p and (not p.label or p.label:lower() ~= "form") do p = p.parent end
                        reset_form(p or events.dom_root)
                        break
                    elseif itype == "submit" then
                        local p = cur.parent
                        while p and (not p.label or p.label:lower() ~= "form") do p = p.parent end
                        if p then
                            local sev = events.create_event("submit", { bubbles = true })
                            if events.dispatch(p, sev) and events.on_submit then
                                events.on_submit(p)
                            end
                        end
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
    else
        events.set_focus(nil)
    end
end

local function lowest_common_ancestor(a, b)
    if a == b then return a end
    if not a or not b then return nil end
    local ancestors = {}
    local cur = a
    while cur do
        ancestors[cur] = true
        cur = cur.parent
    end
    cur = b
    while cur do
        if ancestors[cur] then return cur end
        cur = cur.parent
    end
    return nil
end

function events.handle_mouseup(target_node, x, y, button)
    local down_node = events.active_node
    events.active_node = nil
    if target_node then
        events.dispatch(target_node, events.create_event("mouseup", { bubbles = true, clientX = x, clientY = y, button = button }))
        local click_target = lowest_common_ancestor(down_node, target_node)
        if click_target then
            events.dispatch(click_target, events.create_event("click", { bubbles = true, clientX = x, clientY = y, button = button }))
        end
    end
end

--------------------------------------------------------------------------------
-- CSS Selector Query + Event Binding Helper: events.query("button.primary"):on("click", fn)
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
