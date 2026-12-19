local ADDON, FP = ...

-- Every colour of the window in one place. Colours are { r, g, b } or { r, g, b, a } with values from 0 to 1 (a hex
-- value divided by 255); change one here and every widget that uses it follows. Loaded before the rest of the UI.
FP.Theme = {
  -- window and pages
  PAGE = { 0.063, 0.075, 0.094 },             -- #101318
  WINDOW_ALPHA = 0.95,
  BEZEL_OUTER = { 0.04, 0.045, 0.055, 1 },    -- outline of the big window frame
  BEZEL = { 0.788, 0.62, 0.306, 1 },          -- #C99E4E gold line of the big window frame
  BEZEL_INNER = { 0.063, 0.075, 0.094, 1 },
  DIVIDER = { 0.46, 0.38, 0.2, 1 },           -- line around sections and panels
  DIVIDER_OUTER = { 0.03, 0.035, 0.045, 1 },
  PANEL = { 0.02, 0.03, 0.05, 0.7 },          -- background of panels
  POPUP = { 0.03, 0.03, 0.03, 0.98 },         -- background of drop-down lists and pop-ups
  HISTORY = { 0.045, 0.047, 0.058, 0.98 },    -- background of the session history window

  -- header
  HEADER_STRIP = { 0.12, 0.13, 0.15, 0.7 },
  ACCENT = { 0.78, 0.62, 0.2, 0.8 },          -- line under the header
  TITLE = { 0.90, 0.72, 0.30 },               -- #E6B84C
  SUBTITLE = { 0.68, 0.70, 0.75 },

  -- buttons, pills and tabs
  GOLD = { 0.62, 0.5, 0.22 },                 -- normal border
  GOLD_DIM = { 0.3, 0.26, 0.15 },             -- disabled / inactive border
  GOLD_BRIGHT = { 0.96, 0.8, 0.36 },          -- lit border
  PLATE = { 0.12, 0.13, 0.17 },               -- button face
  PLATE_DOWN = { 0.07, 0.075, 0.1 },          -- button face while pressed
  PILL_ON = { 0.3, 0.22, 0.08 },
  TAB_ON = { 0.42, 0.29, 0.09 },
  TAB_OFF = { 0.09, 0.1, 0.13 },
  ACTION = { 0.17, 0.13, 0.06 },
  ACTION_PRIMARY = { 0.36, 0.25, 0.07 },
  ACTION_EDGE = { 0.78, 0.6, 0.2 },
  ARROW = { 0.13, 0.1, 0.05 },

  -- text
  TEXT = { 1, 1, 1 },
  TEXT_DISABLED = { 0.5, 0.5, 0.5 },
  TEXT_MUTED = { 0.7, 0.7, 0.7 },
  TEXT_FAINT = { 0.62, 0.62, 0.62 },
  TEXT_ON = { 1, 0.85, 0.4 },
  TAB_TEXT_ON = { 1, 0.93, 0.7 },
  TAB_TEXT_OFF = { 0.8, 0.72, 0.5 },

  -- lists
  SELECT = { 0.2, 0.6, 1, 0.35 },             -- highlighted row
  STRIPE = { 1, 1, 1, 0.05 },                 -- every second row of the history
  SCROLL_TRACK = { 0.35, 0.35, 0.35, 0.9 },

  -- destination cards
  CARD = { 0.08, 0.09, 0.12, 1 },

  -- mob cards
  MOB_CARD = { 0.04, 0.045, 0.06, 0.9 },
  MOB_HOVER = { 1, 1, 1, 0.12 },
  MOB_BORDER = { 0.62, 0.5, 0.22 },
  MOB_LINE = { 0.62, 0.5, 0.22, 0.45 },       -- line above the footer
  MOB_GRAD_BOTTOM = { 0.1, 0.1, 0.1, 1 },
  MOB_GRAD_TOP = { 0.341, 0.361, 0.6, 1 },
  MOB_FOOTER = { 0.1, 0.1, 0.1, 1 },
  MOB_TAG = { 0, 0, 0, 0.7 },
  TRACK = { 0.1, 0.1, 0.1, 1 },               -- danger bar background
  TRACK_BORDER = { 0.45, 0.4, 0.3, 1 },
  STATS_BOX = { 0, 0, 0, 0.35 },
}

-- Every texture, font and icon path of the window in one place. Change a path here and every widget that uses it follows.
FP.Theme.TEX = {
  -- the addon's own pictures
  LOGO = "Interface\\AddOns\\FarmPlanner\\Media\\Logo.tga",
  BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga",   -- soft dot of the map markers and areas
  ICON_PATH = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\", -- icon buttons: <name>.tga

  -- the icons on the three action buttons under the details (made from tools/art by tools/build_icons.py)
  MARK_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\MapPin.tga",
  NAVIGATE_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Navigate.tga",
  START_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Start.tga",
  STOP_ICON = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Stop.tga",
  ACTION_ICON_SIZE = 18,

  -- flat fills and borders
  FLAT = "Interface\\Buttons\\WHITE8X8",                       -- plain colour fill, hover glow
  ROUND_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border",       -- rounded border of cards and the window
  PANEL_BG = "Interface/Tooltips/UI-Tooltip-Background",       -- fill of panels and pop-ups
  ROW_HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight", -- hovered list row
  SLIDER_THUMB = "Interface\\Buttons\\UI-SliderBar-Button-Horizontal",
  SEARCH_ICON = "Interface\\Common\\UI-Searchbox-Icon",       -- the magnifier inside search boxes
  ARROW_PREFIX = "Interface\\Buttons\\UI-SpellbookIcon-",      -- + PrevPage-/NextPage- + Up/Down

  -- icons
  EDIT_ICON = "Interface\\Icons\\INV_Feather_05",
  DONE_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready",
  ICONS = "Interface\\Icons\\",                                -- folder of the game's icons
  LIST_ICON = "Interface\\Icons\\INV_Scroll_03",
  NOTE_ICON = "Interface\\Icons\\INV_Misc_Note_01",

  -- fonts
  TITLE_FONT = "Fonts\\FRIZQT__.TTF",
  SUBTITLE_FONT = "Fonts\\ARIALN.ttf",
}
