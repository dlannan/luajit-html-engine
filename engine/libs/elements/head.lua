--------------------------------------------------------------------------------
-- HTML <head> element (metadata container, never renders children)
--------------------------------------------------------------------------------
return {
    opened = function(g, style, xml)
        style.nographics    = true
        style.notextprocess = true
        style.display       = "none"
    end,
    closed = function(g, style, xml) end,
}
