local _, FP = ...

-- Built-in travel planner used when no pathfinding addon is active (Map/Nav.lua).
-- Combines riding, flight points, boats, zeppelins, the tram, hearthstone, and teleports
-- using Dijkstra's algorithm over estimated travel seconds.
local Travel = {}
FP.Travel = Travel

local ON_FOOT_SPEED = 7
local SLOW_MOUNT_SPEED = 11
local MOUNT_SPEED_THRESHOLD = 7.5

local TAXI_SPEED_YDS_PER_SEC = 32
local TAXI_OVERHEAD_SEC = 25
local HEARTHSTONE_ITEM_ID = 6948
local HEARTHSTONE_CAST_SEC = 15
local MAX_HEARTH_COOLDOWN_SEC = 900
local FALLBACK_ZONE_YARDS = 1800
local MIN_RIDE_STEP_SEC = 8

local ISLAND_GROUPS = {
  teldrassil = "teldrassil",
  darnassus = "teldrassil",
}

local function getSettings()
  return FP.DB.Section("travel", { hearth = true, links = true })
end
Travel.Settings = getSettings

local function getTaxiStore()
  return FP.DB.Get().taxi
end

local function getPlayerFaction()
  return FP.Compat.GetFaction()
end

local function trim(text)
  return (text or ""):match("^%s*(.-)%s*$")
end

-- Returns ground speed in yd/s: on foot (7), detected mount speed, or slow mount fallback (11).
function Travel.CurrentSpeed()
  if not (IsMounted and IsMounted()) then return ON_FOOT_SPEED end
  local _, runSpeed = GetUnitSpeed("player")
  if type(runSpeed) == "number" and runSpeed > MOUNT_SPEED_THRESHOLD then
    return runSpeed
  end
  return SLOW_MOUNT_SPEED
end

-- ---------------------------------------------------------------------------
-- Flight point discovery
-- ---------------------------------------------------------------------------
local function learnTaxiNodes()
  if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID) then return end
  local okMap, mapId = pcall(GetTaxiMapID)
  if not okMap or not mapId then return end

  local okNodes, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapId)
  if not okNodes or type(nodes) ~= "table" then return end

  local unreachableState = _G.Enum and _G.Enum.FlightPathState and _G.Enum.FlightPathState.Unreachable
  local store = getTaxiStore()

  for _, node in ipairs(nodes) do
    if node.name and node.position and node.state ~= unreachableState then
      local x, y = node.position:GetXY()
      local key = mapId .. ":" .. tostring(node.nodeID or node.name)
      store[key] = { name = node.name, m = mapId, x = x, y = y }
    end
  end
end

local taxiWatcher = CreateFrame and CreateFrame("Frame")
if taxiWatcher then
  taxiWatcher:RegisterEvent("TAXIMAP_OPENED")
  taxiWatcher:SetScript("OnEvent", function()
    pcall(learnTaxiNodes)
  end)
end

-- ---------------------------------------------------------------------------
-- Graph construction & distance helpers
-- ---------------------------------------------------------------------------
local cachedGraph, cachedGraphKey

local function populateWorldCoords(node)
  local cont, wx, wy = FP.Vendors.WorldPos(node.m, node.x, node.y)
  node.cont, node.wx, node.wy = cont, wx, wy
end

local function countLearnedTaxies()
  local count = 0
  for _ in pairs(getTaxiStore()) do
    count = count + 1
  end
  return count
end

