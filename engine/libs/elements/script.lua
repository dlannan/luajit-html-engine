--------------------------------------------------------------------------------
-- HTML <script> element (never renders inline JS source text)
--------------------------------------------------------------------------------
return {
    opened = function(g, style, xml)
        style.notextprocess = true
        style.display = "none"
    end,
    closed = function(g, style, xml) end,
}
