--------------------------------------------------------------------------------
-- CSS Color Level 4 Parser & Named Color Palette for luajit-html-engine
-- Supports: 148 named colors, #RGB/#RGBA/#RRGGBB/#RRGGBBAA,
--           rgb()/rgba() (comma & space-slash syntax), hsl()/hsla(),
--           transparent, and currentColor.
--------------------------------------------------------------------------------
local cssColors = {
    aliceblue = {240, 248, 255, 255}, antiquewhite = {250, 235, 215, 255},
    aqua = {0, 255, 255, 255}, aquamarine = {127, 255, 212, 255},
    azure = {240, 255, 255, 255}, beige = {245, 245, 220, 255},
    bisque = {255, 228, 196, 255}, black = {0, 0, 0, 255},
    blanchedalmond = {255, 235, 205, 255}, blue = {0, 0, 255, 255},
    blueviolet = {138, 43, 226, 255}, brown = {165, 42, 42, 255},
    burlywood = {222, 184, 135, 255}, cadetblue = {95, 158, 160, 255},
    chartreuse = {127, 255, 0, 255}, chocolate = {210, 105, 30, 255},
    coral = {255, 127, 80, 255}, cornflowerblue = {100, 149, 237, 255},
    cornsilk = {255, 248, 220, 255}, crimson = {220, 20, 60, 255},
    cyan = {0, 255, 255, 255}, darkblue = {0, 0, 139, 255},
    darkcyan = {0, 139, 139, 255}, darkgoldenrod = {184, 134, 11, 255},
    darkgray = {169, 169, 169, 255}, darkgreen = {0, 100, 0, 255},
    darkgrey = {169, 169, 169, 255}, darkkhaki = {189, 183, 107, 255},
    darkmagenta = {139, 0, 139, 255}, darkolivegreen = {85, 107, 47, 255},
    darkorange = {255, 140, 0, 255}, darkorchid = {153, 50, 204, 255},
    darkred = {139, 0, 0, 255}, darksalmon = {233, 150, 122, 255},
    darkseagreen = {143, 188, 143, 255}, darkslateblue = {72, 61, 139, 255},
    darkslategray = {47, 79, 79, 255}, darkslategrey = {47, 79, 79, 255},
    darkturquoise = {0, 206, 209, 255}, darkviolet = {148, 0, 211, 255},
    deeppink = {255, 20, 147, 255}, deepskyblue = {0, 191, 255, 255},
    dimgray = {105, 105, 105, 255}, dimgrey = {105, 105, 105, 255},
    dodgerblue = {30, 144, 255, 255}, firebrick = {178, 34, 34, 255},
    floralwhite = {255, 250, 240, 255}, forestgreen = {34, 139, 34, 255},
    fuchsia = {255, 0, 255, 255}, gainsboro = {220, 220, 220, 255},
    ghostwhite = {248, 248, 255, 255}, gold = {255, 215, 0, 255},
    goldenrod = {218, 165, 32, 255}, gray = {128, 128, 128, 255},
    green = {0, 128, 0, 255}, greenyellow = {173, 255, 47, 255},
    grey = {128, 128, 128, 255}, honeydew = {240, 255, 240, 255},
    hotpink = {255, 105, 180, 255}, indianred = {205, 92, 92, 255},
    indigo = {75, 0, 130, 255}, ivory = {255, 255, 240, 255},
    khaki = {240, 230, 140, 255}, lavender = {230, 230, 250, 255},
    lavenderblush = {255, 240, 245, 255}, lawngreen = {124, 252, 0, 255},
    lemonchiffon = {255, 250, 205, 255}, lightblue = {173, 216, 230, 255},
    lightcoral = {240, 128, 128, 255}, lightcyan = {224, 255, 255, 255},
    lightgoldenrodyellow = {250, 250, 210, 255}, lightgray = {211, 211, 211, 255},
    lightgreen = {144, 238, 144, 255}, lightgrey = {211, 211, 211, 255},
    lightpink = {255, 182, 193, 255}, lightsalmon = {255, 160, 122, 255},
    lightseagreen = {32, 178, 170, 255}, lightskyblue = {135, 206, 250, 255},
    lightslategray = {119, 136, 153, 255}, lightslategrey = {119, 136, 153, 255},
    lightsteelblue = {176, 196, 222, 255}, lightyellow = {255, 255, 224, 255},
    lime = {0, 255, 0, 255}, limegreen = {50, 205, 50, 255},
    linen = {250, 240, 230, 255}, magenta = {255, 0, 255, 255},
    maroon = {128, 0, 0, 255}, mediumaquamarine = {102, 205, 170, 255},
    mediumblue = {0, 0, 205, 255}, mediumorchid = {186, 85, 211, 255},
    mediumpurple = {147, 112, 219, 255}, mediumseagreen = {60, 179, 113, 255},
    mediumslateblue = {123, 104, 238, 255}, mediumspringgreen = {0, 250, 154, 255},
    mediumturquoise = {72, 209, 204, 255}, mediumvioletred = {199, 21, 133, 255},
    midnightblue = {25, 25, 112, 255}, mintcream = {245, 255, 250, 255},
    mistyrose = {255, 228, 225, 255}, moccasin = {255, 228, 181, 255},
    navajowhite = {255, 222, 173, 255}, navy = {0, 0, 128, 255},
    oldlace = {253, 245, 230, 255}, olive = {128, 128, 0, 255},
    olivedrab = {107, 142, 35, 255}, orange = {255, 165, 0, 255},
    orangered = {255, 69, 0, 255}, orchid = {218, 112, 214, 255},
    palegoldenrod = {238, 232, 170, 255}, palegreen = {152, 251, 152, 255},
    paleturquoise = {175, 238, 238, 255}, palevioletred = {219, 112, 147, 255},
    papayawhip = {255, 239, 213, 255}, peachpuff = {255, 218, 185, 255},
    peru = {205, 133, 63, 255}, pink = {255, 192, 203, 255},
    plum = {221, 160, 221, 255}, powderblue = {176, 224, 230, 255},
    purple = {128, 0, 128, 255}, rebeccapurple = {102, 51, 153, 255},
    red = {255, 0, 0, 255}, rosybrown = {188, 143, 143, 255},
    royalblue = {65, 105, 225, 255}, saddlebrown = {139, 69, 19, 255},
    salmon = {250, 128, 114, 255}, sandybrown = {244, 164, 96, 255},
    seagreen = {46, 139, 87, 255}, seashell = {255, 245, 238, 255},
    sienna = {160, 82, 45, 255}, silver = {192, 192, 192, 255},
    skyblue = {135, 206, 235, 255}, slateblue = {106, 90, 205, 255},
    slategray = {112, 128, 144, 255}, slategrey = {112, 128, 144, 255},
    snow = {255, 250, 250, 255}, springgreen = {0, 255, 127, 255},
    steelblue = {70, 130, 180, 255}, tan = {210, 180, 140, 255},
    teal = {0, 128, 128, 255}, thistle = {216, 191, 216, 255},
    tomato = {255, 99, 71, 255}, turquoise = {64, 224, 208, 255},
    violet = {238, 130, 238, 255}, wheat = {245, 222, 179, 255},
    white = {255, 255, 255, 255}, whitesmoke = {245, 245, 245, 255},
    yellow = {255, 255, 0, 255}, yellowgreen = {154, 205, 50, 255},
    transparent = {0, 0, 0, 0},
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function parse_channel(tok, maxv)
    if not tok then return 0 end
    local pct = tok:match("^(%-?%d*%.?%d+)%%$")
    if pct then
        return clamp(math.floor((tonumber(pct) / 100.0) * maxv + 0.5), 0, maxv)
    end
    local n = tonumber(tok)
    if not n then return 0 end
    return clamp(math.floor(n + 0.5), 0, maxv)
end

local function parse_alpha(tok)
    if not tok then return 255 end
    local pct = tok:match("^(%-?%d*%.?%d+)%%$")
    if pct then
        return clamp(math.floor((tonumber(pct) / 100.0) * 255 + 0.5), 0, 255)
    end
    local n = tonumber(tok)
    if not n then return 255 end
    if n <= 1.0 then
        return clamp(math.floor(n * 255 + 0.5), 0, 255)
    end
    return clamp(math.floor(n + 0.5), 0, 255)
end

local function hsl_to_rgb(h, s, l)
    h = ((h % 360) + 360) % 360 / 360.0
    s = clamp(s, 0, 1)
    l = clamp(l, 0, 1)
    if s == 0 then
        local v = math.floor(l * 255 + 0.5)
        return v, v, v
    end
    local function hue2rgb(p, q, t)
        if t < 0 then t = t + 1 end
        if t > 1 then t = t - 1 end
        if t < 1/6 then return p + (q - p) * 6 * t end
        if t < 1/2 then return q end
        if t < 2/3 then return p + (q - p) * (2/3 - t) * 6 end
        return p
    end
    local q = l < 0.5 and (l * (1 + s)) or (l + s - l * s)
    local p = 2 * l - q
    local r = hue2rgb(p, q, h + 1/3)
    local g = hue2rgb(p, q, h)
    local b = hue2rgb(p, q, h - 1/3)
    return math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)
