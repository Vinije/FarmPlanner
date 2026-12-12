local ADDON, FP = ...

-- Walkable paths from Shortest Path Forever (GPL-3.0, by cjber), when it is installed: its public API plans a walk
-- over real terrain data and hands back the bends. Nothing of its data is copied; this addon only asks for the
-- path to the current journey step and draws it (minimap and world map, each its own setting).
local P = {}
FP.Paths = P

local OWNER = "FarmPlanner"
local EVERY = 1.5     -- seconds between requests: the path starts where you stand, so it is asked for again
local FRESH = 8       -- a path older than this is not drawn

local current        -- { map, pts = { {x, y}, ... }, at = time }
local cancel
local acc = 0

-- The Shortest Path Forever API, or nil when it is missing or too new/old to have WalkPath.
function P.API()
  local spf = _G.ShortestPathForever
  local api = spf and spf.API
  if type(api) ~= "table" or type(api.WalkPath) ~= "function" then return nil end
  if api.version ~= 1 and api.version ~= 2 then return nil end
  return api
end

function P.Wanted()
  local s = FP.RouteView.Settings()
  return s.pathMinimap or s.pathWorld
end

local function now() return GetTime and GetTime() or 0 end

-- Asks for the walk from the player to at = { mapId, x, y }. Both must be on the same map.
function P.RequestTo(at)
  local api = P.API()
  if not (api and at) then return false end
  if cancel then pcall(cancel) cancel = nil end
  local ok, c = pcall(api.WalkPath, OWNER, "player", { map = at.mapId, x = at.x, y = at.y }, function(path)
    if not (path and type(path.waypoints) == "table" and #path.waypoints > 1) then return end
    local pts = {}
    for i, w in ipairs(path.waypoints) do pts[i] = { x = w.x, y = w.y } end
    current = { map = path.waypoints[1].map or at.mapId, pts = pts, at = now() }
  end)
  if ok then cancel = c end
  return ok
end

-- The current path, or nil when there is none (or it is stale).
function P.Get()
  if current and now() - current.at < FRESH then return current end
  return nil
end

function P.Clear()
  if cancel then pcall(cancel) cancel = nil end
  current = nil
end

local function tick()
  if not P.Wanted() then P.Clear() return end
  local j = FP.Journey and FP.Journey.Get()
  if not (j and not j.done and P.API()) then P.Clear() return end
  local step = j.steps[j.index]
  local at = step and step.at
  local map = FP.Vendors.PlayerPosition()
  if not (at and map and map == at.mapId) then current = nil return end
  P.RequestTo(at)
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, dt)
  acc = acc + dt
  if acc < EVERY then return end
  acc = 0
  pcall(tick)
end)