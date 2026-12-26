local _, FP = ...

-- Centralized color palette and texture/font paths for the entire UI.
FP.Theme = {
  -- Window and pages
  PAGE = { 0.063, 0.075, 0.094 },          -- #101318
  WINDOW_ALPHA = 0.95,
  BEZEL_OUTER = { 0.04, 0.045, 0.055, 1 },
  BEZEL = { 0.788, 0.62, 0.306, 1 },       -- #C99E4E
  BEZEL_INNER = { 0.063, 0.075, 0.094, 1 },
  DIVIDER = { 0.46, 0.38, 0.2, 1 },
  DIVIDER_OUTER = { 0.03, 0.035, 0.045, 1 },
  PANEL = { 0.02, 0.03, 0.05, 0.7 },
  POPUP = { 0.03, 0.03, 0.03, 0.98 },
  HISTORY = { 0.045, 0.047, 0.058, 0.98 },

  -- Header
  HEADER_STRIP = { 0.12, 0.13, 0.15, 0.7 },
  ACCENT = { 0.78, 0.62, 0.2, 0.8 },
  TITLE = { 0.90, 0.72, 0.30 },            -- #E6B84C
  SUBTITLE = { 0.68, 0.70, 0.75 },

  -- Buttons, pills, and tabs
  GOLD = { 0.62, 0.5, 0.22 },
  GOLD_DIM = { 0.3, 0.26, 0.15 },
  GOLD_BRIGHT = { 0.96, 0.8, 0.36 },
  PLATE = { 0.12, 0.13, 0.17 },
  PLATE_DOWN = { 0.07, 0.075, 0.1 },
  PILL_ON = { 0.3, 0.22, 0.08 },
  TAB_ON = { 0.42, 0.29, 0.09 },
  TAB_OFF = { 0.09, 0.1, 0.13 },
  ACTION = { 0.17, 0.13, 0.06 },
  ACTION_PRIMARY = { 0.36, 0.25, 0.07 },
  ACTION_EDGE = { 0.78, 0.6, 0.2 },
  ARROW = { 0.13, 0.1, 0.05 },

  -- Text
  TEXT = { 1, 1, 1 },
  TEXT_DISABLED = { 0.5, 0.5, 0.5 },
  TEXT_MUTED = { 0.7, 0.7, 0.7 },
  TEXT_FAINT = { 0.62, 0.62, 0.62 },
  TEXT_ON = { 1, 0.85, 0.4 },
  TAB_TEXT_ON = { 1, 0.93, 0.7 },
  TAB_TEXT_OFF = { 0.8, 0.72, 0.5 },

  -- Lists
  SELECT = { 0.2, 0.6, 1, 0.35 },
  STRIPE = { 1, 1, 1, 0.05 },
  SCROLL_TRACK = { 0.35, 0.35, 0.35, 0.9 },

  -- Destination cards
  CARD = { 0.08, 0.09, 0.12, 1 },

  -- Mob cards
  MOB_CARD = { 0.04, 0.045, 0.06, 0.9 },
  MOB_HOVER = { 1, 1, 1, 0.12 },
  MOB_BORDER = { 0.62, 0.5, 0.22 },
  MOB_LINE = { 0.62, 0.5, 0.22, 0.45 },
  MOB_GRAD_BOTTOM = { 0.1, 0.1, 0.1, 1 },
  MOB_GRAD_TOP = { 0.341, 0.361, 0.6, 1 },
  MOB_FOOTER = { 0.1, 0.1, 0.1, 1 },
  MOB_TAG = { 0, 0, 0, 0.7 },
  TRACK = { 0.1, 0.1, 0.1, 1 },
  TRACK_BORDER = { 0.45, 0.4, 0.3, 1 },
  STATS_BOX = { 0, 0, 0, 0.35 },
}

FP.Theme.TEX = {
  LOGO = "Interface\\AddOns\\FarmPlanner\\Media\\Logo.tga",
  BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga",
  ICON_PATH = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\",

  MARK_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\MapPin.tga",
  NAVIGATE_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Navigate.tga",
  START_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Start.tga",
  STOP_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Stop.tga",
  ACTION_ICON_SIZE = 18,

  FLAT = "Interface\\Buttons\\WHITE8X8",
  ROUND_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border",
  PANEL_BG = "Interface/Tooltips/UI-Tooltip-Background",
  ROW_HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
  SLIDER_THUMB = "Interface\\Buttons\\UI-SliderBar-Button-Horizontal",
  SEARCH_ICON = "Interface\\Common\\UI-Searchbox-Icon",
  ARROW_PREFIX = "Interface\\Buttons\\UI-SpellbookIcon-",

  EDIT_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Edit.tga",
  DONE_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Done.tga",
  ICONS = "Interface\\Icons\\",
  LIST_ICON = "Interface\\Icons\\INV_Scroll_03",
  NOTE_ICON = "Interface\\Icons\\INV_Misc_Note_01",

  TITLE_FONT = "Fonts\\FRIZQT__.TTF",
  SUBTITLE_FONT = "Fonts\\ARIALN.ttf",
}
