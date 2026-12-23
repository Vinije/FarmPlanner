local _, FP = ...

-- Refines farming area loops over real terrain when Shortest Path Forever is active.
local WalkLoops = {}
FP.WalkLoops = WalkLoops

local PROVIDER_OWNER = "FarmPlanner"
local RETRY_INTERVAL_SEC = 10
local generation = 0

local function getNow()
  return GetTime and GetTime() or 0
end

function WalkLoops.API()
  return FP.Nav.SpfApi()
end

-- Greedy nearest-neighbour tour followed by 2-opt improvement (keeping stop 1 fixed).
local function computeBestLoopOrder(count, costMatrix, straightDistFn)
  local function edgeCost(i, j)
    return (costMatrix[i] and costMatrix[i][j]) or (straightDistFn(i, j) * 1e4 + 1e7)
  end

  local order = { 1 }
  local used = { [1] = true }
  for _ = 2, count do
    local last = order[#order]
    local bestIdx, bestCost = nil, math.huge
    for j = 1, count do
      if not used[j] and edgeCost(last, j) < bestCost then
        bestIdx, bestCost = j, edgeCost(last, j)
      end
    end
    order[#order + 1] = bestIdx
    used[bestIdx] = true
  end

  local function totalCost(tour)
    local sum = 0
    for k = 1, count do
      sum = sum + edgeCost(tour[k], tour[k % count + 1])
    end
    return sum
  end

  local improved, passes = true, 0
  while improved and passes < 20 do
    improved = false
    passes = passes + 1
    for i = 2, count - 1 do
      for j = i + 1, count do
        local candidate = {}
        for k = 1, i - 1 do candidate[#candidate + 1] = order[k] end
        for k = j, i, -1 do candidate[#candidate + 1] = order[k] end
        for k = j + 1, count do candidate[#candidate + 1] = order[k] end
        if totalCost(candidate) < totalCost(order) - 1e-6 then
          order = candidate
          improved = true
        end
      end
    end
  end
  return order
end

function WalkLoops.Refine(area, onDone)
  local api = WalkLoops.API()
  if not (api and type(api.EstimateWalks) == "function" and type(api.WalkPath) == "function") then return end
  if not FP.RouteView.Settings().walkLoops then return end
  if not (area and area.kind ~= "vendor" and area.route and #area.route >= 3 and not area.walk) then return end
  if area.walkTried and (getNow() - area.walkTried) < RETRY_INTERVAL_SEC then return end

  area.walkTried = getNow()
  generation = generation + 1
  local currentGen = generation
  local stopCount = #area.route
  local mapId = area.mapId

  local stops = {}
  for i, point in ipairs(area.route) do
    stops[i] = { x = point.x, y = point.y }
  end

  local function toPlace(index)
    return { map = mapId, x = stops[index].x, y = stops[index].y }
  end

  local function straightDistance(i, j)
    return math.sqrt((stops[i].x - stops[j].x) ^ 2 + (stops[i].y - stops[j].y) ^ 2)
  end

  local function requestWalkLegs(order)
    local legPoints = {}
    local pendingLegs = stopCount

    local function onLegComplete()
      pendingLegs = pendingLegs - 1
      if pendingLegs > 0 or currentGen ~= generation then return end

      local walkPath, orderedRoute = {}, {}
      for k = 1, stopCount do
        orderedRoute[k] = stops[order[k]]
        local pts = legPoints[k] or { stops[order[k]], stops[order[k % stopCount + 1]] }
        for q = (k == 1) and 1 or 2, #pts do
          walkPath[#walkPath + 1] = { x = pts[q].x, y = pts[q].y }
        end
      end
      area.route, area.walk, area.routeWorld = orderedRoute, walkPath, nil
      if onDone then onDone() end
    end

    for k = 1, stopCount do
      local fromIdx = order[k]
      local toIdx = order[k % stopCount + 1]
      local ok, started = pcall(FP.Nav.WalkPath, PROVIDER_OWNER .. "Leg" .. k, toPlace(fromIdx), toPlace(toIdx), function(path)
        if currentGen ~= generation then return end
        if path and type(path.waypoints) == "table" and #path.waypoints > 1 then
          local pts = {}
          for i, wp in ipairs(path.waypoints) do
            pts[i] = { x = wp.x, y = wp.y }
          end
          legPoints[k] = pts
        end
        onLegComplete()
      end)
      if not (ok and started) then onLegComplete() end
    end
  end

  local costMatrix = {}
  local completedRows = 0
  local hasFailed = false

  for i = 1, stopCount do
    local targets, targetIndices = {}, {}
    for j = 1, stopCount do
      if j ~= i then
        targets[#targets + 1] = toPlace(j)
        targetIndices[#targetIndices + 1] = j
      end
    end

    local ok, started = pcall(FP.Nav.EstimateWalks, PROVIDER_OWNER .. "Loop" .. i, toPlace(i), targets, function(costs)
      if currentGen ~= generation then return end
      costMatrix[i] = {}
      for k, j in ipairs(targetIndices) do
        local cost = costs and costs[k]
        if type(cost) == "number" then
          costMatrix[i][j] = cost
        end
      end
      completedRows = completedRows + 1
      if completedRows == stopCount then
        requestWalkLegs(computeBestLoopOrder(stopCount, costMatrix, straightDistance))
      end
    end)
    if not (ok and started) then
      hasFailed = true
      break
    end
  end

  if hasFailed then
    generation = generation + 1
  end
end
