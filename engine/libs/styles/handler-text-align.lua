--------------------------------------------------------------------------------
-- CSS text-align handler (safe container width fallback, left-edge alignment)
--------------------------------------------------------------------------------
return {
    closed_handler = function(g, style, element, dim, pdim)
        local pstyle = style.pstyle
        if not (pdim and pstyle and style.etype == "text") then return end
        local align = pstyle["text-align"]
        if align ~= "center" and align ~= "right" then return end

        local pwidth = pstyle.maxwidth or pstyle.width
        if not pwidth or pwidth <= 0 then
            local fw = (g and g.frame and g.frame.width) or 800
            local ml = (pstyle.margin and pstyle.margin.left) or 0
            local mr = (pstyle.margin and pstyle.margin.right) or 0
            pwidth = math.max(element.width or 0, fw - ml - mr)
        end

        local ew = element.width or 0
        if pwidth <= ew then return end

        local moveX = 0
        if align == "center" then
            moveX = (pwidth - ew) * 0.5
        elseif align == "right" then
            moveX = pwidth - ew
        end

        dim.minX = dim.minX + moveX
        dim.maxX = dim.maxX + moveX
        element.pos.left = dim.minX
    end,
}
