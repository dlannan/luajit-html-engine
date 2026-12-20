--------------------------------------------------------------------------------
-- Fixed & Expanded Duktape DOM Node Bridge for luajit-html-engine
-- Fixes: removeChild now matches `parent[i].id == childId` (was comparing table == int!)
-- Adds: insertBefore, replaceChild, parent linking
--------------------------------------------------------------------------------
local ffi = require("ffi")
local duk = require("duktape")
local dom = require("engine.libs.htmldom")

dom.createNode = function(ctx)
    local nodeName = duk.duk_to_string(ctx, 0)
    local node = {
        label = ffi.string(nodeName) or "unknown",
        xarg  = {},
        id    = dom.generateNodeId(),
    }
    dom.elookup[node.id] = node
    duk.duk_push_int(ctx, node.id)
    return 1
end

dom.getNodeById = function(id)
    return dom.elookup[id] or nil
end

dom.appendChild = function(ctx)
    local parentId = duk.duk_get_int(ctx, 0)
    local childId  = duk.duk_get_int(ctx, 1)
    local parent   = dom.getNodeById(parentId)
    local child    = dom.getNodeById(childId)
    if parent == nil or child == nil then return 0 end

    child.parent = parent
    if child.label == "text" and type(child[1]) == "string" then
        table.insert(parent, child[1])
    else
        table.insert(parent, child)
    end
    dom.markDirty(parent)
    return 0
end

dom.insertBefore = function(ctx)
    local parentId = duk.duk_get_int(ctx, 0)
    local newId    = duk.duk_get_int(ctx, 1)
    local refId    = duk.duk_get_int(ctx, 2)
    local parent   = dom.getNodeById(parentId)
    local newChild = dom.getNodeById(newId)
    if not parent or not newChild then return 0 end

    newChild.parent = parent
    local inserted = false
    for i = 1, #parent do
        local c = parent[i]
        if type(c) == "table" and c.id == refId then
            table.insert(parent, i, newChild)
            inserted = true
            break
        end
    end
    if not inserted then
        table.insert(parent, newChild)
    end
    dom.markDirty(parent)
    return 0
end

dom.replaceChild = function(ctx)
    local parentId = duk.duk_get_int(ctx, 0)
    local newId    = duk.duk_get_int(ctx, 1)
    local oldId    = duk.duk_get_int(ctx, 2)
    local parent   = dom.getNodeById(parentId)
    local newChild = dom.getNodeById(newId)
    if not parent or not newChild then return 0 end

    for i = 1, #parent do
        local c = parent[i]
        if type(c) == "table" and c.id == oldId then
            c.parent = nil
            newChild.parent = parent
            parent[i] = newChild
            dom.markDirty(parent)
            break
        end
    end
    return 0
end

dom.removeChild = function(ctx)
    local parentId = duk.duk_get_int(ctx, 0)
    local childId  = duk.duk_get_int(ctx, 1)
    local parent   = dom.getNodeById(parentId)
    if not parent then return 0 end

    for i = #parent, 1, -1 do
        local c = parent[i]
        if (type(c) == "table" and c.id == childId) or c == childId then
            if type(c) == "table" then c.parent = nil end
            table.remove(parent, i)
            break
        end
    end
    dom.markDirty(parent)
    return 0
end

return dom
