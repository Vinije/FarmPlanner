local ADDON, FP = ...

-- Farm loops over real terrain, when Shortest Path Forever is the navigation provider (Map/Nav.lua).
local P = {}
FP.WalkLoops = P

local OWNER = "FarmPlanner"

local function now() return GetTime and GetTime() or 0 end

function P.API()
  return FP.Nav.SpfApi()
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

function P.Refine(area, onDone)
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

