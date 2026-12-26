local common    = require("engine.libs.elements-common")
local libstyle  = require("engine.libs.elements-style")
local layout    = require("engine.libs.htmllayout")

----------------------------------------------------------------------------------

return {
	opened 		= function( g, style, xml)
		libstyle.setmargins(style, 0, 6, 0, 6)
		style.textsize 	= libstyle.FONT_SIZES.p
		style.linesize 	= style.textsize
		if(style.pstyle) and not style.explicit_width then
			style.width = libstyle.get_available_width(g, style)
		end
		libstyle.checkmargins( g, style )
		common.elementopen(g, style, xml)
	end,
	closed 		= function( g, style, xml)
		if style.pstyle and type(style.pstyle.margin) == "table" then
			style.margin.left = style.pstyle.margin.left
		end
		common.defaultclose( g, style, xml )
	end,
}