local function buildTravelGraph()
  local faction = getPlayerFaction()
  local zoneIdByName, zoneNameById = {}, {}

  for _, zone in ipairs(FP.Data.GetZones()) do
    local lowerName = zone.name:lower()
    if not zoneIdByName[lowerName] then
      zoneIdByName[lowerName] = zone.id
    end
    zoneNameById[zone.id] = zone.name
  end

  local graph = { nodes = {}, byName = {}, links = {}, nameById = zoneNameById }
  local learnedContinents = {}

  local function registerNode(node)
    populateWorldCoords(node)
    graph.nodes[#graph.nodes + 1] = node
    graph.byName[node.name] = node
    return node
  end

  for _, learned in pairs(getTaxiStore()) do
    local node = registerNode({
      name = learned.name,
      kind = "fp",
      faction = "N",
      m = learned.m,
      x = learned.x,
      y = learned.y,
      learned = true,
    })
    if node.cont then
      learnedContinents[node.cont] = true
    end
  end

  for line in FP.TravelData.nodes:gmatch("[^\n]+") do
    local kind, nodeFaction, zoneName, name, xStr, yStr =
      line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    local mapId = kind and zoneIdByName[zoneName:lower()]
    if mapId and (nodeFaction == "N" or not faction or nodeFaction == faction) then
      local node = {
        name = name,
        kind = kind,
        faction = nodeFaction,
        m = mapId,
        x = tonumber(xStr) / 100,
        y = tonumber(yStr) / 100,
        zone = zoneName,
      }
      populateWorldCoords(node)
      -- Once flight masters are opened on a continent, trust learned nodes over static approximations.
      if not (kind == "fp" and node.cont and learnedContinents[node.cont]) then
        graph.nodes[#graph.nodes + 1] = node
        graph.byName[name] = node
      end
    end
  end

  for line in FP.TravelData.links:gmatch("[^\n]+") do
    local kind, fromName, toName, secsStr, linkFaction =
      line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    local fromNode = graph.byName[fromName or ""]
    local toNode = graph.byName[toName or ""]
    if fromNode and toNode and (linkFaction == "N" or not faction or linkFaction == faction) then
      local secs = tonumber(secsStr)
      graph.links[fromNode] = graph.links[fromNode] or {}
      graph.links[toNode] = graph.links[toNode] or {}
      table.insert(graph.links[fromNode], { to = toNode, secs = secs, kind = kind })
      table.insert(graph.links[toNode], { to = fromNode, secs = secs, kind = kind })
    end
  end

  return graph
end

local function getTravelGraph()
  local cacheKey = (getPlayerFaction() or "?") .. "#" .. countLearnedTaxies()
  if not cachedGraph or cachedGraphKey ~= cacheKey then
    cachedGraph = buildTravelGraph()
    cachedGraphKey = cacheKey
  end
  return cachedGraph
end

local function distanceInYards(nodeA, nodeB)
  if nodeA.cont and nodeA.cont == nodeB.cont then
    local dx, dy = nodeA.wx - nodeB.wx, nodeA.wy - nodeB.wy
    return math.sqrt(dx * dx + dy * dy)
  end
  if not nodeA.cont and not nodeB.cont and nodeA.m == nodeB.m then
    local dx, dy = nodeA.x - nodeB.x, nodeA.y - nodeB.y
    return math.sqrt(dx * dx + dy * dy) * FALLBACK_ZONE_YARDS
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Hearthstone & teleport shortcuts
-- ---------------------------------------------------------------------------
local function findBindNode(graph, bindName)
  local lowerBind = bindName:lower()
  local bestMatch
  for _, node in ipairs(graph.nodes) do
    local lowerName = node.name:lower()
    if lowerName == lowerBind
      or (node.zone and node.zone:lower() == lowerBind and node.kind == "fp")
      or lowerName:find(lowerBind, 1, true)
    then
      bestMatch = bestMatch or node
      if lowerName == lowerBind then
        return node
      end
    end
  end
  return bestMatch
end

function Travel.BindLocation()
  return FP.Compat.GetBindLocation()
end

local function getHearthInfo(graph)
  local bindName = getSettings().hearthAt or FP.Compat.GetBindLocation()
  if not bindName then return nil end
  if FP.Compat.GetItemCount(HEARTHSTONE_ITEM_ID) < 1 then return nil end

  local cooldownSec = FP.Compat.GetItemCooldownLeft(HEARTHSTONE_ITEM_ID)
  if cooldownSec > MAX_HEARTH_COOLDOWN_SEC then return nil end

  local node = findBindNode(graph, bindName)
  if not node then return nil end

  return { node = node, secs = HEARTHSTONE_CAST_SEC + cooldownSec, bind = bindName }
end

function Travel.Teleports()
  local faction = getPlayerFaction()
  local savedShortcuts = getSettings().shortcuts or {}
  local teleports = {}

  for line in FP.TravelData.teleports:gmatch("[^\n]+") do
    local spellStr, key, label, dest, secsStr, tpFaction =
      line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    if key and (tpFaction == "N" or not faction or tpFaction == faction) then
      local spellId = tonumber(spellStr)
      local isKnown = FP.Compat.IsSpellKnown(spellId)
      local enabled = savedShortcuts[key]
      if enabled == nil then enabled = isKnown end
      teleports[#teleports + 1] = {
        key = key,
        label = label,
        spell = spellId,
        known = isKnown,
        enabled = enabled,
        dest = dest,
        secs = tonumber(secsStr),
      }
    end
  end
  return teleports
end

function Travel.SetShortcut(key, enabled)
  local settings = getSettings()
  settings.shortcuts = settings.shortcuts or {}
  settings.shortcuts[key] = enabled
end

local function getActiveTeleports(graph, hearthInfo)
  local active = {}
  for _, tp in ipairs(Travel.Teleports()) do
    if tp.enabled then
      local destNode = (tp.dest == "@hearth") and (hearthInfo and hearthInfo.node or nil) or graph.byName[tp.dest]
      if destNode then
        active[#active + 1] = { node = destNode, secs = tp.secs, label = tp.label }
      end
    end
  end
  return active
end

-- ---------------------------------------------------------------------------
-- Shortest-path search (Dijkstra)
-- ---------------------------------------------------------------------------
local function findShortestRoute(graph, startNode, goalNode, options, speed, hearthInfo, teleports)
  local allNodes = {}
  for _, node in ipairs(graph.nodes) do allNodes[#allNodes + 1] = node end
  allNodes[#allNodes + 1] = startNode
  allNodes[#allNodes + 1] = goalNode

  local function getIsland(node)
    return ISLAND_GROUPS[(node.zone or graph.nameById[node.m] or ""):lower()]
  end

  local dist, previous, stepMeta, visited = {}, {}, {}, {}
  for _, node in ipairs(allNodes) do dist[node] = math.huge end
  dist[startNode] = 0

  local function relaxEdge(fromNode, toNode, costSecs, kind, label)
    local newDist = dist[fromNode] + costSecs
    if newDist < dist[toNode] then
      dist[toNode] = newDist
      previous[toNode] = fromNode
      stepMeta[toNode] = { kind = kind, label = label }
    end
  end

  while true do
    local current, bestDist = nil, math.huge
    for _, node in ipairs(allNodes) do
      if not visited[node] and dist[node] < bestDist then
        current, bestDist = node, dist[node]
      end
    end
    if not current or current == goalNode then break end
    visited[current] = true

    for _, target in ipairs(allNodes) do
      if target ~= current and target ~= startNode and not visited[target] then
        local yards = distanceInYards(current, target)
        if yards then
          if getIsland(current) == getIsland(target) then
            relaxEdge(current, target, yards / speed, "ride")
          end
          if options.fly and current.kind == "fp" and target.kind == "fp" then
            relaxEdge(current, target, TAXI_OVERHEAD_SEC + yards / TAXI_SPEED_YDS_PER_SEC, "fly")
          end
        end
      end
    end

    for _, link in ipairs(graph.links[current] or {}) do
      if (options.links or link.kind == "walk") and not visited[link.to] then
        relaxEdge(current, link.to, link.secs, link.kind)
      end
    end

    if current == startNode and options.hearth and hearthInfo then
      relaxEdge(current, hearthInfo.node, hearthInfo.secs, "hearth", hearthInfo.bind)
    end

    if current == startNode and options.teleports then
      for _, tp in ipairs(teleports) do
        relaxEdge(current, tp.node, tp.secs, "teleport", tp.label)
      end
    end
  end

  if dist[goalNode] == math.huge then return nil end

  local steps = {}
  local cursor = goalNode
  while previous[cursor] do
    local meta = stepMeta[cursor]
    table.insert(steps, 1, {
      kind = meta.kind,
      label = meta.label,
      from = previous[cursor],
      to = cursor,
      secs = dist[cursor] - dist[previous[cursor]],
    })
    cursor = previous[cursor]
  end

  return { total = dist[goalNode], steps = steps }
end

local function describeStep(step)
  local kind = step.kind
  if kind == "ride" then return "Go to " .. step.to.name end
  if kind == "fly" then return string.format("Fly from %s to %s", step.from.name, step.to.name) end
  if kind == "hearth" then return string.format("Use your hearthstone (bound at %s)", step.label or step.to.name) end
  if kind == "walk" then return string.format("Walk from %s to %s", step.from.name, step.to.name) end
  if kind == "teleport" then return string.format("Cast %s (arrive at %s)", step.label, step.to.name) end
  return string.format("Take the %s from %s to %s", kind, step.from.name, step.to.name)
end

function Travel.FormatTime(seconds)
  seconds = math.floor(seconds + 0.5)
  if seconds < 60 then return seconds .. " s" end
  return string.format("%d min %02d s", math.floor(seconds / 60), seconds % 60)
end

function Travel.Plan(destination)
  local playerMap, playerX, playerY = FP.Vendors.PlayerPosition()
  if not playerMap then
    return nil, "your position is unknown here (instance or loading screen)"
  end

  local graph = getTravelGraph()
  local settings = getSettings()
  local speed = Travel.CurrentSpeed()

  local startNode = { name = "your position", kind = "start", m = playerMap, x = playerX, y = playerY }
  populateWorldCoords(startNode)

  local goalNode = { name = destination.name or "destination", kind = "dest", m = destination.m, x = destination.x, y = destination.y }
  populateWorldCoords(goalNode)

  local hearthInfo = settings.hearth and getHearthInfo(graph) or nil
  local teleports = getActiveTeleports(graph, hearthInfo or getHearthInfo(graph))

  local function computeRoute(options)
    local result = findShortestRoute(graph, startNode, goalNode, options, speed, hearthInfo, teleports)
    if result then
      local filteredSteps = {}
      for _, step in ipairs(result.steps) do
        if step.kind ~= "ride" or step.secs >= MIN_RIDE_STEP_SEC then
          step.text = describeStep(step)
          filteredSteps[#filteredSteps + 1] = step
        end
      end
      result.steps = filteredSteps
    end
    return result
  end

  local best = computeRoute({ fly = true, links = settings.links, hearth = settings.hearth, teleports = true })
  if not best then
    return nil, "no way found: the destination is on another continent with no known link"
  end

  local usedKinds = {}
  for _, step in ipairs(best.steps) do
    usedKinds[step.kind] = true
  end

  local alternatives = {}
  local function addAlternative(label, options)
    local route = computeRoute(options)
    if route and math.abs(route.total - best.total) > 1 then
      alternatives[#alternatives + 1] = { label = label, route = route }
    end
  end

  if usedKinds.hearth then
    addAlternative("Without the hearthstone", { fly = true, links = settings.links, hearth = false, teleports = true })
  end
  if usedKinds.teleport then
    addAlternative("Without teleport spells", { fly = true, links = settings.links, hearth = settings.hearth, teleports = false })
  end
  if usedKinds.boat or usedKinds.zeppelin or usedKinds.tram then
    addAlternative("Without boats and zeppelins", { fly = true, links = false, hearth = settings.hearth, teleports = true })
  end
  if usedKinds.fly then
    addAlternative("Without flight paths", { fly = false, links = settings.links, hearth = settings.hearth, teleports = true })
  end

  local groundOnly = computeRoute({ fly = false, links = false, hearth = false, teleports = false })
  if groundOnly and (#best.steps > 1 or (best.steps[1] and best.steps[1].kind ~= "ride")) then
    alternatives[#alternatives + 1] = { label = "On the ground only", route = groundOnly }
  end

  return { best = best, alternatives = alternatives, hearth = hearthInfo ~= nil }
end

-- ---------------------------------------------------------------------------
-- Destination search & formatting
-- ---------------------------------------------------------------------------
function Travel.Search(text, limit)
  local query = trim(text):lower()
  local graph = getTravelGraph()
  local results, seenNames = {}, {}
  limit = limit or 12

  if query ~= "" then
    for _, node in ipairs(graph.nodes) do
      if #results >= limit then break end
      if node.name:lower():find(query, 1, true) then
        results[#results + 1] = { name = node.name, m = node.m, x = node.x, y = node.y, detail = node.zone, node = node.name }
        seenNames[node.name] = true
      end
    end

    for _, zone in ipairs(FP.Data.GetZones()) do
      if #results >= limit then break end
      if zone.name:lower():find(query, 1, true) and not seenNames[zone.name] then
        local flightHub
        for _, node in ipairs(graph.nodes) do
          if node.m == zone.id and node.kind == "fp" then
            flightHub = node
            break
          end
        end
        if flightHub then
          results[#results + 1] = {
            name = zone.name .. " (" .. flightHub.name .. ")",
            m = flightHub.m, x = flightHub.x, y = flightHub.y,
            detail = "zone", node = flightHub.name,
          }
        else
          results[#results + 1] = {
            name = zone.name, m = zone.id, x = 0.5, y = 0.5, detail = "middle of the zone",
          }
        end
      end
    end
  end

  return results
end

function Travel.Lines(result)
  local lines = {}
  local best = result.best
  lines[#lines + 1] = string.format("|cff40ff40Fastest: about %s|r", Travel.FormatTime(best.total))
  if #best.steps == 0 then
    lines[#lines + 1] = "You are already there."
  end
  for i, step in ipairs(best.steps) do
    lines[#lines + 1] = string.format("%d. %s  |cff9d9d9d(~%s)|r", i, step.text, Travel.FormatTime(step.secs))
  end
  if #result.alternatives > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Other options|r"
    for _, alt in ipairs(result.alternatives) do
      lines[#lines + 1] = string.format("%s: about %s", alt.label, Travel.FormatTime(alt.route.total))
    end
  end
  return lines
end