end

function hexToRGBA(hex)
    hex = hex:gsub("^#", "")
    if #hex == 3 or #hex == 4 then
        hex = hex:sub(1,1):rep(2) ..
              hex:sub(2,2):rep(2) ..
              hex:sub(3,3):rep(2) ..
              (#hex == 4 and hex:sub(4,4):rep(2) or "")
    end
    if #hex ~= 6 and #hex ~= 8 then return nil end
    local r = tonumber(hex:sub(1,2), 16)
    local g = tonumber(hex:sub(3,4), 16)
    local b = tonumber(hex:sub(5,6), 16)
    local a = #hex >= 8 and tonumber(hex:sub(7,8), 16) or 255
    if not (r and g and b and a) then return nil end
    return r, g, b, a
end

local function getcolor(colorname, current_color)
    if type(colorname) == "table" and colorname.r then
        return colorname
    end
    if type(colorname) ~= "string" then return nil end
    local raw = colorname:match("^%s*(.-)%s*$"):lower()
    if raw == "" then return nil end

    if raw == "currentcolor" then
        return current_color or { r = 0, g = 0, b = 0, a = 255 }
    end

    if raw:sub(1, 1) == "#" then
        local r, g, b, a = hexToRGBA(raw)
        if not r then return nil end
        return { r = r, g = g, b = b, a = a }
    end

    -- rgb(...) / rgba(...) supporting both comma and CSS Color 4 space/slash syntax
    local rgb_inner = raw:match("^rgba?%s*%((.-)%)$")
    if rgb_inner then
        local cleaned = rgb_inner:gsub("[,/]", " ")
        local parts = {}
        for tok in cleaned:gmatch("%S+") do
            table.insert(parts, tok)
        end
        if #parts >= 3 then
            return {
                r = parse_channel(parts[1], 255),
                g = parse_channel(parts[2], 255),
                b = parse_channel(parts[3], 255),
                a = parse_alpha(parts[4]),
            }
        end
        return nil
    end

    -- hsl(...) / hsla(...)
    local hsl_inner = raw:match("^hsla?%s*%((.-)%)$")
    if hsl_inner then
        local cleaned = hsl_inner:gsub("[,/]", " ")
        local parts = {}
        for tok in cleaned:gmatch("%S+") do
            table.insert(parts, tok)
        end
        if #parts >= 3 then
            local h = tonumber((parts[1]:gsub("deg$", ""))) or 0
            local s = (tonumber((parts[2]:gsub("%%$", ""))) or 0) / 100.0
            local l = (tonumber((parts[3]:gsub("%%$", ""))) or 0) / 100.0
            local r, g, b = hsl_to_rgb(h, s, l)
            return { r = r, g = g, b = b, a = parse_alpha(parts[4]) }
        end
        return nil
    end

    local col = cssColors[raw]
    if col then
        return { r = col[1], g = col[2], b = col[3], a = col[4] }
    end
    return nil
end

return {
    buttoncolor = getcolor("lightgray"),
    colors      = cssColors,
    rgba_color  = getcolor,
    hexToRGBA   = hexToRGBA,
    hsl_to_rgb  = hsl_to_rgb,
}
