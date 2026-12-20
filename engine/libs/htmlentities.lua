--------------------------------------------------------------------------------
-- HTML5 Named & Numeric Character Reference Decoder (UTF-8)
-- Compatible with LuaJIT 2.1 (uses bit library when available, pure Lua fallback)
--------------------------------------------------------------------------------
local bit = rawget(_G, "bit") or pcall(require, "bit") and require("bit") or nil

local NAMED_ENTITIES = {
    amp     = "&",   lt      = "<",   gt      = ">",
    quot    = '"',   apos    = "'",   nbsp    = " ",
    copy    = "\194\169",   reg     = "\194\174",   trade   = "\226\132\162",
    ndash   = "\226\128\147", mdash = "\226\128\148", hellip = "\226\128\166",
    lsquo   = "\226\128\152", rsquo = "\226\128\153",
    ldquo   = "\226\128\156", rdquo = "\226\128\157",
    bull    = "\226\128\162", middot = "\194\183",
    laquo   = "\194\171",   raquo   = "\194\187",
    larr    = "\226\134\144", uarr  = "\226\134\145",
    rarr    = "\226\134\146", darr  = "\226\134\147",
    harr    = "\226\134\148",
    times   = "\195\151",   divide  = "\195\183",   plusmn  = "\194\177",
    deg     = "\194\176",   micro   = "\194\181",   para    = "\194\182",
    sect    = "\194\167",   cent    = "\194\162",   pound   = "\194\163",
    yen     = "\194\165",   euro    = "\226\130\172",
    frac14  = "\194\188",   frac12  = "\194\189",   frac34  = "\194\190",
    sup1    = "\194\185",   sup2    = "\194\178",   sup3    = "\194\179",
    ne      = "\226\137\160", le    = "\226\137\164", ge    = "\226\137\165",
    infin   = "\226\136\158", minus = "\226\136\146",
    check   = "\226\156\147", cross = "\226\156\151",
    ensp    = " ",   emsp = " ",   thinsp = " ",   zwnj = "",   zwj = "",
}

local function codepoint_to_utf8(cp)
    if not cp or cp < 0 or cp > 0x10FFFF then
        return "\239\191\189" -- U+FFFD replacement character
    end
    if cp == 0 then return "\239\191\189" end
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        local b1 = 0xC0 + math.floor(cp / 64)
        local b2 = 0x80 + (cp % 64)
        return string.char(b1, b2)
    elseif cp < 0x10000 then
        local b1 = 0xE0 + math.floor(cp / 4096)
        local b2 = 0x80 + (math.floor(cp / 64) % 64)
        local b3 = 0x80 + (cp % 64)
        return string.char(b1, b2, b3)
    else
        local b1 = 0xF0 + math.floor(cp / 262144)
        local b2 = 0x80 + (math.floor(cp / 4096) % 64)
        local b3 = 0x80 + (math.floor(cp / 64) % 64)
        local b4 = 0x80 + (cp % 64)
        return string.char(b1, b2, b3, b4)
    end
end

local function decode(str)
    if type(str) ~= "string" or not str:find("&", 1, true) then
        return str
    end
    return (str:gsub("&([#A-Za-z0-9]+);", function(entity)
        if entity:sub(1, 1) == "#" then
            local second = entity:sub(2, 2)
            local cp
            if second == "x" or second == "X" then
                cp = tonumber(entity:sub(3), 16)
            else
                cp = tonumber(entity:sub(2), 10)
            end
            if cp then
                return codepoint_to_utf8(cp)
            end
            return "&" .. entity .. ";"
        end
        return NAMED_ENTITIES[entity] or NAMED_ENTITIES[entity:lower()] or ("&" .. entity .. ";")
    end))
end

local function encode(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("[&<>\"']", {
        ["&"] = "&amp;",
        ["<"] = "&lt;",
        [">"] = "&gt;",
        ['"'] = "&quot;",
        ["'"] = "&#39;",
    }))
end

return {
    decode            = decode,
    encode            = encode,
    codepoint_to_utf8 = codepoint_to_utf8,
    NAMED_ENTITIES    = NAMED_ENTITIES,
}
