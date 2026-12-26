local _, FP = ...

local Planner = {}
FP.Planner = Planner

-- World map zones are roughly 3:2, so x is scaled by this factor when computing Euclidean distance.
local ZONE_ASPECT_RATIO = 1.5
local TRAVEL_YARDS_PER_SEC = 12
local UNKNOWN_LEG_HOURS = 3 / 60

local MAX_AREAS = 4
local MIN_ALT_SCORE = 0.3
local TRUSTED_KILLS = 5
local MAX_VENDORS = 3
local MAX_DROP_ZONES = 5
local MAX_GATHER_ZONES = 5

-- Efficiency model estimates: respawn timers (sec) and hourly clear caps for a solo player.
local RESPAWN_SECONDS = { drop = 120, gather = 300 }
local CLEAR_CAP_PER_HOUR = { drop = 150, gather = 60 }
local ELITE_CAP_PER_HOUR = 40
local MAX_ROUTE_POINTS = 14

Planner.TYPICAL_RADIUS = 0.06
local MIN_RADIUS = 0.035
local MAX_RADIUS = 0.10
local MAX_SHAPE_POINTS = 60

local function makeCellKey(cellX, cellY)
  return cellX * 4096 + cellY
end

local function buildSpatialGrid(points, cellSize)
  local grid = {}
  for _, point in ipairs(points) do
    point.cx = math.floor(point.sx / cellSize)
    point.cy = math.floor(point.sy / cellSize)
    local key = makeCellKey(point.cx, point.cy)
    local bucket = grid[key]
    if not bucket then
      bucket = {}
      grid[key] = bucket
    end
    bucket[#bucket + 1] = point
  end
  return grid
end

-- Calls visitor(point) for every alive point within radius (scaled units) of (centerX, centerY).
local function forEachNear(grid, cellSize, centerX, centerY, radius, visitor)
  local minCx = math.floor(centerX / cellSize)
  local minCy = math.floor(centerY / cellSize)
  local span = math.ceil(radius / cellSize)
  local radiusSq = radius * radius

  for ix = minCx - span, minCx + span do
    for iy = minCy - span, minCy + span do
      local bucket = grid[makeCellKey(ix, iy)]
      if bucket then
        for i = 1, #bucket do
          local point = bucket[i]
          if point.alive then
            local dx, dy = point.sx - centerX, point.sy - centerY
            if dx * dx + dy * dy <= radiusSq then
              visitor(point)
            end
          end
        end
      end
    end
  end
end

local function getSortedKeys(tbl)
  local keys = {}
  for key in pairs(tbl) do keys[#keys + 1] = key end
  table.sort(keys)
  return keys
end

local function shallowCopyArea(area)
  local copy = {}
  for key, value in pairs(area) do copy[key] = value end
  return copy
end

-- Builds a nearest-neighbour walking loop through thinned spawn points.
local function buildRoute(members, startPoint, radius)
  local kept = {}
  local minDistSq = (radius / 4) ^ 2

  for _, point in ipairs(members) do
    local isFarEnough = true
    for _, existing in ipairs(kept) do
      local dx, dy = point.sx - existing.sx, point.sy - existing.sy
      if dx * dx + dy * dy < minDistSq then
        isFarEnough = false
        break
      end
    end
    if isFarEnough then kept[#kept + 1] = point end
  end

  if #kept > MAX_ROUTE_POINTS then
    table.sort(kept, function(a, b) return a.w > b.w end)
    for i = #kept, MAX_ROUTE_POINTS + 1, -1 do kept[i] = nil end
  end

  local route = { { x = startPoint.x, y = startPoint.y } }
  local remaining = {}
  for _, point in ipairs(kept) do
    if point ~= startPoint then remaining[#remaining + 1] = point end
  end

  local current = startPoint
  while #remaining > 0 do
    local bestIndex, bestDistSq = 1, math.huge
    for i, point in ipairs(remaining) do
      local dx, dy = point.sx - current.sx, point.sy - current.sy
      local distSq = dx * dx + dy * dy
      if distSq < bestDistSq then
        bestIndex, bestDistSq = i, distSq
      end
    end
    current = table.remove(remaining, bestIndex)
    route[#route + 1] = { x = current.x, y = current.y }
  end
  return route
end

-- Computes thinned spawn spots so the map draws an organic cloud shape instead of a circle.
local function buildShape(members, radius)
  local spotRadius = math.max(radius * 0.35, 0.02)
  local minDistSq = (spotRadius * 0.6) ^ 2
  local kept = {}

  for _, point in ipairs(members) do
    if #kept >= MAX_SHAPE_POINTS then break end
    local isFarEnough = true
    for _, existing in ipairs(kept) do
      local dx, dy = (point.x - existing.x) * ZONE_ASPECT_RATIO, point.y - existing.y
      if dx * dx + dy * dy < minDistSq then
        isFarEnough = false
        break
      end
    end
    if isFarEnough then
      kept[#kept + 1] = { x = point.x, y = point.y }
    end
  end
  return { r = spotRadius, pts = kept }
end

local function buildAreaDescriptor(grid, cellSize, centerX, centerY, radius, npcInfo, mapId, isGather)
  local members, countsByNpc = {}, {}
  local totalScore, eliteCount = 0, 0

  forEachNear(grid, cellSize, centerX, centerY, radius, function(point)
    members[#members + 1] = point
    totalScore = totalScore + point.w
    countsByNpc[point.npc] = (countsByNpc[point.npc] or 0) + 1
    if npcInfo[point.npc].elite then
      eliteCount = eliteCount + 1
    end
  end)
  if #members == 0 then return nil end

  local npcs, isTrusted, hasDatabase = {}, false, false
  for npcKey, count in pairs(countsByNpc) do
    local info = npcInfo[npcKey]
    npcs[#npcs + 1] = {
      id = info.id or npcKey,
      name = info.name,
      p = info.p,
      hits = info.hits,
      kills = info.kills,
      basis = info.basis,
      level = info.level,
      lmin = info.lmin,
      lmax = info.lmax,
      ctype = info.ctype,
      caster = info.caster,
      ranged = info.ranged,
      elite = info.elite,
      count = count,
      contrib = count * info.p,
      label = info.label,
    }
    if info.kills >= TRUSTED_KILLS then isTrusted = true end
    if info.basis == "database" then hasDatabase = true end
  end

  table.sort(npcs, function(a, b)
    if a.contrib ~= b.contrib then return a.contrib > b.contrib end
    return a.id < b.id
  end)

  -- Pick an actual spawn nearest the centroid so navigation never targets unwalkable terrain.
  local targetPoint, bestDistSq = members[1], math.huge
  for _, point in ipairs(members) do
    local dx, dy = point.sx - centerX, point.sy - centerY
    local distSq = dx * dx + dy * dy
    if distSq < bestDistSq then
      targetPoint, bestDistSq = point, distSq
    end
  end

  local kind = isGather and "gather" or "drop"
  local eliteShare = eliteCount / #members
  local clearCap = CLEAR_CAP_PER_HOUR[kind] * (1 - eliteShare) + ELITE_CAP_PER_HOUR * eliteShare
  local killsPerHour = math.min(#members * 3600 / RESPAWN_SECONDS[kind], clearCap)
  local avgChance = totalScore / #members

  return {
    mapId = mapId,
    x = centerX / ZONE_ASPECT_RATIO,
    y = centerY,
    rx = radius / ZONE_ASPECT_RATIO,
    ry = radius,
    tx = targetPoint.x,
    ty = targetPoint.y,
    score = totalScore,
    spawns = #members,
    chance = avgChance,
    killsPerHour = killsPerHour,
    perHour = killsPerHour * avgChance,
    density = #members / (math.pi * (radius / ZONE_ASPECT_RATIO) * radius * 10000),
    eliteShare = eliteShare,
    route = buildRoute(members, targetPoint, radius),
    shape = buildShape(members, radius),
    npcs = npcs,
    trusted = isTrusted,
    hasDatabase = hasDatabase,
  }
end

-- Computes cluster radius from median nearest-neighbour spacing so dense camps get tight outlines.
local function computeAutoRadius(points)
  local count = #points
  if count < 2 then return MIN_RADIUS end

  local sampleStep = math.max(1, math.floor(count / 150))
  local nearestDistances = {}
  for i = 1, count, sampleStep do
    local point = points[i]
    local bestDistSq = math.huge
    for j = 1, count do
      if j ~= i then
        local dx, dy = point.sx - points[j].sx, point.sy - points[j].sy
        local distSq = dx * dx + dy * dy
        if distSq > 0 and distSq < bestDistSq then
          bestDistSq = distSq
        end
      end
    end
    if bestDistSq < math.huge then
      nearestDistances[#nearestDistances + 1] = math.sqrt(bestDistSq)
    end
    FP.Jobs.Yield()
  end

  if #nearestDistances == 0 then return MIN_RADIUS end
  table.sort(nearestDistances)
  local median = nearestDistances[math.ceil(#nearestDistances / 2)]
  return math.min(MAX_RADIUS, math.max(MIN_RADIUS, median * 4))
end

local function clusterPoints(points, npcInfo, radius, mapId, isGather)
  radius = radius or computeAutoRadius(points)
  local areas = {}
  local grid = buildSpatialGrid(points, radius)

  for n = 1, MAX_AREAS do
    local bestSeed, bestScore = nil, 0
    for _, point in ipairs(points) do
      if point.alive then
        local score = 0
        forEachNear(grid, radius, point.sx, point.sy, radius, function(neighbor)
          score = score + neighbor.w
        end)
        if score > bestScore then
          bestSeed, bestScore = point, score
        end
      end
      FP.Jobs.Yield()
    end

    if not bestSeed then break end
    if n > 1 and bestScore < areas[1].score * MIN_ALT_SCORE then break end

    local centerX, centerY = bestSeed.sx, bestSeed.sy
    for _ = 1, 2 do
      local sumWeight, sumX, sumY = 0, 0, 0
      forEachNear(grid, radius, centerX, centerY, radius, function(neighbor)
        sumWeight = sumWeight + neighbor.w
        sumX = sumX + neighbor.sx * neighbor.w
        sumY = sumY + neighbor.sy * neighbor.w
      end)
      if sumWeight > 0 then
        centerX, centerY = sumX / sumWeight, sumY / sumWeight
      end
    end

    local area = buildAreaDescriptor(grid, radius, centerX, centerY, radius, npcInfo, mapId, isGather)
    if not area then break end
    areas[#areas + 1] = area

    forEachNear(grid, radius, centerX, centerY, radius * 2, function(neighbor)
      neighbor.alive = false
    end)
  end

  table.sort(areas, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.score > b.score
  end)
  return areas
end

local function findDropsUncached(mapId, itemId, radius, filter)
  local Data = FP.Data
  local spawns = Data.GetSpawns(mapId)
  local npcInfo, points = {}, {}

  for _, npcId in ipairs(getSortedKeys(spawns)) do
    FP.Jobs.Yield()
    if Data.NpcDrops(npcId, itemId) and Data.PassesFilter(npcId, filter) then
      local rate, hits, kills, basis = Data.GetRate(npcId, itemId)
      local mob = Data.GetMobInfo(npcId)
      npcInfo[npcId] = {
        name = Data.GetNpcName(npcId),
        p = rate,
        hits = hits,
        kills = kills,
        basis = basis,
        level = mob.level,
        lmin = mob.lmin,
        lmax = mob.lmax,
        ctype = mob.ctype,
        caster = mob.caster,
        ranged = mob.ranged,
        elite = mob.elite,
      }
      for _, pt in ipairs(spawns[npcId]) do
        points[#points + 1] = {
          x = pt.x, y = pt.y, sx = pt.x * ZONE_ASPECT_RATIO, sy = pt.y, w = rate, npc = npcId, alive = true,
        }
      end
    end
  end

  local mobCount = 0
  for _ in pairs(npcInfo) do mobCount = mobCount + 1 end
  if #points == 0 then
    return { areas = {}, points = 0, mobs = mobCount }
  end

  return {
    areas = clusterPoints(points, npcInfo, radius, mapId, false),
    points = #points,
    mobs = mobCount,
  }
end

local findCache, findCacheVersion = {}, -1

function Planner.Find(mapId, itemId, radius, filter)
  local Data = FP.Data
  if findCacheVersion ~= Data.cacheVersion then
    findCache, findCacheVersion = {}, Data.cacheVersion
  end
  local cacheKey = mapId .. "|" .. itemId .. "|" .. (radius or "auto") .. "|" .. Data.FilterKey(filter)
  local cached = findCache[cacheKey]
  if not cached then
    cached = findDropsUncached(mapId, itemId, radius, filter)
    findCache[cacheKey] = cached
  end
  return cached
end

local function assessNearbyDanger(mapId, x, y, maxDist, playerLevel)
  local Data = FP.Data
  local maxDistSq = maxDist * maxDist
  local elites, hardMobs, maxLevel = 0, 0, nil

  for npcId, pts in pairs(Data.GetSpawns(mapId) or {}) do
    local mob = Data.GetMobInfo(npcId)
    if mob then
      local mobMax = mob.lmax or mob.level
      local isHard = playerLevel and mobMax and mobMax >= playerLevel + 3
      if mob.elite or isHard then
        for _, pt in ipairs(pts) do
          local dx, dy = (pt.x - x) * ZONE_ASPECT_RATIO, pt.y - y
          if dx * dx + dy * dy <= maxDistSq then
            if mob.elite then elites = elites + 1 end
            if isHard then hardMobs = hardMobs + 1 end
            if mobMax and (not maxLevel or mobMax > maxLevel) then maxLevel = mobMax end
            break
          end
        end
      end
    end
  end
  return elites, hardMobs, maxLevel
end

function Planner.FindGather(mapId, itemId, radius, filter)
  local Data = FP.Data
  if not FP.Gather or (filter and (filter.type or filter.style)) then
    return { areas = {}, points = 0, sources = 0 }
  end

  local playerLevel = FP.Compat and FP.Compat.PlayerLevel and FP.Compat.PlayerLevel()
  local points, infoByKey = {}, {}
  for _, source in ipairs(FP.Gather.Sources(mapId, itemId)) do
    if source.kind == "skin" then
      local mob = Data.GetMobInfo(source.npc)
      local skinFilter = filter and { minLevel = filter.minLevel, maxLevel = filter.maxLevel, noElite = filter.noElite }
      if Data.PassesFilter(source.npc, skinFilter) then
        infoByKey[source.key] = {
          name = source.name, p = source.w, hits = 0, kills = 0, level = mob.level, lmin = mob.lmin, lmax = mob.lmax,
          elite = mob.elite, label = "skin", id = source.npc, ctype = mob.ctype, caster = mob.caster, ranged = mob.ranged,
        }
      end
    else
      infoByKey[source.key] = { name = source.name, p = source.w, hits = 0, kills = 0, label = source.kind }
    end

    if infoByKey[source.key] then
      for _, pin in ipairs(source.pins) do
        local nearbyElites, nearbyHard, maxLvl = assessNearbyDanger(mapId, pin.x, pin.y, 0.035, playerLevel)
        if not (source.kind ~= "skin" and filter and filter.noElite and nearbyElites > 0) then
          local penalty = 1.0
          if nearbyElites > 0 then penalty = penalty * 0.2 end
          if nearbyHard > 0 then penalty = penalty * 0.4 end
          points[#points + 1] = {
            x = pin.x, y = pin.y, sx = pin.x * ZONE_ASPECT_RATIO, sy = pin.y,
            w = source.w * penalty, npc = source.key, alive = true,
            nearbyElite = nearbyElites > 0, nearbyHard = nearbyHard > 0, maxLvl = maxLvl,
          }
        end
      end
    end
  end

  local sourceCount = 0
  for _ in pairs(infoByKey) do sourceCount = sourceCount + 1 end
  if #points == 0 then
    return { areas = {}, points = 0, sources = sourceCount }
  end

  local areas = clusterPoints(points, infoByKey, radius, mapId, true)
  for _, area in ipairs(areas) do
    area.kind = "gather"
    local elites, hard, maxLvl = assessNearbyDanger(mapId, area.tx or area.x, area.ty or area.y, 0.05, playerLevel)
    if elites > 0 then
      area.eliteShare = math.max(area.eliteShare or 0, math.min(1, elites / math.max(1, area.spawns or 1)))
    end
    area.nearbyHard = hard > 0
    area.maxNearbyLevel = maxLvl
  end
  return { areas = areas, points = #points, sources = sourceCount }
end

local function buildVendorAreas(itemId)
  local areas = {}
  local vendors = FP.Vendors and FP.Vendors.Nearest(itemId, MAX_VENDORS) or {}
  for _, entry in ipairs(vendors) do
    local pin = entry.pin
    areas[#areas + 1] = {
      kind = "vendor",
      mapId = pin.m,
      x = pin.x,
      y = pin.y,
      rx = 0.015,
      ry = 0.022,
      tx = pin.x,
      ty = pin.y,
      vendor = entry.npc,
      distance = entry.distance,
      label = entry.npc.name,
      status = entry.status,
      count = entry.count,
      limited = entry.limited,
    }
  end
  return areas
end

function Planner.FindAnywhere(itemId, radius, filter)
  local Data = FP.Data
  local Jobs = FP.Jobs
  local areas = buildVendorAreas(itemId)
  local vendorCount = #areas

  local dropAreas = {}
  for _, zone in ipairs(Data.GetZones()) do
    local top = Planner.Find(zone.id, itemId, radius, filter).areas[1]
    if top then
      local area = shallowCopyArea(top)
      area.kind = "drop"
      area.zoneName = zone.name
      area.label = string.format(area.chance < 0.1 and "%s %.1f%%" or "%s %.0f%%", zone.name, area.chance * 100)
      area.btn = string.format("D: %s ~%.0f/h", area.label, area.perHour)
      dropAreas[#dropAreas + 1] = area
    end
    Jobs.Yield()
  end

  table.sort(dropAreas, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end)
  for i = 1, math.min(#dropAreas, MAX_DROP_ZONES) do
    areas[#areas + 1] = dropAreas[i]
  end

  local gatherAreas = {}
  if FP.Gather then
    for _, mapId in ipairs(FP.Gather.Maps(itemId)) do
      local top = Planner.FindGather(mapId, itemId, radius, filter).areas[1]
      if top then
        top.zoneName = Data.ZoneName(mapId) or ("map " .. mapId)
        top.label = top.zoneName
        top.btn = string.format("G: %s ~%.0f/h", top.zoneName, top.perHour)
        gatherAreas[#gatherAreas + 1] = top
      end
      Jobs.Yield()
    end
  end

  table.sort(gatherAreas, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end)
  for i = 1, math.min(#gatherAreas, MAX_GATHER_ZONES) do
    areas[#areas + 1] = gatherAreas[i]
  end

  return {
    areas = areas,
    vendors = vendorCount,
    drops = math.min(#dropAreas, MAX_DROP_ZONES),
    gathers = math.min(#gatherAreas, MAX_GATHER_ZONES),
  }
end

function Planner.FindAnywhereAsync(itemId, radius, filter, onUpdate)
  local vendorOnly = buildVendorAreas(itemId)
  onUpdate({ areas = vendorOnly, vendors = #vendorOnly, drops = 0, gathers = 0, pending = true })
  local handle
  handle = FP.Jobs.Run(function()
    local result = Planner.FindAnywhere(itemId, radius, filter)
    if not handle.cancelled then onUpdate(result) end
  end, "Searching the whole world...")
  return handle
end

function Planner.FindInZone(mapId, itemId, radius, filter)
  local drops = Planner.Find(mapId, itemId, radius, filter)
  local gathers = Planner.FindGather(mapId, itemId, radius, filter)
  local areas = {}

  for i, top in ipairs(drops.areas) do
    local area = shallowCopyArea(top)
    area.kind = "drop"
    area.btn = string.format("Drop #%d ~%.0f/h", i, area.perHour)
    areas[#areas + 1] = area
  end
  for i, area in ipairs(gathers.areas) do
    area.btn = string.format("Gather #%d ~%.0f/h", i, area.perHour)
    areas[#areas + 1] = area
  end

  local vendorCount = 0
  for _, entry in ipairs(FP.Vendors and FP.Vendors.Nearest(itemId) or {}) do
    if entry.pin.m == mapId and vendorCount < 2 then
      vendorCount = vendorCount + 1
      local pin = entry.pin
      areas[#areas + 1] = {
        kind = "vendor",
        mapId = pin.m,
        x = pin.x,
        y = pin.y,
        rx = 0.015,
        ry = 0.022,
        tx = pin.x,
        ty = pin.y,
        vendor = entry.npc,
        distance = entry.distance,
        label = entry.npc.name,
        status = entry.status,
        count = entry.count,
        limited = entry.limited,
      }
    end
  end

  return { areas = areas, vendors = vendorCount, drops = #drops.areas, gathers = #gathers.areas }
end

function Planner.LevelRange(area)
  local topContrib = area.npcs[1] and area.npcs[1].contrib or 0
  local minLevel, maxLevel
  for _, npc in ipairs(area.npcs) do
    if npc.contrib >= topContrib * 0.25 then
      local lo, hi = npc.lmin or npc.level, npc.lmax or npc.level
      if lo then
        minLevel = minLevel and math.min(minLevel, lo) or lo
        maxLevel = maxLevel and math.max(maxLevel, hi) or hi
      end
    end
  end
  return minLevel, maxLevel
end

local suggestionCache = {}

function Planner.Suggest(itemId, radius)
  local cacheKey = itemId .. "#" .. (radius or "auto")
  if suggestionCache[cacheKey] ~= nil then
    return suggestionCache[cacheKey] or nil
  end

  local best
  for _, zone in ipairs(FP.Data.GetZones()) do
    local area = Planner.Find(zone.id, itemId, radius).areas[1]
    if area and (not best or area.perHour > best.area.perHour) then
      best = { zone = zone, area = area }
    end
    FP.Jobs.Yield()
  end

  if best then
    best.lo, best.hi = Planner.LevelRange(best.area)
  end
  suggestionCache[cacheKey] = best or false
  return best
end

function Planner.SuggestCached(itemId, radius)
  return suggestionCache[itemId .. "#" .. (radius or "auto")]
end

function Planner.SuggestAsync(itemId, radius, onDone)
  local handle
  handle = FP.Jobs.Run(function()
    Planner.Suggest(itemId, radius)
    if not handle.cancelled then onDone() end
  end, "Finding the best drop spot...")
  return handle
end

function Planner.ResetSuggestions()
  suggestionCache = {}
end

function Planner.LevelBand(mobLevel, playerLevel)
  if not mobLevel or not playerLevel then return nil end
  local diff = mobLevel - playerLevel
  if diff <= -3 then return "green" end
  if diff <= 0 then return "yellow" end
  if diff <= 3 then return "orange" end
  return "red"
end

function Planner.BandRange(band, playerLevel)
  if band == "green" then return 1, math.max(1, playerLevel - 3) end
  if band == "yellow" then return math.max(1, playerLevel - 2), playerLevel end
  if band == "orange" then return playerLevel + 1, playerLevel + 3 end
  return playerLevel + 4, playerLevel + 10
end

local BAND_RANK = { green = 1, yellow = 2, orange = 3, red = 4 }

function Planner.NpcBand(npc, playerLevel)
  local level = npc.level
  if not level and npc.lmin and npc.lmax then
    level = (npc.lmin + npc.lmax) / 2
  end
  return Planner.LevelBand(level, playerLevel)
end

function Planner.AreaBand(area, playerLevel)
  local topNpc = area.npcs and area.npcs[1]
  return topNpc and Planner.NpcBand(topNpc, playerLevel) or nil
end

local function compareByBandThenRate(playerLevel)
  return function(a, b)
    local rankA = BAND_RANK[Planner.AreaBand(a, playerLevel)] or 2.5
    local rankB = BAND_RANK[Planner.AreaBand(b, playerLevel)] or 2.5
    local isGreenA, isGreenB = (rankA == 1), (rankB == 1)
    if isGreenA ~= isGreenB then return isGreenA end
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end
end

function Planner.Danger(area, playerLevel)
  local warnings = {}
  if (area.eliteShare or 0) > 0 then
    warnings[#warnings + 1] = string.format("%.0f%% of the spawns are elites", area.eliteShare * 100)
  end
  local _, maxLevel = Planner.LevelRange(area)
  if playerLevel and maxLevel then
    if maxLevel >= playerLevel + 5 then
      warnings[#warnings + 1] = string.format("mobs up to level %d, much higher than you (%d)", maxLevel, playerLevel)
    elseif maxLevel >= playerLevel + 3 then
      warnings[#warnings + 1] = string.format("mobs up to level %d, tough at your level (%d)", maxLevel, playerLevel)
    end
  end
  return warnings
end

function Planner.Measured(itemId, mapId)
  local sessions = FP.DB.Get().sessions
  if not sessions then return nil end

  local totalSecs, totalTarget, sessionCount = 0, 0, 0
  for _, session in ipairs(sessions) do
    if session.itemId == itemId and session.mapId == mapId and (session.secs or 0) >= 300 then
      totalSecs = totalSecs + session.secs
      totalTarget = totalTarget + (session.target or 0)
      sessionCount = sessionCount + 1
    end
  end

  if sessionCount == 0 then return nil end
  return totalTarget * 3600 / totalSecs, sessionCount, totalSecs
end

-- ---------------------------------------------------------------------------
-- Multi-item farm list overlap planner
-- ---------------------------------------------------------------------------
function Planner.FindShoppingAreas(radius, filter)
  local Data = FP.Data
  radius = radius or Planner.TYPICAL_RADIUS
  local needs = FP.Plan and FP.Plan.Needs(true) or {}
  local activeList = FP.Plan and FP.Plan.ActiveList and FP.Plan.ActiveList()
  local objectives = activeList and activeList.objectives or {}
  if #needs == 0 and #objectives == 0 then
    return { areas = {}, items = 0 }
  end

  local candidates, vendorsByItem, farmable, boughtFrom = {}, {}, {}, {}
  for _, need in ipairs(needs) do
    local result = Planner.FindAnywhere(need.id, radius, filter)
    for _, area in ipairs(result.areas) do
      if area.kind == "vendor" and area.status ~= "out" then
        vendorsByItem[need.id] = area
        if not area.limited then boughtFrom[need.id] = area end
        break
      end
    end

    for _, area in ipairs(result.areas) do
      if area.kind ~= "vendor" and not boughtFrom[need.id] and (area.perHour or 0) > 0 then
        local candidate = shallowCopyArea(area)
        local sourceNames = {}
        for i = 1, math.min(#(area.npcs or {}), 3) do
          sourceNames[i] = area.npcs[i].name
        end
        candidate.needItem = {
          id = need.id, name = need.name, remaining = need.remaining, target = need.target, owned = need.owned,
        }
        candidate.matchedItems = { [need.id] = need.name }
        candidate.items = { {
          id = need.id,
          name = need.name,
          remaining = need.remaining,
          target = need.target,
          owned = need.owned,
          perHour = area.perHour,
          hours = need.remaining / area.perHour,
          chance = area.chance,
          kind = area.kind,
          sources = sourceNames,
        } }
        candidate.matchCount = 1
        candidate.quotaRate = candidate.perHour / math.max(1, need.remaining)
        candidates[#candidates + 1] = candidate
        farmable[need.id] = true
      end
    end
  end

  local merged = {}
  local mergeDistSq = (radius * 1.5) ^ 2
  for _, candidate in ipairs(candidates) do
    local joined = false
    for _, existing in ipairs(merged) do
      if existing.mapId == candidate.mapId and not existing.matchedItems[candidate.needItem.id] then
        local dx, dy = (existing.x - candidate.x) * ZONE_ASPECT_RATIO, existing.y - candidate.y
        if dx * dx + dy * dy <= mergeDistSq then
          existing.matchedItems[candidate.needItem.id] = candidate.needItem.name
          existing.matchCount = existing.matchCount + 1
          existing.quotaRate = existing.quotaRate + candidate.quotaRate
          existing.perHour = existing.perHour + candidate.perHour
          existing.items[#existing.items + 1] = candidate.items[1]

          local knownNpcs = {}
          existing.npcs = existing.npcs or {}
          for _, npc in ipairs(existing.npcs) do knownNpcs[npc.id] = true end
          for _, npc in ipairs(candidate.npcs or {}) do
            if not knownNpcs[npc.id] then
              existing.npcs[#existing.npcs + 1] = npc
            end
          end
          joined = true
          break
        end
      end
    end
    if not joined then
      merged[#merged + 1] = candidate
    end
  end

  table.sort(merged, function(a, b)
    if a.matchCount ~= b.matchCount then return a.matchCount > b.matchCount end
    if a.quotaRate ~= b.quotaRate then return a.quotaRate > b.quotaRate end
    return a.perHour > b.perHour
  end)

  local coveredItems, stops, usedAreas = {}, {}, {}
  while true do
    local bestArea, bestItems, bestCount, bestHours
    for _, area in ipairs(merged) do
      if not usedAreas[area] then
        local items, maxHours = {}, 0
        for _, item in ipairs(area.items) do
          if not coveredItems[item.id] then
            items[#items + 1] = item
            maxHours = math.max(maxHours, item.hours)
          end
        end
        if #items > 0 and (not bestArea or #items > bestCount or (#items == bestCount and maxHours < bestHours)) then
          bestArea, bestItems, bestCount, bestHours = area, items, #items, maxHours
        end
      end
    end
    if not bestArea then break end
    usedAreas[bestArea] = true
    for _, item in ipairs(bestItems) do coveredItems[item.id] = true end
    stops[#stops + 1] = { area = bestArea, items = bestItems, hours = bestHours }
  end

  local byVendorId, vendorStops = {}, {}
  for _, need in ipairs(needs) do
    local vendorArea = boughtFrom[need.id]
    if vendorArea then
      local stop = byVendorId[vendorArea.vendor.id]
      if not stop then
        stop = shallowCopyArea(vendorArea)
        stop.items, stop.shopping, stop.matchCount = {}, true, 0
        byVendorId[vendorArea.vendor.id] = stop
        vendorStops[#vendorStops + 1] = stop
      end
      stop.items[#stop.items + 1] = {
        id = need.id, name = need.name, remaining = need.remaining, target = need.target, owned = need.owned, buy = true,
      }
      stop.matchCount = stop.matchCount + 1
      stop.stopItems = stop.items
    end
  end

  local foldDistSq = (radius * 3) ^ 2
  for _, vendorStop in ipairs(vendorStops) do
    local hostStop, hostDistSq
    for _, stop in ipairs(stops) do
      if stop.area.mapId == vendorStop.mapId then
        local dx, dy = (stop.area.x - vendorStop.x) * ZONE_ASPECT_RATIO, stop.area.y - vendorStop.y
        local distSq = dx * dx + dy * dy
        if distSq <= foldDistSq and (not hostDistSq or distSq < hostDistSq) then
          hostStop, hostDistSq = stop, distSq
        end
      end
    end
    if hostStop then
      hostStop.area.buy = hostStop.area.buy or {}
      hostStop.area.buy[#hostStop.area.buy + 1] = vendorStop
    else
      stops[#stops + 1] = { area = vendorStop, items = vendorStop.items, hours = 0, vendor = true }
    end
  end

  local function getCoords(area)
    return area.mapId, area.tx or area.x, area.ty or area.y
  end

  local function distanceBetween(m1, x1, y1, area)
    if not m1 then return nil end
    local m2, x2, y2 = getCoords(area)
    local vendors = FP.Vendors
    local dist = vendors and vendors.Distance and vendors.Distance(m1, x1, y1, m2, x2, y2)
    if dist then return dist end
    if m1 == m2 then
      return math.sqrt(((x1 - x2) * ZONE_ASPECT_RATIO) ^ 2 + (y1 - y2) ^ 2) * 1000
    end
    return nil
  end

  local curMap, curX, curY
  if FP.Vendors and FP.Vendors.PlayerPosition then
    curMap, curX, curY = FP.Vendors.PlayerPosition()
  end

  local remainingStops, orderedStops = {}, {}
  for i, stop in ipairs(stops) do remainingStops[i] = stop end
  while #remainingStops > 0 do
    local bestIndex, bestDist
    for i, stop in ipairs(remainingStops) do
      local dist = distanceBetween(curMap, curX, curY, stop.area) or math.huge
      if not bestDist or dist < bestDist then
        bestIndex, bestDist = i, dist
      end
    end
    local chosen = table.remove(remainingStops, bestIndex)
    chosen.leg = bestDist ~= math.huge and bestDist or nil
    orderedStops[#orderedStops + 1] = chosen
    curMap, curX, curY = getCoords(chosen.area)
  end
  stops = orderedStops

  local orderedAreas, farmHours, travelHours = {}, 0, 0
  for i, stop in ipairs(stops) do
    stop.area.stop = i
    stop.area.stopItems = stop.items
    stop.area.stopHours = not stop.vendor and stop.hours or nil
    stop.area.leg = stop.leg
    farmHours = farmHours + stop.hours
    travelHours = travelHours + (stop.leg and (stop.leg / TRAVEL_YARDS_PER_SEC / 3600) or UNKNOWN_LEG_HOURS)
    orderedAreas[#orderedAreas + 1] = stop.area
  end

  for _, area in ipairs(merged) do
    if not usedAreas[area] then
      orderedAreas[#orderedAreas + 1] = area
    end
  end

  for _, area in ipairs(orderedAreas) do
    local zoneName = Data.ZoneName(area.mapId) or ("map " .. area.mapId)
    local prefix = area.stop and string.format("Stop %d: ", area.stop) or ""
    area.shopping = true
    if area.kind == "vendor" then
      area.label = string.format("%sBuy at %s (%s)", prefix, area.vendor.name, zoneName)
    elseif area.matchCount > 1 then
      area.label = string.format("%s%s (%d items)", prefix, zoneName, area.matchCount)
    else
      area.label = string.format("%s%s (%s)", prefix, zoneName, area.needItem.name)
    end
    area.btn = area.label
  end

  local noSource = {}
  for _, need in ipairs(needs) do
    if not farmable[need.id] and not boughtFrom[need.id] then
      noSource[#noSource + 1] = {
        id = need.id, name = need.name, remaining = need.remaining, vendor = vendorsByItem[need.id],
      }
    end
  end

  -- Helper to extract a clean NPC search term from quest objective text
  local function extractMobQuery(text)
    if not text or text == "" then return "" end
    local q = text:gsub(":%s*%d+/%d+.*$", "")
    q = q:match("^(.-)%s+slain") or q:match("^(.-)%s+killed") or q:match("^(.-)%s+defeated") or q
    q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return q
  end

  -- Collect all unfinished kill/event/object objectives and merge those that share a zone/area
  local rawKillClusters = {}
  local function resolveNpcName(c)
    if not c then return nil end
    if Data.GetNpcName and c.id then
      local n = Data.GetNpcName(c.id)
      if n and n ~= "" then return n end
    end
    return c.name
  end

  local function pickBestNpcMatch(query, candidates)
    if not candidates or #candidates == 0 then return nil end
    local qLower = query:lower()
    -- 1. Exact case-insensitive match via Data.GetNpcName
    for _, c in ipairs(candidates) do
      local cname = resolveNpcName(c)
      if cname and cname:lower() == qLower then
        return c
      end
    end
    -- 2. Substring match containing the full query via Data.GetNpcName
    for _, c in ipairs(candidates) do
      local cname = resolveNpcName(c)
      if cname and cname:lower():find(qLower, 1, true) then
        return c
      end
    end
    -- 3. Fallback to first candidate
    return candidates[1]
  end

  local function findNpcByGetNpcName(query)
    local qLower = query:lower()
    local exactMatch, subMatch
    -- Scan all spawns across known zones using Data.GetNpcName
    if Data.GetZones and Data.GetSpawns and Data.GetNpcName then
      local seen = {}
      for _, zone in ipairs(Data.GetZones()) do
        local spawns = Data.GetSpawns(zone.id)
        if spawns then
          for npcId in pairs(spawns) do
            if not seen[npcId] then
              seen[npcId] = true
              local npcName = Data.GetNpcName(npcId)
              if npcName and npcName ~= "" then
                local nLower = npcName:lower()
                if nLower == qLower then
                  exactMatch = { id = npcId, name = npcName }
                  break
                elseif not subMatch and nLower:find(qLower, 1, true) then
                  subMatch = { id = npcId, name = npcName }
                end
              end
            end
          end
        end
        if exactMatch then break end
      end
    end
    return exactMatch or subMatch
  end

  for _, obj in ipairs(objectives) do
    if (obj.kind == "monster" or obj.kind == "event" or obj.kind == "object") and not obj.finished then
      local mobName = extractMobQuery(obj.text)
      if mobName ~= "" then
        local match = findNpcByGetNpcName(mobName)
        if not match and Data.SearchNpcs then
          local matches = Data.SearchNpcs(mobName, 15)
          if (not matches or #matches == 0) and mobName:find("%s") then
            local shortName = mobName:match("(%S+%s+%S+)$")
            if shortName then
              local fallback = Data.SearchNpcs(shortName, 15)
              local firstWord = mobName:match("^(%S+)"):lower()
              local filtered = {}
              for _, c in ipairs(fallback or {}) do
                local cname = resolveNpcName(c)
                if cname and cname:lower():find(firstWord, 1, true) then
                  filtered[#filtered + 1] = c
                end
              end
              matches = #filtered > 0 and filtered or nil
            end
          end
          match = pickBestNpcMatch(mobName, matches)
        end
        if match and Data.GetNpc then
          local info = Data.GetNpc(match.id)
          if info and info.spots then
            local bestMapId, bestSpots
            for mapId, spots in pairs(info.spots) do
              if spots and #spots > 0 and (not bestSpots or #spots > #bestSpots) then
                bestMapId, bestSpots = mapId, spots
              end
            end
            if bestMapId and bestSpots then
              local points = {}
              for _, pt in ipairs(bestSpots) do
                points[#points + 1] = {
                  x = pt.x, y = pt.y, sx = pt.x * ZONE_ASPECT_RATIO, sy = pt.y,
                  w = 1, npc = match.id, alive = true,
                }
              end
              local npcInfo = {
                [match.id] = {
                  id = match.id,
                  name = info.name or mobName,
                  p = 1, hits = 0, kills = 0, basis = "database",
                  level = info.level, lmin = info.lmin, lmax = info.lmax,
                  ctype = info.ctype, caster = info.caster, ranged = info.ranged,
                  elite = info.elite,
                },
              }
              local clustered = clusterPoints(points, npcInfo, radius, bestMapId, false)
              local killArea = clustered[1]
              if killArea then
                rawKillClusters[#rawKillClusters + 1] = {
                  area = killArea,
                  mapId = bestMapId,
                  npcId = match.id,
                  info = info,
                  obj = obj,
                  mobName = info.name or mobName,
                  points = points,
                  npcInfo = npcInfo,
                }
              end
            end
          end
        end
      end
    end
  end

  -- Merge kill objectives in the same mapId whose cluster centers are within overlap radius (like vendor grouping)
  local mergedKillGroups = {}
  local killMergeDistSq = (radius * 2.0) ^ 2
  for _, entry in ipairs(rawKillClusters) do
    local joined = false
    for _, group in ipairs(mergedKillGroups) do
      if group.mapId == entry.mapId then
        local dx, dy = (group.x - entry.area.x) * ZONE_ASPECT_RATIO, group.y - entry.area.y
        if dx * dx + dy * dy <= killMergeDistSq then
          group.entries[#group.entries + 1] = entry
          -- Re-average center
          local count = #group.entries
          group.x = ((group.x * (count - 1)) + entry.area.x) / count
          group.y = ((group.y * (count - 1)) + entry.area.y) / count
          joined = true
          break
        end
      end
    end
    if not joined then
      mergedKillGroups[#mergedKillGroups + 1] = {
        mapId = entry.mapId,
        x = entry.area.x,
        y = entry.area.y,
        entries = { entry },
      }
    end
  end

  for _, group in ipairs(mergedKillGroups) do
    local allPoints, allNpcInfo, killItems, names = {}, {}, {}, {}
    for _, entry in ipairs(group.entries) do
      for _, pt in ipairs(entry.points) do allPoints[#allPoints + 1] = pt end
      for k, v in pairs(entry.npcInfo) do allNpcInfo[k] = v end
      names[#names + 1] = entry.mobName
      killItems[#killItems + 1] = {
        id = 0,
        name = entry.mobName,
        remaining = math.max(1, (entry.obj.req or 1) - (entry.obj.cur or 0)),
        target = entry.obj.req or 1,
        owned = entry.obj.cur or 0,
        perHour = entry.area.killsPerHour or entry.area.perHour or 0,
        hours = 0,
        kind = "kill",
        sources = { entry.mobName },
      }
    end

    local clustered = clusterPoints(allPoints, allNpcInfo, radius, group.mapId, false)
    local combinedArea = clustered[1] or group.entries[1].area
    if combinedArea then
      local zoneName = Data.ZoneName(group.mapId) or ("map " .. group.mapId)
      local stopNum = #stops + 1
      combinedArea.kind = "drop"
      combinedArea.shopping = true
      combinedArea.stop = stopNum
      combinedArea.zoneName = zoneName
      combinedArea.npc = group.entries[1].info
      combinedArea.items = killItems
      combinedArea.stopItems = killItems
      combinedArea.matchCount = #killItems
      if #killItems > 1 then
        combinedArea.label = string.format("Stop %d: %s (%d targets)", stopNum, zoneName, #killItems)
      else
        combinedArea.label = string.format("Stop %d: %s (%s)", stopNum, names[1], zoneName)
      end
      combinedArea.btn = combinedArea.label
      stops[#stops + 1] = { area = combinedArea, items = killItems, hours = 0 }
      orderedAreas[#orderedAreas + 1] = combinedArea
    end
  end

  return {
    areas = orderedAreas,
    items = #needs,
    shopping = true,
    needs = needs,
    listName = FP.Plan.ActiveList().name,
    stops = stops,
    totalHours = farmHours + travelHours,
    farmHours = farmHours,
    travelHours = travelHours,
    noSource = noSource,
  }
end

-- ---------------------------------------------------------------------------
-- Discovery Mode ("Best Gold/Hour" & "Best XP/Hour")
-- ---------------------------------------------------------------------------
local npcDropIndex
local function getNpcDropIndex()
  if npcDropIndex then return npcDropIndex end
  local index = {}
  if FP.DropData and FP.DropData.items then
    for itemId, rawList in pairs(FP.DropData.items) do
      for npcStr, rateStr in rawList:gmatch("(%d+)~(%d+)") do
        local npcId = tonumber(npcStr)
        local rate = tonumber(rateStr)
        if npcId and rate and rate > 0 then
          index[npcId] = index[npcId] or {}
          index[npcId][#index[npcId] + 1] = { itemId = itemId, p = math.min(rate / 10000, 1) }
        end
      end
    end
  end
  npcDropIndex = index
  return index
end

local function expectedCopperPerKill(npcId, mobLevel)
  local drops = getNpcDropIndex()[npcId]
  local total = 0
  if drops then
    for _, drop in ipairs(drops) do
      if drop.p >= 0.01 then
        local price = (FP.Plan and FP.Plan.Price(drop.itemId))
          or (FP.Session and FP.Session.SellPrice(drop.itemId))
          or 0
        total = total + drop.p * price
      end
    end
  end
  return total + (mobLevel or 1) * 2.5
end

local function xpPerKill(playerLevel, mobLevel)
  if not mobLevel or mobLevel <= 0 then return 0 end
  playerLevel = playerLevel or mobLevel
  local diff = mobLevel - playerLevel
  if diff < -7 then return 0 end
  local base = 45 + 5 * mobLevel
  local mult = 1.0
  if diff > 0 then
    mult = 1.0 + math.min(diff, 4) * 0.05
  elseif diff < 0 then
    mult = math.max(0.2, 1.0 + diff * 0.12)
  end
  return math.floor(base * mult)
end

-- Shared zone scanner used by both DiscoverGold and DiscoverXP.
local function discoverByWeight(playerLevel, radius, filter, zoneId, mode, weightFn, formatAreaFn)
  local Data = FP.Data
  local candidates = {}

  for _, zone in ipairs(Data.GetZones()) do
    local spawns = (not zoneId or zone.id == zoneId) and Data.GetSpawns(zone.id) or {}
    local npcInfo, points = {}, {}
    for _, npcId in ipairs(getSortedKeys(spawns)) do
      FP.Jobs.Yield()
      local mob = Data.GetMobInfo(npcId)
      if Data.PassesFilter(npcId, filter) and not mob.special then
        local weight = weightFn(npcId, mob)
        if weight and weight > 0 then
          npcInfo[npcId] = {
            name = Data.GetNpcName(npcId),
            p = weight,
            hits = 0,
            kills = 0,
            basis = "database",
            level = mob.level,
            lmin = mob.lmin,
            lmax = mob.lmax,
            ctype = mob.ctype,
            caster = mob.caster,
            ranged = mob.ranged,
            elite = mob.elite,
          }
          for _, pt in ipairs(spawns[npcId]) do
            points[#points + 1] = {
              x = pt.x, y = pt.y, sx = pt.x * ZONE_ASPECT_RATIO, sy = pt.y, w = weight, npc = npcId, alive = true,
            }
          end
        end
      end
    end

    if #points > 0 then
      local found = clusterPoints(points, npcInfo, radius, zone.id, false)
      local limit = zoneId and #found or math.min(#found, 1)
      for i = 1, limit do
        local top = found[i]
        if top.perHour > 0 then
          local area = shallowCopyArea(top)
          area.kind = "drop"
          area.zoneName = zone.name
          area.discoverMode = mode
          formatAreaFn(area, zone.name)
          candidates[#candidates + 1] = area
        end
      end
    end
  end

  table.sort(candidates, compareByBandThenRate(playerLevel))

  local output = {}
  for i = 1, math.min(#candidates, MAX_DROP_ZONES) do
    output[i] = candidates[i]
  end
  return { areas = output, vendors = 0, drops = #output, gathers = 0, mode = mode }
end

function Planner.DiscoverGold(playerLevel, radius, filter, zoneId)
  local level = playerLevel or (FP.Compat and FP.Compat.PlayerLevel())
  local minLevel = level and math.max(1, level - 8) or nil
  local maxLevel = level and (level + 2) or nil

  return discoverByWeight(level, radius, filter, zoneId, "gold",
    function(npcId, mob)
      local mobLevel = mob.level
      if minLevel and mobLevel and (mobLevel < minLevel or mobLevel > maxLevel) then
        return nil
      end
      return expectedCopperPerKill(npcId, mobLevel) / 10000
    end,
    function(area, zoneName)
      area.goldPerHour = area.perHour * 10000
      area.label = string.format("%s (~%.1fg/h)", zoneName, area.perHour)
      area.btn = string.format("Gold: %s ~%.1fg/h", zoneName, area.perHour)
    end
  )
end

function Planner.DiscoverXP(playerLevel, radius, filter, zoneId)
  local level = playerLevel or (FP.Compat and FP.Compat.PlayerLevel()) or 30
  local minLevel = math.max(1, level - 4)
  local maxLevel = level + 2

  return discoverByWeight(level, radius, filter, zoneId, "xp",
    function(_, mob)
      local mobLevel = mob.level
      if not mobLevel or mobLevel < minLevel or mobLevel > maxLevel then
        return nil
      end
      return xpPerKill(level, mobLevel)
    end,
    function(area, zoneName)
      area.xpPerHour = area.perHour
      area.label = string.format("%s (~%.0f xp/h)", zoneName, area.perHour)
      area.btn = string.format("XP: %s ~%.1fk/h", zoneName, area.perHour / 1000)
    end
  )
end
