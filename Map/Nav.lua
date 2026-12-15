local ADDON, FP = ...

-- Navigation: this addon decides where to go (the farm area or vendor you picked); getting there is left to a
-- navigation addon. Navigate hands the destination to Shortest Path Forever (real terrain, its own tracker, arrow and map
-- routes) when it is installed, else to TomTom, else to the game's map pin. The farming session starts when you arrive.
--
--   N.Go(area, title)        set the destination; returns the name of the provider used, or nil
--   N.Start(area, item)      Go + prepare the session (it starts on arrival) + tell the player
--   N.Cancel()               take the destination back
--   N.WalkPath / N.EstimateWalks   real walking data from Shortest Path Forever (used for the farm loops), or nil
local N = {}
FP.Nav = N

N.MODES = { "Automatic", "Shortest Path Forever", "TomTom", "Map pin" }

local OWNER = "FarmPlanner"

function N.Settings()
  return FP.DB.Section("nav", { mode = 1, autoPin = false })
end

-- The Shortest Path Forever API table when it is installed, else nil.
function N.Installed()
  local spf = _G.ShortestPathForever
  local api = spf and spf.API
  if type(api) == "table" and (api.version == 1 or api.version == 2) then return api end
  return nil
end

local function tomtom()
  return _G.TomTom and _G.TomTom.AddWaypoint and true or false
end

-- "spf", "tomtom" or "pin": who sets the destination (Automatic prefers them in that order).
function N.Provider()
  local mode = N.Settings().mode
  if mode == 4 then return "pin" end
  if mode ~= 3 and N.Installed() then return "spf" end
  if mode ~= 2 and tomtom() then return "tomtom" end
  if mode == 3 or mode == 2 then return "pin" end
  return "pin"
end

local NAMES = { spf = "Shortest Path Forever", tomtom = "TomTom", pin = "the map pin" }
function N.ProviderName() return NAMES[N.Provider()] end

-- True when real terrain data is available (the farm loops use it).
function N.Precise()
  return N.Provider() == "spf"
end

function N.SpfApi()
  return N.Precise() and N.Installed() or nil
end

local function point(area)
  return area.mapId, area.tx or area.x, area.ty or area.y
end

-- Why the last hand-over to Shortest Path Forever failed (shown by /farm nav and in the chat), or nil.
N.lastError = nil
local lastGo

function N.Go(area, title)
  local provider = N.Provider()
  local map, x, y = point(area)
  N.lastError = nil
  if provider == "spf" then
    local api = N.Installed()
    if type(api.Navigate) == "function" then
      -- A new place replaces the old one from scratch: take the old destination back first, so it is never only "moved".
      local same = lastGo and lastGo.map == map and lastGo.x == x and lastGo.y == y
      if lastGo and not same and type(api.Cancel) == "function" then pcall(api.Cancel, OWNER) end
      local ok, res, why = pcall(api.Navigate, OWNER, map, x, y, title)
      if ok and res == true then
        lastGo = { map = map, x = x, y = y }
        FP.Map.ClearWaypoint()
        return NAMES.spf
      end
      N.lastError = ok and tostring(why or (res == false and "refused (combat or still loading)") or res) or tostring(res)
    end
  end
  lastGo = nil
  pcall(function() local api = N.Installed() if api and api.Cancel then api.Cancel(OWNER) end end)
  return FP.Map.Navigate({ mapId = map, tx = x, ty = y }, title, provider == "pin")
end

-- The last destination: { area, item }. The vendor stock check reads it.
N.target = nil

local function title(area, item)
  if area.shopping then return area.label end
  if area.kind == "npc" then return "Go to " .. area.npc.name end
  local name = item and item.name or "the item"
  if area.kind == "vendor" then
    return string.format("Buy %s from %s", name, area.vendor and area.vendor.name or "the vendor")
  end
  return string.format("Farm %s in %s%s", name, FP.Data.ZoneName(area.mapId) or "the area",
    area.perHour and string.format(" (~%.0f/h)", area.perHour) or "")
end

function N.Start(area, item)
  if not (area and item) then return nil end
  local label = title(area, item)
  local method = N.Go(area, label)
  N.target = { area = area, item = item, label = label }
  local say = function(s) DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. s) end
  if N.lastError then say("Shortest Path Forever did not take the destination: " .. N.lastError .. ".") end
  if method then
    say(label .. ": " .. method .. " is guiding you." .. (area.kind ~= "vendor" and area.kind ~= "npc" and " The session starts when you arrive." or ""))
  else
    say(label .. ": no waypoint could be set; open the map to find the place.")
  end
  if area.kind ~= "vendor" and area.kind ~= "npc" then FP.Session.Prepare(area, item.id, item.name) end
  return method
