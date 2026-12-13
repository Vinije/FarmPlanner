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
local pending, pendingAt, pendingKey   -- a search in progress: a new request would cancel it, so wait for it
local lastReason
local acc = 0
local TIMEOUT = 12

-- The Shortest Path Forever API, or nil when it is missing or too new/old to have WalkPath.
function P.API()
  local api = FP.Nav.SpfApi()
  if not api or (type(api.WalkPath) ~= "function" and type(api.PlanRoute) ~= "function") then return nil end
  return api
end

function P.Wanted()
  local s = FP.RouteView.Settings()
  return s.pathMinimap or s.pathWorld
end

local function now() return GetTime and GetTime() or 0 end

local function keyOf(at) return string.format("%s:%.4f:%.4f", tostring(at.mapId), at.x, at.y) end

-- Splits a list of { map, x, y } points into lines that each stay on one map.
local function toLines(waypoints)
  local lines, line = {}, nil
  for _, w in ipairs(waypoints or {}) do
    if not line or line.map ~= w.map then
      line = { map = w.map, pts = {} }
      lines[#lines + 1] = line
    end
    line.pts[#line.pts + 1] = { x = w.x, y = w.y }
  end
  local out = {}
  for _, l in ipairs(lines) do if #l.pts > 1 then out[#out + 1] = l end end
  return out
end

local function store(lines, key, yards, step)
  if #lines == 0 then return false end
  current = { lines = lines, map = lines[1].map, pts = lines[1].pts, at = now(), key = key, yards = tonumber(yards), step = step }
  return true
end

-- Asks for the way from the player to at = { mapId, x, y }. On the same map that is one walk; on another map (or
-- continent) it is the route Shortest Path Forever would take, and every walking stretch of it becomes a line, each on
-- its own map. A search that is still running for the same place is left alone (asking again would cancel it).
function P.RequestTo(at, step)
  local api = P.API()
  if not (api and at) then return false end
  local key = keyOf(at)
  if pending and now() - pendingAt < TIMEOUT then
    if key == pendingKey then return true end
    if cancel then pcall(cancel) end
  end
  cancel, pending, pendingAt, pendingKey = nil, true, now(), key
  local to = { map = at.mapId, x = at.x, y = at.y }
  local pm, px, py = FP.Vendors.PlayerPosition()
  local ok, c, reason

  if pm ~= at.mapId and type(api.PlanRoute) == "function" then
    local function planned(route, why)
      pending = false
      local lines = {}
      for _, leg in ipairs(route and route.legs or {}) do
        for _, l in ipairs(toLines(leg.waypoints)) do lines[#lines + 1] = l end
      end
      if store(lines, key, nil, step) then lastReason = nil else lastReason = why or "no walking stretches" end
    end
    ok, c, reason = pcall(FP.Nav.PlanRoute, OWNER .. "Plan", "player", to, planned)
    if ok and not c and reason == "floor" and pm then
      ok, c, reason = pcall(FP.Nav.PlanRoute, OWNER .. "Plan", { map = pm, x = px, y = py }, to, planned)
    end
  else
    local function done(path, why)
      pending = false
      if path and type(path.waypoints) == "table" and store(toLines(path.waypoints), key, path.yards, step) then
        lastReason = nil
      else
        lastReason = why or "no path"
      end
    end
    ok, c, reason = pcall(FP.Nav.WalkPath, OWNER, "player", to, done)
    if ok and not c and reason == "floor" and pm == at.mapId then
      -- it cannot tell which level you stand on (a city over its own underground): use your map point instead
      ok, c, reason = pcall(FP.Nav.WalkPath, OWNER, { map = pm, x = px, y = py }, to, done)
    end
  end
  if not ok or not c then
    pending = false
    lastReason = ok and (reason or "refused") or tostring(c)
    return false
  end
  cancel = c
  return true
end

-- The current path, or nil when there is none (or it is stale).
function P.Get()
  if current and now() - current.at < FRESH then return current end
  return nil
end

-- Walking yards of the current path when it is the path to `step`, else nil.
function P.YardsTo(step)
  local c = P.Get()
  if c and c.step == step and c.yards then return c.yards end
  return nil
end

function P.Clear()
  if cancel and pending then pcall(cancel) end
  cancel, pending, current = nil, false, nil
end

function P.Tick()
  if not P.Wanted() then P.Clear() return end
  local j = FP.Journey and FP.Journey.Get()
  if not (j and not j.done and not j.handed and P.API()) then P.Clear() return end
  local step = j.steps[j.index]
  local at = step and step.at
  local map = FP.Vendors.PlayerPosition()
  if not (at and map) then current = nil return end
  if map ~= at.mapId then
    -- the step's point is on the zone map and you stand on its city (or the other way round): put it on your map;
    -- when that is not possible it stays where it is and a whole route is asked for
    local x, y = FP.Vendors.ToMap(at.mapId, at.x, at.y, map)
    if x then at = { mapId = map, x = x, y = y } end
  end
  if pending and pendingKey == keyOf(at) and now() - pendingAt < TIMEOUT then return end
  P.RequestTo(at, step)
end

-- ---------------------------------------------------------------------------
-- Farm loops over real terrain
-- ---------------------------------------------------------------------------
-- The planner orders an area's stops by straight-line distance, so a loop can cross cliffs and water. With Shortest
-- Path Forever installed, the real walking cost between every pair of stops is asked for, the stops are put in the
-- cheapest order, and each leg is walked on its path. area.route becomes the reordered stops and area.walk the dense
-- list of points of the whole loop; the map drawers use area.walk when it exists.
local loopGen = 0
local RETRY = 10

local function loopOrder(n, cost, straight)
  local function c(i, j) return (cost[i] and cost[i][j]) or straight(i, j) * 1e4 + 1e7 end
  local order, used = { 1 }, { [1] = true }
  for _ = 2, n do
    local last, best, bestCost = order[#order], nil, math.huge
    for j = 1, n do
      if not used[j] and c(last, j) < bestCost then best, bestCost = j, c(last, j) end
    end
    order[#order + 1] = best
    used[best] = true
  end
  local function total(o)
    local t = 0
    for k = 1, n do t = t + c(o[k], o[k % n + 1]) end
    return t
  end
  -- 2-opt on the closed loop (n is small), keeping the first stop first
  local improved, passes = true, 0
  while improved and passes < 20 do
    improved, passes = false, passes + 1
    for i = 2, n - 1 do
      for j = i + 1, n do
        local cand = {}
        for k = 1, i - 1 do cand[#cand + 1] = order[k] end
        for k = j, i, -1 do cand[#cand + 1] = order[k] end
        for k = j + 1, n do cand[#cand + 1] = order[k] end
        if total(cand) < total(order) - 1e-6 then order, improved = cand, true end
      end
    end
  end
  return order
end

function P.RefineLoop(area, onDone)
  local api = P.API()
  if not (api and type(api.EstimateWalks) == "function" and type(api.WalkPath) == "function") then return end
  if not FP.RouteView.Settings().walkLoops then return end
  if not (area and area.kind ~= "vendor" and area.route and #area.route >= 3 and not area.walk) then return end
  if area.walkTried and now() - area.walkTried < RETRY then return end
  area.walkTried = now()
  loopGen = loopGen + 1
  local gen = loopGen
  local n, m = #area.route, area.mapId
  local stops = {}
  for i, p in ipairs(area.route) do stops[i] = { x = p.x, y = p.y } end
  local function place(i) return { map = m, x = stops[i].x, y = stops[i].y } end
  local function straight(i, j) return math.sqrt((stops[i].x - stops[j].x) ^ 2 + (stops[i].y - stops[j].y) ^ 2) end

  local function walkLegs(order)
    local legs, left = {}, n
    local function legDone()
      left = left - 1
      if left > 0 or gen ~= loopGen then return end
      local walk, route = {}, {}
      for k = 1, n do
        route[k] = stops[order[k]]
        local pts = legs[k] or { stops[order[k]], stops[order[k % n + 1]] }
        for q = (k == 1) and 1 or 2, #pts do walk[#walk + 1] = { x = pts[q].x, y = pts[q].y } end
      end
      area.route, area.walk, area.routeWorld = route, walk, nil
      if onDone then onDone() end
    end
    for k = 1, n do
      local from, to = order[k], order[k % n + 1]
      local ok, c = pcall(FP.Nav.WalkPath, OWNER .. "Leg" .. k, place(from), place(to), function(path)
        if gen ~= loopGen then return end
        if path and type(path.waypoints) == "table" and #path.waypoints > 1 then
          local pts = {}
          for i, w in ipairs(path.waypoints) do pts[i] = { x = w.x, y = w.y } end
          legs[k] = pts
        end
        legDone()
      end)
      if not (ok and c) then legDone() end
    end
  end

  local cost, rows, failed = {}, 0, false
  for i = 1, n do
    local targets, idx = {}, {}
    for j = 1, n do
      if j ~= i then targets[#targets + 1] = place(j) idx[#idx + 1] = j end
    end
    local ok, c = pcall(FP.Nav.EstimateWalks, OWNER .. "Loop" .. i, place(i), targets, function(costs)
      if gen ~= loopGen then return end
      cost[i] = {}
      for k, j in ipairs(idx) do
        local v = costs and costs[k]
        if type(v) == "number" then cost[i][j] = v end
      end
      rows = rows + 1
      if rows == n then walkLegs(loopOrder(n, cost, straight)) end
    end)
    if not (ok and c) then failed = true break end
  end
  if failed then loopGen = loopGen + 1 end
end

-- What /farm path prints.
function P.Status()
  local lines = {}
  pcall(P.Tick)
  local api = P.API()
  lines[#lines + 1] = "navigation provider: " .. FP.Nav.Provider() .. " (mode " .. FP.Nav.MODES[FP.Nav.Settings().mode] .. "); Shortest Path Forever: " .. (api and ("found (API version " .. tostring(api.version) .. "." .. tostring(api.minor) .. ")") or "NOT found")
  local s = FP.RouteView.Settings()
  lines[#lines + 1] = "minimap path: " .. tostring(s.pathMinimap) .. ", world map path: " .. tostring(s.pathWorld)
  local j = FP.Journey and FP.Journey.Get()
  local step = j and not j.done and j.steps[j.index]
  lines[#lines + 1] = "journey: " .. (step and ("step " .. j.index .. ", waypoint " .. (step.at and ("map " .. tostring(step.at.mapId)) or "none")) or "none")
  local map = FP.Vendors.PlayerPosition()
  local _, px, py = FP.Vendors.PlayerPosition()
  lines[#lines + 1] = string.format("your map: %s (%.3f, %.3f)", tostring(map), px or 0, py or 0)
  local at = step and step.at
  if at then
    local x, y = FP.Vendors.ToMap(at.mapId, at.x, at.y, map or at.mapId)
    lines[#lines + 1] = string.format("step point: map %s (%.3f, %.3f), on your map: %s", tostring(at.mapId), at.x or 0, at.y or 0,
      x and string.format("%.3f, %.3f", x, y) or "no")
  end
  local cur = P.Get()
  local npts = 0
  for _, l in ipairs(cur and cur.lines or {}) do npts = npts + #l.pts end
  lines[#lines + 1] = "path: " .. (cur and (#cur.lines .. " line(s), " .. npts .. " points") or "none") .. ", searching: " .. tostring(pending == true)
  if lastReason then lines[#lines + 1] = "last answer from Shortest Path Forever: " .. tostring(lastReason) end
  return lines
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, dt)
  acc = acc + dt
  if acc < EVERY then return end
  acc = 0
  pcall(P.Tick)
end)
