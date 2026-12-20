--------------------------------------------------------------------------------
-- Expanded HTML5 <input> Element
-- Supports: text, password, email, number, search, url, checkbox,
--           radio, range, submit, button, reset, hidden, placeholder.
--------------------------------------------------------------------------------
local common   = require("engine.libs.elements-common")
local libstyle = require("engine.libs.elements-style")
local layout   = require("engine.libs.htmllayout")

return {
    opened = function(g, style, xml)
        local attribs = xml.xarg or {}
        xml.xarg = attribs
        local atype = (attribs.type or "text"):lower()
        style.textsize = style.textsize or libstyle.FONT_SIZES.p
        style.linesize = common.getlineheight(style)

        -- Preserve initial defaults for <input type="reset">
        if xml._default_value == nil then xml._default_value = attribs.value end
        if xml._default_checked == nil then xml._default_checked = (attribs.checked ~= nil) end

        if atype == "hidden" then
            style.display = "none"
            common.elementopen(g, style, xml)
            return
        elseif atype == "button" or atype == "submit" or atype == "reset" then
            common.elementbutton(g, style, xml)
        elseif atype == "checkbox" or atype == "radio" then
            style.display = style.display or "inline-block"
            style.width  = style.explicit_width and style.width or 16
            style.height = style.explicit_height and style.height or 16
            common.elementopen(g, style, xml)
            layout.addcheckobject(g, style, atype, attribs.checked ~= nil)
            g.cursor.left = g.cursor.left + style.width + 4
            libstyle.update_linebox_height(g, style.height + 4)
        elseif atype == "range" then
            style.display = style.display or "inline-block"
            style.width  = style.explicit_width and style.width or 140
            style.height = style.explicit_height and style.height or 18
            local minv = tonumber(attribs.min) or 0
            local maxv = tonumber(attribs.max) or 100
            local val  = tonumber(attribs.value) or ((minv + maxv) * 0.5)
            val = math.max(minv, math.min(maxv, val))
            attribs.value = tostring(val)
            if xml._default_value == nil then xml._default_value = attribs.value end
            local ratio = (maxv > minv) and ((val - minv) / (maxv - minv)) or 0.5
            common.elementopen(g, style, xml)
            layout.addprogressobject(g, style, ratio, "range")
            g.cursor.left = g.cursor.left + style.width + 4
            libstyle.update_linebox_height(g, style.height + 4)
        else
            local raw_val = attribs.value or ""
            local display_val = raw_val
            if atype == "password" and #display_val > 0 then
                display_val = string.rep("*", #display_val)
            end
            local w, h = libstyle.gettextsize(g, style, display_val ~= "" and display_val or (attribs.placeholder or ""))
            local tw = libstyle.gettextsize(g, style, "w")
            if w < tw * 20 then w = tw * 20 end
            if not style.explicit_width and (style.width or 0) < w then
                style.width = w
            end
            if not style.explicit_height then
                style.height = math.max(h or style.textsize, style.textsize) + (style.padding.top or 4) + (style.padding.bottom or 4) + 6
            end
            common.elementopen(g, style, xml)
            layout.addinputtextobject(g, style, {
                value       = display_val,
                placeholder = attribs.placeholder or "",
                input_type  = atype,
            })
            g.cursor.left = g.cursor.left + style.width + 4
            libstyle.update_linebox_height(g, style.height + 4)
            if style.pstyle and (style.height + 4) > (style.pstyle.linesize or 0) then
                style.pstyle.linesize = style.height + 4
            end
        end
    end,
    closed = function(g, style, xml)
        local attribs = (xml and xml.xarg) or {}
        local atype = (attribs.type or "text"):lower()
        if atype == "button" or atype == "submit" or atype == "reset" then
            common.elementbuttonclose(g, style, xml)
        else
            common.elementclose(g, style, xml)
        end
    end,
}
