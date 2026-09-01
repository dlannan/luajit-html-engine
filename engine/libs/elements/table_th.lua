local common    = require("engine.libs.elements-common")
local libstyle  = require("engine.libs.elements-style")
local layout    = require("engine.libs.htmllayout")

----------------------------------------------------------------------------------

return {
	opened 		= function( g, style, xml )
		style.fontweight 	= 1
		-- style.display = style.display or "table"
		local parent_rows = layout.getelement(style.pstyle.elementid)
		local element = common.elementopen(g, style, xml)
		table.insert(parent_rows.rows, { eid = xml.eid, size = 0 })
		element.rowid = #parent_rows.rows
		-- style["text-align"] = "center"
	end,
	closed 		= function( g, style, xml )

		local element 		= layout.getelement(style.elementid)
		local obj 			= layout.getelementdim( element.id )

		element.width 		= obj.maxX - obj.minX
		element.height 		= obj.maxY - obj.minY
		local parent = layout.getelement(style.pstyle.elementid)
		parent.rows[element.rowid].size = element.width

		style.fontweight = nil
	end,
}

----------------------------------------------------------------------------------