end

-- Takes the destination back from Shortest Path Forever so its tracker goes away. It only lets an addon cancel a route
-- that addon owns, and the route may have ended on arrival or been taken over by the player; so when that fails the
-- last destination is sent once more (an addon asking for the place the journey already goes to takes it over) and
-- cancelled right away.
-- Navigates to any point of the world map (Shift + left click on the map). The session window explains the way.
function N.StartPoint(map, x, y)
  if FP.Session.State() == "pending" then FP.Session.Stop(true, true) end   -- a waiting farm session is replaced
  local zone = FP.Data.ZoneName(map)
  if not zone and _G.C_Map and _G.C_Map.GetMapInfo then
    local info = _G.C_Map.GetMapInfo(map)
    zone = info and info.name
  end
  local label = string.format("%s (%.0f, %.0f)", zone or "the map", x * 100, y * 100)
  local area = { mapId = map, tx = x, ty = y, x = x, y = y, kind = "point" }
  local method = N.Go(area, label)
  N.target = { area = area, free = true, label = label }
  local say = function(s) DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. s) end
  if N.lastError then say("Shortest Path Forever did not take the destination: " .. N.lastError .. ".") end
  say(method and (label .. ": " .. method .. " is guiding you.") or (label .. ": no waypoint could be set."))
  FP.Session.ShowHUD(true)
  return method
end

function N.Cancel()
  local place = lastGo
  N.target, lastGo = nil, nil
  local api = N.Installed()
  if not (api and type(api.Cancel) == "function") then return end
  local ok, done = pcall(api.Cancel, OWNER)
  if ok and done == true then return end
  if place and type(api.Navigate) == "function" then
    local taken = pcall(api.Navigate, OWNER, place.map, place.x, place.y, "")
    if taken then pcall(api.Cancel, OWNER) end
  end
end

-- Why Shortest Path Forever could not walk the way to the destination (its journey state reports a failed walk
-- search, for example no walking data for a zone or an unreachable spot), or nil while it can. The windows then show this
-- addon's own suggested steps instead.
function N.GuideFailed()
  if not N.target then return nil end
  local api = N.SpfApi()
  if not (api and type(api.JourneyState) == "function") then return nil end
  local ok, state = pcall(api.JourneyState)
  if ok and type(state) == "table" and state.failure then return tostring(state.failure) end
  return nil
end

-- Real walking data, only from Shortest Path Forever (nothing to fall back to: callers draw straight lines then).
function N.WalkPath(owner, from, to, cb)
  local api = N.SpfApi()
  if api and type(api.WalkPath) == "function" then return api.WalkPath(owner, from, to, cb) end
  return nil, "invalid"
end

function N.EstimateWalks(owner, from, targets, cb)
  local api = N.SpfApi()
  if api and type(api.EstimateWalks) == "function" then return api.EstimateWalks(owner, from, targets, cb) end
  return nil, "invalid"
end

-- Setting "navigate to every map pin I place": the pin the player puts on the world map becomes the destination.
-- The pin this addon sets itself (the map pin provider) is not taken for the player's.
function N.OnUserWaypoint()
  if not N.Settings().autoPin then return end
  local cm = _G.C_Map
  local wp = cm and cm.GetUserWaypoint and cm.GetUserWaypoint()
  if type(wp) ~= "table" or not wp.uiMapID or not wp.position then return end
  local x, y = wp.position.x, wp.position.y
  if (not x or not y) and wp.position.GetXY then x, y = wp.position:GetXY() end
  if type(x) ~= "number" or type(y) ~= "number" then return end
  if FP.Map.IsOwnPin(wp.uiMapID, x, y) then return end
  N.StartPoint(wp.uiMapID, x, y)
end

local pinEvents = CreateFrame("Frame")
pcall(pinEvents.RegisterEvent, pinEvents, "USER_WAYPOINT_UPDATED")
pinEvents:SetScript("OnEvent", function() N.OnUserWaypoint() end)

-- /farm nav
function N.Status()
  local api = N.Installed()
  return {
    "navigation provider: " .. N.ProviderName() .. " (setting: " .. N.MODES[N.Settings().mode] .. ")",
    "Shortest Path Forever: " .. (api and ("found, API " .. tostring(api.version) .. "." .. tostring(api.minor)) or "not installed")
      .. "; TomTom: " .. (tomtom() and "found" or "not installed"),
    N.lastError and ("last hand-over to Shortest Path Forever failed: " .. N.lastError) or "last hand-over: ok",
  }
end