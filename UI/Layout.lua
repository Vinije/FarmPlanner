local ADDON, FP = ...

-- Positions and sizes of the main window, in one place. Coordinates are offsets from the window's top-left
-- corner (y is negative downwards). Change a number here and every widget that uses it moves with it.
FP.Layout = {
  WIDTH = 1186, HEIGHT = 684,
  PAGE_BG = FP.Theme.PAGE,   -- the colour of the window and of the pages (set in UI\Theme.lua)

  -- left side: search row, map, destination cards
  LEFT = 12,
  SEARCH_Y = -86,
  ZONE_X = 12, ZONE_W = 170,
  ITEM_X = 188, ITEM_W = 260,
  -- the pills at the end of the search row: item kind, mob level, hide elites, hide unknown level
  CAT_X = 456, CAT_Y = -85, CAT_W = 100,
  LEVEL_X = 564, LEVEL_W = 92, PILL_Y = -85, PILL_H = 22,
  ELITE_X = 662, ELITE_W = 80,
  UNKNOWN_X = 748, UNKNOWN_W = 100,
  FILTER_POP_W = 232, FILTER_POP_H = 104,
  DROPDOWN_Y = -110, ZONE_DROP_W = 200, ITEM_DROP_W = 340, DROP_H = 262,
  ITEM_DROP_X = 192, ZONE_DROP_X = 12,
  MAP_Y = -116, MAP_W = 754, MAP_H = 440, LEGEND_W = 78,   -- the legend sits left of the map; together they fill the section
  -- the destination cards: a row of four, with arrows to page through more results
  CARD_X = 44, CARD_Y = -580, CARD_W = 189, CARD_H = 84, CARD_GAP = 6, CARD_COUNT = 4,
  ARROW_W = 26, ARROW_LEFT_X = 12, ARROW_RIGHT_X = 824,

  -- right column: summary, details, bottom buttons
  RIGHT = 872,
  SUMMARY_Y = -94,
  DETAILS_Y = -140, DETAILS_W = 296, DETAILS_H = 462,
  PERSONAL_Y = 82,                                    -- the personal rate line, above the buttons
  ACTION_Y = 34, ACTION_H = 30, ACTION_W = 94, ACTION_GAP = 7,   -- Show on map, Navigate and Start session
  FAV_SIZE = 30,

  -- header: logo and name on a dark strip, the mode tabs in the middle
  HEADER_H = 64,
  LOGO_X = 14, LOGO_SIZE = 40, TITLE_X = 78,
  TAB_W = 96, TAB_H = 28,
  BUSY_X = 760,
  CORNER_BTN = 32, CORNER_GAP = 8, CORNER_MARGIN = 14,   -- history, settings and close buttons
  HEADER_Y = -73,

  -- the boxes that separate the sections of the farm tab (x, y, width, height)
  SECTION_FIND = { x = 8, y = -68, w = 848, h = 504 },
  SECTION_RESULTS = { x = 8, y = -572, w = 848, h = 100 },
  SECTION_SIDE = { x = 862, y = -68, w = 316, h = 604 },
}
