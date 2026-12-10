local ADDON, FP = ...

-- Positions and sizes of the main window, in one place. Coordinates are offsets from the window's top-left
-- corner (y is negative downwards). Change a number here and every widget that uses it moves with it.
FP.Layout = {
  WIDTH = 1146, HEIGHT = 660,

  -- left side: search row, map, result buttons, actions
  LEFT = 12,
  SEARCH_Y = -62,
  ZONE_X = 12, ZONE_W = 196,
  ITEM_X = 210, ITEM_W = 330,
  CAT_X = 548, CAT_Y = -61, CAT_W = 110,
  DROPDOWN_Y = -86, ZONE_DROP_W = 200, ITEM_DROP_W = 340, DROP_H = 262,
  ITEM_DROP_X = 214, ZONE_DROP_X = 12,
  MAP_Y = -92, MAP_W = 792, MAP_H = 386,
  AREA_BTN_X = 14, AREA_BTN_Y = -490, AREA_BTN_W = 262, AREA_BTN_H = 20, AREA_BTN_COL = 266, AREA_BTN_ROW = 22, AREA_BTN_COLS = 3,
  ACTION_Y = -566,

  -- right column: summary, filters, details, bottom buttons
  RIGHT = 830,
  SUMMARY_Y = -66,
  FILTER_Y = -102,
  DETAILS_Y = -190, DETAILS_W = 300, DETAILS_H = 420,
  BOTTOM_BTN_Y = 16,

  -- header row
  TABS_X = 140, TAB_W = 80, TAB_STEP = 84,
  BUSY_X = 316,
  HEADER_Y = -44,
}
