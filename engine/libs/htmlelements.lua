----------------------------------------------------------------------------------
-- Html element rendering. 
--
-- 		Each element has a style setup (element entry) and a style cleanup (element exit)

----------------------------------------------------------------------------------

local tinsert 	= table.insert
local tremove 	= table.remove

local tcolor = { r=0.0, b=1.0, g=0.0, a=1.0 }

----------------------------------------------------------------------------------

local htmlelements 		= {}
local dirty_elements 	= true

local common    			= require("engine.libs.elements-common")
local libstyle  			= require("engine.libs.elements-style")
local layout 				= require("engine.libs.htmllayout")

-- Element behaviour	Reads cursor	Writes cursor	Spatial effect
-- text	                top/left	    left	        consumes inline X
-- heading	            top/left	    ?	            block flow
-- div	                top/left	    ?	            establishes container
-- button	            top/left	    ?	            expands around children
-- absolute	            maybe	        no	            independent position

----------------------------------------------------------------------------------
-- Heading elements 
htmlelements["h1"]  		= require("engine.libs.elements.headings")
htmlelements["h2"]  		= require("engine.libs.elements.headings")
htmlelements["h3"]  		= require("engine.libs.elements.headings")
htmlelements["h4"]  		= require("engine.libs.elements.headings")
htmlelements["h5"]  		= require("engine.libs.elements.headings")
htmlelements["h6"]  		= require("engine.libs.elements.headings")

----------------------------------------------------------------------------------
-- Text elements 
htmlelements["a"]  			= require("engine.libs.elements.anchor")

htmlelements["text"]  		= require("engine.libs.elements.text")
htmlelements["p"]  			= require("engine.libs.elements.text_paragraph")
htmlelements["i"]  			= require("engine.libs.elements.text_italics")
htmlelements["em"] 			= require("engine.libs.elements.text_italics")
htmlelements["b"]  			= require("engine.libs.elements.text_bold")
htmlelements["strong"] 		= require("engine.libs.elements.text_bold")
htmlelements["u"] 			= require("engine.libs.elements.text_underline")
htmlelements["s"] 			= require("engine.libs.elements.text_strikethrough")
htmlelements["br"]  		= require("engine.libs.elements.br")
htmlelements["blockquote"] 	= require("engine.libs.elements.blockquote")

----------------------------------------------------------------------------------
-- Table elements
htmlelements["table"] 		= require("engine.libs.elements.table")
htmlelements["th"] 			= require("engine.libs.elements.table_th")
htmlelements["tr"] 			= require("engine.libs.elements.table_tr")
htmlelements["td"] 			= require("engine.libs.elements.table_td")

----------------------------------------------------------------------------------
-- Complex elements 
htmlelements["img"]  		= require("engine.libs.elements.img")
htmlelements["button"]  	= require("engine.libs.elements.button")
htmlelements["form"] 		= require("engine.libs.elements.form")
htmlelements["label"] 		= require("engine.libs.elements.label")
htmlelements["input"] 		= require("engine.libs.elements.input")

----------------------------------------------------------------------------------
-- Base layout elements 
htmlelements["body"] 		= require("engine.libs.elements.body")
htmlelements["html"] 		= require("engine.libs.elements.html")
htmlelements["div"] 		= require("engine.libs.elements.div")


htmlelements["ol"] 		= require("engine.libs.elements.list_ordered")
htmlelements["ul"] 		= require("engine.libs.elements.list_unordered")
htmlelements["li"] 		= require("engine.libs.elements.list_li")

----------------------------------------------------------------------------------
-- Script elements 
htmlelements["script"] 		= require("engine.libs.elements.script")


----------------------------------------------------------------------------------
-- Style/CSS elements 
htmlelements["style"] 		= require("engine.libs.elements.style")
htmlelements["link"] 		= require("engine.libs.elements.link")

----------------------------------------------------------------------------------
-- Head specific elements 
htmlelements["head"] 		= require("engine.libs.elements.head")
htmlelements["title"] 		= require("engine.libs.elements.head_title")

----------------------------------------------------------------------------------

return {
	FONT_SIZES 		= libstyle.FONT_SIZES,

	addtextobject 	= layout.addtextdefault,

	defaultmargin	= libstyle.defaultmargin,
	defaultpadding	= libstyle.defaultpadding,
	defaultborder	= libstyle.defaultborder,
	
	elements 		= htmlelements, 
	init			= layout.init,
	drawall			= layout.drawall,
	reset 			= layout.reset,

	-- Use this flag to update elements
	dirty 			= dirty_elements,
}

----------------------------------------------------------------------------------
