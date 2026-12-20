--------------------------------------------------------------------------------
-- Complete CSS Property Handler Registry for luajit-html-engine
-- All 60+ core CSS2.1 / CSS3 / Flexbox / Grid properties wired to real handlers
--------------------------------------------------------------------------------
local box    = require("engine.libs.styles.handler-box-model")
local typo   = require("engine.libs.styles.handler-typography")
local pos    = require("engine.libs.styles.handler-position")
local flex   = require("engine.libs.styles.handler-flexbox")
local grid   = require("engine.libs.styles.handler-grid")
local visual = require("engine.libs.styles.handler-visual")

local css_properties = {
    -- Text & Fonts
    ["color"]            = require("engine.libs.styles.handler-color"),
    ["font-family"]      = require("engine.libs.styles.handler-font-family"),
    ["font-size"]        = require("engine.libs.styles.handler-font-size"),
    ["font-weight"]      = require("engine.libs.styles.handler-font-weight"),
    ["font-style"]       = require("engine.libs.styles.handler-font-style"),
    ["line-height"]      = require("engine.libs.styles.handler-line-height"),
    ["text-align"]       = require("engine.libs.styles.handler-text-align"),
    ["text-decoration"]  = typo.text_decoration,
    ["text-transform"]   = typo.text_transform,
    ["letter-spacing"]   = typo.letter_spacing,
    ["word-spacing"]     = typo.word_spacing,
    ["white-space"]      = typo.white_space,
    ["text-overflow"]    = typo.text_overflow,

    -- Box Model
    ["width"]            = box.width,
    ["height"]           = box.height,
    ["min-width"]        = box.min_width,
    ["max-width"]        = box.max_width,
    ["min-height"]       = box.min_height,
    ["max-height"]       = box.max_height,
    ["box-sizing"]       = box.box_sizing,
    ["margin"]           = box.margin,
    ["margin-top"]       = box.margin_top,
    ["margin-right"]     = box.margin_right,
    ["margin-bottom"]    = box.margin_bottom,
    ["margin-left"]      = box.margin_left,
    ["padding"]          = box.padding,
    ["padding-top"]      = box.padding_top,
    ["padding-right"]    = box.padding_right,
    ["padding-bottom"]   = box.padding_bottom,
    ["padding-left"]     = box.padding_left,
    ["border"]           = box.border,
    ["border-top"]       = box.border_top,
    ["border-right"]     = box.border_right,
    ["border-bottom"]    = box.border_bottom,
    ["border-left"]      = box.border_left,
    ["border-width"]     = box.border_width,
    ["border-style"]     = box.border_style,
    ["border-color"]     = box.border_color,
    ["border-radius"]    = box.border_radius,

    -- Background & Visual
    ["background"]        = visual.background,
    ["background-color"]  = require("engine.libs.styles.handler-background-color"),
    ["background-image"]  = visual.background_image,
    ["background-repeat"] = visual.background_repeat,
    ["background-size"]   = visual.background_size,
    ["opacity"]           = visual.opacity,
    ["visibility"]        = visual.visibility,
    ["overflow"]          = visual.overflow,
    ["overflow-x"]        = visual.overflow_x,
    ["overflow-y"]        = visual.overflow_y,
    ["box-shadow"]        = visual.box_shadow,
    ["text-shadow"]       = visual.text_shadow,
    ["cursor"]            = visual.cursor,
    ["transform"]         = visual.transform,
    ["transition"]        = visual.transition,
    ["animation"]         = visual.animation,
    ["filter"]            = visual.filter,

    -- Positioning & Layout
    ["display"]           = require("engine.libs.styles.handler-display"),
    ["position"]          = pos.position,
    ["top"]               = pos.top,
    ["right"]             = pos.right,
    ["bottom"]            = pos.bottom,
    ["left"]              = pos.left,
    ["z-index"]           = pos.z_index,
    ["float"]             = pos.float,
    ["clear"]             = pos.clear,

    -- Flexbox
    ["flex"]              = flex.flex,
    ["flex-direction"]    = flex.flex_direction,
    ["flex-wrap"]         = flex.flex_wrap,
    ["flex-flow"]         = flex.flex_flow,
    ["justify-content"]   = flex.justify_content,
    ["align-items"]       = flex.align_items,
    ["align-content"]     = flex.align_content,
    ["align-self"]        = flex.align_self,
    ["flex-grow"]         = flex.flex_grow,
    ["flex-shrink"]       = flex.flex_shrink,
    ["flex-basis"]        = flex.flex_basis,
    ["order"]             = flex.order,
    ["gap"]               = flex.gap,
    ["row-gap"]           = flex.row_gap,
    ["column-gap"]        = flex.column_gap,

    -- Grid
    ["grid-template-columns"] = grid.grid_template_columns,
    ["grid-template-rows"]    = grid.grid_template_rows,
    ["grid-column"]           = grid.grid_column,
    ["grid-row"]              = grid.grid_row,
    ["justify-items"]         = grid.justify_items,
}

return css_properties
