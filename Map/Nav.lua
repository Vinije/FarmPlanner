local _, FP = ...

-- Navigation abstraction: delegates actual pathfinding/waypoints to Shortest Path Forever when installed,
-- otherwise TomTom, otherwise the client's native map pin.
local Nav = {}
FP.Nav = Nav

Nav.MODES = { "Automatic", "Shortest Path Forever", "TomTom", "Map pin" }

local PROVIDER_OWNER = "FarmPlanner"
local PROVIDER_NAMES = {
  spf = "Shortest Path Forever",
  tomtom = "TomTom",
  pin = "the map pin",
}

local lastDestination
local candidatePoints, candidateIdx, retryTicker = nil, 0, nil
local MAX_RETRIES = 4
Nav.lastError = nil
Nav.target = nil

local function isOnTaxi()
  return _G.UnitOnTaxi and _G.UnitOnTaxi("player") == true
end

local function stopRetryWatch()
  if retryTicker then
    retryTicker:Cancel()
    retryTicker = nil
  end
end

local function buildCandidatePoints(area)
  local list, seen = {}, {}
  local function add(x, y)
    if type(x) ~= "number" or type(y) ~= "number" then return end
    local key = math.floor(x * 1000) .. ":" .. math.floor(y * 1000)
    if seen[key] then return end
    seen[key] = true
    list[#list + 1] = { x = x, y = y }
  end
  add(area.tx or area.x, area.ty or area.y)
  for _, pt in ipairs(area.route or {}) do
    add(pt.x, pt.y)
    if #list >= MAX_RETRIES + 1 then break end
  end
  if area.shape and area.shape.pts then
    for _, pt in ipairs(area.shape.pts) do
      add(pt.x, pt.y)
      if #list >= MAX_RETRIES + 1 then break end
    end
  end
  return list
end

local function printChat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end

function Nav.Settings()
  return FP.DB.Section("nav", { mode = 1, autoPin = false })
end

-- Returns the Shortest Path Forever API table (v1 or v2) if installed, else nil.
function Nav.Installed()
  local spf = _G.ShortestPathForever
  local api = spf and spf.API
  if type(api) == "table" and (api.version == 1 or api.version == 2) then
    return api
  end
  return nil
end

local function isTomTomAvailable()
  return _G.TomTom and _G.TomTom.AddWaypoint and true or false
end

-- Returns "spf", "tomtom", or "pin" based on user setting and installed addons.
function Nav.Provider()
  local mode = Nav.Settings().mode
  if mode == 4 then return "pin" end
  if mode ~= 3 and Nav.Installed() then return "spf" end
  if mode ~= 2 and isTomTomAvailable() then return "tomtom" end
  return "pin"
end

function Nav.ProviderName()
  return PROVIDER_NAMES[Nav.Provider()]
end

function Nav.Precise()
  return Nav.Provider() == "spf"
end

function Nav.SpfApi()
  return Nav.Precise() and Nav.Installed() or nil
end

local function getAreaCoords(area)
  return area.mapId, area.tx or area.x, area.ty or area.y
end

local function buildDestinationTitle(area, item)
  if area.shopping then return area.label end
  if area.kind == "npc" then return "Go to " .. area.npc.name end
  local itemName = item and item.name or "the item"
  if area.kind == "vendor" then
    return string.format("Buy %s from %s", itemName, area.vendor and area.vendor.name or "the vendor")
  end
  local suffix = area.perHour and string.format(" (~%.0f/h)", area.perHour) or ""
  return string.format("Farm %s in %s%s", itemName, FP.Data.ZoneName(area.mapId) or "the area", suffix)
end

local function trySpfNavigate(mapId, x, y, label)
  local api = Nav.Installed()
  if not (api and type(api.Navigate) == "function") then
    return false, "api missing"
  end
  local isSame = lastDestination
    and lastDestination.map == mapId
    and lastDestination.x == x
    and lastDestination.y == y
  if lastDestination and not isSame and type(api.Cancel) == "function" then
    pcall(api.Cancel, PROVIDER_OWNER)
  end

  local ok, result, reason = pcall(api.Navigate, PROVIDER_OWNER, mapId, x, y, label)
  if ok and result == true then
    lastDestination = { map = mapId, x = x, y = y }
    FP.Map.ClearWaypoint()
    return true, nil
  end
  local err = ok
    and tostring(reason or (result == false and "refused (combat or still loading)") or result)
    or tostring(result)
  return false, err
end

local function startRetryWatch(area, label)
  stopRetryWatch()
  if not (_G.C_Timer and _G.C_Timer.NewTicker) then return end
  if not candidatePoints or #candidatePoints <= 1 then return end

  retryTicker = _G.C_Timer.NewTicker(1.0, function()
    if not Nav.target or Nav.target.area ~= area then
      stopRetryWatch()
      return
    end
    -- Don't spam recalculations while flying on a gryphon/taxi.
    if isOnTaxi() then return end

    local failure = Nav.GuideFailed()
    if not failure then return end

    candidateIdx = candidateIdx + 1
    if candidateIdx > #candidatePoints then
      stopRetryWatch()
      printChat(string.format(
        "Shortest Path Forever found no walkable path to %s (map %s, %.1f, %.1f): %s.",
        label or "area", tostring(area.mapId), (area.tx or area.x) * 100, (area.ty or area.y) * 100, failure
      ))
      return
    end

    local nextPt = candidatePoints[candidateIdx]
    local ok = trySpfNavigate(area.mapId, nextPt.x, nextPt.y, label)
    if ok then
      printChat(string.format(
        "Retrying navigation with alternate spawn point %d/%d (%.1f, %.1f).",
        candidateIdx, #candidatePoints, nextPt.x * 100, nextPt.y * 100
      ))
    end
  end)
end

function Nav.Go(area, label)
  stopRetryWatch()
  local provider = Nav.Provider()
  local mapId, x, y = getAreaCoords(area)
  Nav.lastError = nil

  -- While on a taxi/gryphon, keep the waypoint/pin without re-triggering SPF pathfinding.
  if provider == "spf" and not isOnTaxi() then
    candidatePoints = buildCandidatePoints(area)
    for i, pt in ipairs(candidatePoints) do
      local ok, err = trySpfNavigate(mapId, pt.x, pt.y, label)
      if ok then
        candidateIdx = i
        startRetryWatch(area, label)
        return PROVIDER_NAMES.spf
      end
      Nav.lastError = err
    end
  end

  if provider ~= "spf" then
    lastDestination = nil
    pcall(function()
      local api = Nav.Installed()
      if api and api.Cancel then api.Cancel(PROVIDER_OWNER) end
    end)
  end
  return FP.Map.Navigate({ mapId = mapId, tx = x, ty = y }, label, provider == "pin")
end

function Nav.Start(area, item)
  if not (area and item) then return nil end
  local label = buildDestinationTitle(area, item)
  local method = Nav.Go(area, label)
  Nav.target = { area = area, item = item, label = label }

  if Nav.lastError then
    printChat("Shortest Path Forever did not take the destination: " .. Nav.lastError .. ".")
  end
  if method then
    local sessionHint = (area.kind ~= "vendor" and area.kind ~= "npc") and " The session starts when you arrive." or ""
    printChat(label .. ": " .. method .. " is guiding you." .. sessionHint)
  else
    printChat(label .. ": no waypoint could be set; open the map to find the place.")
  end

  if area.kind ~= "vendor" and area.kind ~= "npc" then
    FP.Session.Prepare(area, item.id, item.name)
  end
  return method
end

function Nav.StartPoint(mapId, x, y)
  if FP.Session.State() == "pending" then
    FP.Session.Stop(true, true)
  end

  local zoneName = FP.Data.ZoneName(mapId)
  if not zoneName and _G.C_Map and _G.C_Map.GetMapInfo then
    local info = _G.C_Map.GetMapInfo(mapId)
    zoneName = info and info.name
  end

  local label = string.format("%s (%.0f, %.0f)", zoneName or "the map", x * 100, y * 100)
  local area = { mapId = mapId, tx = x, ty = y, x = x, y = y, kind = "point" }
  local method = Nav.Go(area, label)
  Nav.target = { area = area, free = true, label = label }

  if Nav.lastError then
    printChat("Shortest Path Forever did not take the destination: " .. Nav.lastError .. ".")
  end
  printChat(method and (label .. ": " .. method .. " is guiding you.") or (label .. ": no waypoint could be set."))
  FP.Session.ShowHUD(true)
  return method
end

function Nav.Cancel()
  stopRetryWatch()
  candidatePoints, candidateIdx = nil, 0
  local previous = lastDestination
  Nav.target, lastDestination = nil, nil

  local api = Nav.Installed()
  if not (api and type(api.Cancel) == "function") then return end

  local ok, cancelled = pcall(api.Cancel, PROVIDER_OWNER)
  if ok and cancelled == true then return end

  if previous and type(api.Navigate) == "function" then
    local taken = pcall(api.Navigate, PROVIDER_OWNER, previous.map, previous.x, previous.y, "")
    if taken then
      pcall(api.Cancel, PROVIDER_OWNER)
    end
  end
end

function Nav.GuideFailed()
  if not Nav.target then return nil end
  local api = Nav.SpfApi()
  if not (api and type(api.JourneyState) == "function") then return nil end
  local ok, state = pcall(api.JourneyState)
  if ok and type(state) == "table" and state.failure then
    return tostring(state.failure)
  end
  return nil
end

function Nav.WalkPath(owner, fromPoint, toPoint, callback)
  local api = Nav.SpfApi()
  if api and type(api.WalkPath) == "function" then
    return api.WalkPath(owner, fromPoint, toPoint, callback)
  end
  return nil, "invalid"
end

function Nav.EstimateWalks(owner, fromPoint, targets, callback)
  local api = Nav.SpfApi()
  if api and type(api.EstimateWalks) == "function" then
    return api.EstimateWalks(owner, fromPoint, targets, callback)
  end
  return nil, "invalid"
end

function Nav.OnUserWaypoint()
  if not Nav.Settings().autoPin then return end
  local mapApi = _G.C_Map
  local waypoint = mapApi and mapApi.GetUserWaypoint and mapApi.GetUserWaypoint()
  if type(waypoint) ~= "table" or not waypoint.uiMapID or not waypoint.position then return end

  local x, y = waypoint.position.x, waypoint.position.y
  if (not x or not y) and waypoint.position.GetXY then
    x, y = waypoint.position:GetXY()
  end
  if type(x) ~= "number" or type(y) ~= "number" then return end
  if FP.Map.IsOwnPin(waypoint.uiMapID, x, y) then return end

  Nav.StartPoint(waypoint.uiMapID, x, y)
end

local waypointEventFrame = CreateFrame("Frame")
pcall(waypointEventFrame.RegisterEvent, waypointEventFrame, "USER_WAYPOINT_UPDATED")
waypointEventFrame:SetScript("OnEvent", function()
  Nav.OnUserWaypoint()
end)

function Nav.Status()
  local api = Nav.Installed()
  return {
    "navigation provider: " .. Nav.ProviderName() .. " (setting: " .. Nav.MODES[Nav.Settings().mode] .. ")",
    "Shortest Path Forever: " .. (api and ("found, API " .. tostring(api.version) .. "." .. tostring(api.minor)) or "not installed")
      .. "; TomTom: " .. (isTomTomAvailable() and "found" or "not installed"),
    Nav.lastError and ("last hand-over to Shortest Path Forever failed: " .. Nav.lastError) or "last hand-over: ok",
  }
end
