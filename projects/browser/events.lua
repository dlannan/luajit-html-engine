--------------------------------------------------------------------------------
-- Fixed & Expanded Sokol App Event Router for luajit-html-engine
-- Fixes:
--   * Consistent DPI coordinate scaling on MOUSE_DOWN / MOUSE_UP / MOUSE_MOVE
--   * SAPP_EVENTTYPE_KEY_UP bug (previously emitted SAPP_EVENTTYPE_KEY_DOWN!)
--   * Captures keyboard modifier bitmask on key & mouse events
--------------------------------------------------------------------------------
local tinsert = table.insert
local ffi     = require("ffi")

local allevents = {
    dpi_scale  = 1.0,
    queue      = {},
    responders = {},
}

local CHAR_KEY_TEST = bit.bor(sg.SAPP_MODIFIER_CTRL, sg.SAPP_MODIFIER_ALT, sg.SAPP_MODIFIER_SUPER)

local function _snk_is_ctrl(modifiers)
    if ffi.os == "OSX" then
        return 0 ~= bit.band(modifiers, sg.SAPP_MODIFIER_SUPER)
    else
        return 0 ~= bit.band(modifiers, sg.SAPP_MODIFIER_CTRL)
    end
end

local function key_event(eid, key, down, char, modifiers)
    return {
        evtid     = eid,
        key       = key,
        down      = down,
        char      = char,
        modifiers = modifiers or 0,
    }
end

local function mouse_event(eid)
    return {
        evtid    = eid,
        pos      = { x = 0, y = 0 },
        scroll   = { x = 0, y = 0 },
        buttons  = {
            [0] = { pressed = 0, released = 0 },
            [1] = { pressed = 0, released = 0 },
            [2] = { pressed = 0, released = 0 },
        },
        moved    = 0,
        scrolled = 0,
    }
end

local function scale_coord(v)
    local d = allevents.dpi_scale
    if not d or d == 0 then d = 1.0 end
    return v / d
end

local event_handlers = {
    [sg.SAPP_EVENTTYPE_MOUSE_DOWN] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_MOUSE_DOWN)
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        if ev.mouse_button == sg.SAPP_MOUSEBUTTON_LEFT then
            me.buttons[0].pressed = 1
        elseif ev.mouse_button == sg.SAPP_MOUSEBUTTON_RIGHT then
            me.buttons[2].pressed = 1
        elseif ev.mouse_button == sg.SAPP_MOUSEBUTTON_MIDDLE then
            me.buttons[1].pressed = 1
        end
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_MOUSE_UP] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_MOUSE_UP)
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        if ev.mouse_button == sg.SAPP_MOUSEBUTTON_LEFT then
            me.buttons[0].released = 1
        elseif ev.mouse_button == sg.SAPP_MOUSEBUTTON_RIGHT then
            me.buttons[2].released = 1
        elseif ev.mouse_button == sg.SAPP_MOUSEBUTTON_MIDDLE then
            me.buttons[1].released = 1
        end
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_MOUSE_MOVE] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_MOUSE_MOVE)
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        me.moved = 1
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_MOUSE_ENTER] = function(ev)
        tinsert(allevents.queue, mouse_event(sg.SAPP_EVENTTYPE_MOUSE_ENTER))
    end,
    [sg.SAPP_EVENTTYPE_MOUSE_SCROLL] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_MOUSE_SCROLL)
        me.scroll.x = ev.scroll_x
        me.scroll.y = ev.scroll_y
        me.scrolled = 1
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_TOUCHES_BEGAN] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_TOUCHES_BEGAN)
        me.buttons[0].pressed = 1
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        me.moved = 1
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_TOUCHES_MOVED] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_TOUCHES_MOVED)
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        me.moved = 1
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_TOUCHES_ENDED] = function(ev)
        local me = mouse_event(sg.SAPP_EVENTTYPE_TOUCHES_ENDED)
        me.buttons[0].released = 1
        me.pos.x = scale_coord(ev.mouse_x)
        me.pos.y = scale_coord(ev.mouse_y)
        me.moved = 1
        tinsert(allevents.queue, me)
    end,
    [sg.SAPP_EVENTTYPE_TOUCHES_CANCELLED] = function(ev)
        tinsert(allevents.queue, mouse_event(sg.SAPP_EVENTTYPE_TOUCHES_CANCELLED))
    end,
    [sg.SAPP_EVENTTYPE_KEY_DOWN] = function(ev)
        if _snk_is_ctrl(ev.modifiers) and ev.key_code == sg.SAPP_KEYCODE_V then return end
        tinsert(allevents.queue, key_event(sg.SAPP_EVENTTYPE_KEY_DOWN, ev.key_code, 1, nil, ev.modifiers))
    end,
    [sg.SAPP_EVENTTYPE_KEY_UP] = function(ev)
        if _snk_is_ctrl(ev.modifiers) and ev.key_code == sg.SAPP_KEYCODE_V then return end
        tinsert(allevents.queue, key_event(sg.SAPP_EVENTTYPE_KEY_UP, ev.key_code, 0, nil, ev.modifiers))
    end,
    [sg.SAPP_EVENTTYPE_CHAR] = function(ev)
        if ev.char_code >= 32 and ev.char_code ~= 127 and (0 == bit.band(ev.modifiers, CHAR_KEY_TEST)) then
            tinsert(allevents.queue, key_event(sg.SAPP_EVENTTYPE_CHAR, ev.char_code, 1, 1, ev.modifiers))
        end
    end,
    [sg.SAPP_EVENTTYPE_CLIPBOARD_PASTED] = function(ev)
        tinsert(allevents.queue, key_event(sg.SAPP_EVENTTYPE_CLIPBOARD_PASTED, nil, 0, nil, ev.modifiers))
    end,
}

event_handlers[sg.SAPP_EVENTTYPE_MOUSE_LEAVE] = event_handlers[sg.SAPP_EVENTTYPE_MOUSE_ENTER]
allevents.handlers = event_handlers

allevents.add_event = function(event)
    local etype = tonumber(event.type)
    if allevents.handlers[etype] then
        allevents.handlers[etype](event)
    end
end

allevents.get_handler = function(event)
    return allevents.handlers[tonumber(event.type)]
end

allevents.set_handler = function(event, handlerfunc)
    allevents.handlers[tonumber(event.type)] = handlerfunc
end

allevents.process = function(timeout, limit)
    local responders = allevents.responders
    for _, v in ipairs(allevents.queue) do
        local resp = responders[v.evtid]
        if resp then
            for _, respfunc in ipairs(resp) do
                if respfunc then respfunc(v) end
            end
        end
    end
    allevents.queue = {}
end

allevents.add_responder = function(eid, respond_func)
    local resp = allevents.responders[eid] or {}
    tinsert(resp, respond_func)
    allevents.responders[eid] = resp
end

allevents.clear_responders = function()
    allevents.responders = {}
end

return allevents
