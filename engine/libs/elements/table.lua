local common    	= require("engine.libs.elements-common")
local libstyle  	= require("engine.libs.elements-style")
local layout    	= require("engine.libs.htmllayout")

local utils 		= require("lua.utils")

----------------------------------------------------------------------------------
-- Table is a bit of a complex one. 
--   Setup some states so that this table instance, can collect its head, body and 
--   rows within the body. On close it can then provide correct initial layout and 
--   position and sizes

-- default table style width expands to only the size of the maximum text in the rows.
-- default table height is lineheight x rows + head

-- It looks like this will operate almost like a div. All that needs to happen is
--   rows height needs to be populated through the rows.
--   and td & th widths need to be recalculated based on the biggest for each column
--      which can be stored anyway.

return {
	opened 		= function( g, style, xml )

		-- Need to add check for css style
		libstyle.setmargins(style, 0, 0, 0, 0)
		libstyle.setpadding(style, 8, 0, 8, 0)
		libstyle.setborders(style, 17, 5, 17, 5)
		libstyle.checkmargins( g, style )

		-- Make a table stack. This stores rows that contain td widths for post update
		style.display = style.display or "table"
		local element = common.elementopen(g, style, xml)
		element.table = {}

	end,
	closed 		= function( g, style, xml)

		print("------->> Closing table")
		local telement 		= layout.getelement(xml.eid)
		pprint(telement.table)

		local columns = {}
		for _, row in ipairs(telement.table) do
			for col, td in ipairs(row) do
				columns[col] = math.max( columns[col] or 0, td.size )
			end
		end

		local table_left = telement.pos.left
		for _, row in ipairs(telement.table) do
			local x = table_left
			for col, td in ipairs(row) do
				local element = layout.getelement(td.eid)
				local width = columns[col]
				element.pos.left = x
				element.width = width
				layout.updateelement(td.eid, element)
				x = x + width
			end
		end

		common.defaultclose(g, style, xml)		
	end,
}

----------------------------------------------------------------------------------