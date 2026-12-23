local _, FP = ...

-- Shared table for the main farm window: state, search dropdown state, and frame reference.
-- Other UI modules attach their functions here so load order does not matter.
local UI = {}
FP.UI = UI

-- Sentinel zone representing a world-wide search.
UI.ANYWHERE = { id = 0, name = "* Anywhere (all zones)" }

UI.state = {
  mode = "items",
  editing = false,
  zone = nil,
  item = nil,
  result = nil,
  areaIdx = 1,
  filter = {},
  catIdx = 1,
}

UI.search = {
  suppress = false,
  itemOpen = false,
  zoneOpen = false,
  itemFilter = "",
  zoneFilter = "",
  zones = {},
}

UI.frame = nil
UI.lastReset = nil

function UI.Chat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end

function UI.CurrentArea()
  local currentState = UI.state
  return currentState.result and currentState.result.areas[currentState.areaIdx] or nil
end

function UI.IsAnywhere()
  local zone = UI.state.zone
  return zone ~= nil and zone.id == 0
end
