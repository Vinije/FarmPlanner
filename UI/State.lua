local ADDON, FP = ...

-- The farm window's shared table: its state, the search state and the window frame. The other UI modules add
-- their functions to it (UI.Recompute, UI.SelectItem, ...), so they call each other by name at run time and the
-- load order does not matter. State lives here and nowhere else.
local UI = {}
FP.UI = UI

-- The "zone" that means the whole world.
UI.ANYWHERE = { id = 0, name = "* Anywhere (all zones)" }

-- What the player has chosen. mode is "items", "lists", "gold" or "xp" (see UI.MODES); editing is true while the
-- farm list editor covers the details. result is { areas = {...}, ... } from the Planner; areaIdx is the selected area.
UI.state = { mode = "items", editing = false, zone = nil, item = nil, result = nil, areaIdx = 1, filter = {}, catIdx = 1 }

-- The two search drop-downs: text typed, whether each is open, and the zone list they search.
-- suppress is set while the addon changes a box's text itself, so that does not count as typing.
UI.search = { suppress = false, itemOpen = false, zoneOpen = false, itemFilter = "", zoneFilter = "", zones = {} }

UI.frame = nil       -- the main window, once built
UI.lastReset = nil   -- when the caches were last cleared

function UI.Chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. msg)
end

-- The selected result area, or nil.
function UI.CurrentArea()
  local s = UI.state
  return s.result and s.result.areas[s.areaIdx] or nil
end

function UI.IsAnywhere()
  local z = UI.state.zone
  return z ~= nil and z.id == 0
end
