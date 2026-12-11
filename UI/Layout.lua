local ADDON, FP = ...

-- Positions and sizes of the main window, in one place. Coordinates are offsets from the window's top-left
-- corner (y is negative downwards). Change a number here and every widget that uses it moves with it.
FP.Layout = {
  WIDTH = 1146, HEIGHT = 684,
  PAGE_BG = { 0.05, 0.052, 0.062 },   -- the colour of the window and of the pages (the active tab uses it too)

  -- left side: search row, map, result buttons, actions
  LEFT = 12,
  SEARCH_Y = -86,
  ZONE_X = 12, ZONE_W = 196,
  ITEM_X = 210, ITEM_W = 330,
  CAT_X = 548, CAT_Y = -85, CAT_W = 110,
  DROPDOWN_Y = -110, ZONE_DROP_W = 200, ITEM_DROP_W = 340, DROP_H = 262,
  ITEM_DROP_X = 214, ZONE_DROP_X = 12,
  MAP_Y = -116, MAP_W = 792, MAP_H = 386,
  AREA_BTN_X = 14, AREA_BTN_Y = -520, AREA_BTN_W = 196, AREA_BTN_H = 38, AREA_BTN_COL = 199, AREA_BTN_ROW = 41, AREA_BTN_COLS = 4, AREA_BTN_COUNT = 12,
  ACTION_Y = -644,

  -- right column: summary, filters, details, bottom buttons
  RIGHT = 830,
  SUMMARY_Y = -90,
  FILTER_Y = -126,
  DETAILS_Y = -214, DETAILS_W = 300, DETAILS_H = 420,
  BOTTOM_BTN_Y = 16, MAIN_BTN = 56, MAIN_BTN_GAP = 20,   -- Navigate and Show on map, centred at the bottom of the side column
  FAV_SIZE = 30,

  -- header: logo and name on a dark strip, then the tabs
  HEADER_H = 64,
  LOGO_X = 14, LOGO_SIZE = 52, TITLE_X = 78,
  TABS_X = 481, TAB_W = 90, TAB_STEP = 94, TAB_H = 28, TAB_RISE = 6,   -- the tabs sit on the header line, like pages
  BUSY_X = 690,
  CORNER_BTN = 32, CORNER_GAP = 8, CORNER_MARGIN = 14,   -- history, settings and close buttons
  HEADER_Y = -72,

  -- the boxes that separate the sections of the farm tab (x, y, width, height)
  SECTION_FIND = { x = 8, y = -68, w = 808, h = 440 },
  SECTION_RESULTS = { x = 8, y = -512, w = 808, h = 160 },
  SECTION_SIDE = { x = 822, y = -68, w = 316, h = 604 },
  DIVIDER_Y = -210,
}
