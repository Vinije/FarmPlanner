local ADDON, FP = ...

local Planner = {}
FP.Planner = Planner

-- World map zones are roughly 3:2, so distances are measured with x stretched by this factor.
local ASPECT = 1.5
-- Travel time of a farm list plan: an average of running and mounted speed, and a guess when the distance is unknown.
local TRAVEL_YARDS_PER_SEC, UNKNOWN_LEG_HOURS = 12, 3 / 60
local MAX_AREAS = 4
local MIN_ALT_SCORE = 0.3
local TRUSTED_KILLS = 5
local MAX_VENDORS = 3
local MAX_DROP_ZONES = 5
local MAX_GATHER_ZONES = 5

-- Efficiency model (estimates): how often a spawn comes back and how many kills or nodes one player
-- can realistically clear per hour, including running between spawns. Elites take much longer.
local RESPAWN = { drop = 120, gather = 300 }
local CLEAR_CAP = { drop = 150, gather = 60 }
local ELITE_CAP = 40
local ROUTE_POINTS = 14

-- The size of an area is not chosen by the player: cluster() works it out from how far apart the spawn points
-- are (autoRadius). A function can still be given a radius to force one; TYPICAL_RADIUS is only used where a
-- distance is needed before any spawn points are known (merging and folding the stops of a farm plan).
Planner.TYPICAL_RADIUS = 0.06
local MIN_RADIUS, MAX_RADIUS = 0.035, 0.10
local SHAPE_POINTS = 60

local function cellKey(cx, cy) return cx * 4096 + cy end

local function buildGrid(points, cell)
  local grid = {}
  for _, p in ipairs(points) do
    p.cx, p.cy = math.floor(p.sx / cell), math.floor(p.sy / cell)
    local k = cellKey(p.cx, p.cy)
    local bucket = grid[k]
    if not bucket then bucket = {}; grid[k] = bucket end
    bucket[#bucket + 1] = p
  end
  return grid
end

-- Calls fn(point) for every alive point within `r` (scaled units) of (sx, sy).
local function eachNear(grid, cell, sx, sy, r, fn)
  local cx, cy = math.floor(sx / cell), math.floor(sy / cell)
  local span = math.ceil(r / cell)
  local r2 = r * r
  for ix = cx - span, cx + span do
    for iy = cy - span, cy + span do
      local bucket = grid[cellKey(ix, iy)]
      if bucket then
        for i = 1, #bucket do
          local p = bucket[i]
          if p.alive then
            local dx, dy = p.sx - sx, p.sy - sy
            if dx * dx + dy * dy <= r2 then fn(p) end
          end
        end
      end
    end
  end
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

-- A walking loop through the spawns of an area: spawns are thinned out so no two stops are closer than
-- a quarter of the radius, then ordered nearest-neighbour starting at `start`. Returns { {x=, y=}, ... }.
local function buildRoute(members, start, radius)
  local kept, minD2 = {}, (radius / 4) ^ 2
  for _, p in ipairs(members) do
    local ok = true
    for _, k in ipairs(kept) do
      local dx, dy = p.sx - k.sx, p.sy - k.sy
      if dx * dx + dy * dy < minD2 then ok = false break end
    end
    if ok then kept[#kept + 1] = p end
  end
  if #kept > ROUTE_POINTS then
    table.sort(kept, function(a, b) return a.w > b.w end)
    for i = #kept, ROUTE_POINTS + 1, -1 do kept[i] = nil end
  end
  local route, cur = {}, start
  local left = {}
  for _, p in ipairs(kept) do if p ~= start then left[#left + 1] = p end end
  route[1] = { x = start.x, y = start.y }
  while #left > 0 do
    local bi, bd = 1, math.huge
    for i, p in ipairs(left) do
      local dx, dy = p.sx - cur.sx, p.sy - cur.sy
      local d = dx * dx + dy * dy
      if d < bd then bi, bd = i, d end
    end
    cur = table.remove(left, bi)
    route[#route + 1] = { x = cur.x, y = cur.y }
  end
  return route
end

-- The outline of an area on the map: a spot for each spawn point, thinned out, so the area has the shape of its
-- spawns instead of a circle. r is the radius of a spot (map-height fraction, like the radius of an area).
local function buildShape(members, radius)
  local r = math.max(radius * 0.35, 0.02)
  local kept, minD2 = {}, (r * 0.6) ^ 2
  for _, p in ipairs(members) do
    if #kept >= SHAPE_POINTS then break end
    local ok = true
    for _, k in ipairs(kept) do
      local dx, dy = (p.x - k.x) * ASPECT, p.y - k.y
      if dx * dx + dy * dy < minD2 then ok = false break end
    end
    if ok then kept[#kept + 1] = { x = p.x, y = p.y } end
  end
  return { r = r, pts = kept }
end

local function describeArea(grid, cell, cx, cy, radius, npcInfo, mapId, gather)
  local members, perNpc = {}, {}
  local score, elites = 0, 0
  eachNear(grid, cell, cx, cy, radius, function(p)
    members[#members + 1] = p
    score = score + p.w
    perNpc[p.npc] = (perNpc[p.npc] or 0) + 1
    if npcInfo[p.npc].elite then elites = elites + 1 end
  end)
  if #members == 0 then return nil end

  local npcs, trusted, hasDatabase = {}, false, false
  for npc, count in pairs(perNpc) do
    local info = npcInfo[npc]
    npcs[#npcs + 1] = {
      id = info.id or npc, name = info.name, p = info.p, hits = info.hits, kills = info.kills, basis = info.basis,
      level = info.level, lmin = info.lmin, lmax = info.lmax, ctype = info.ctype, caster = info.caster, ranged = info.ranged, elite = info.elite,
      count = count, contrib = count * info.p, label = info.label,
    }
    if info.kills >= TRUSTED_KILLS then trusted = true end
    if info.basis == "database" then hasDatabase = true end
  end
  table.sort(npcs, function(a, b)
    if a.contrib ~= b.contrib then return a.contrib > b.contrib end
    return a.id < b.id
  end)

  -- Navigate to an actual spawn near the centre rather than to the (possibly unwalkable) centroid.
  local target, best = members[1], math.huge
  for _, p in ipairs(members) do
    local dx, dy = p.sx - cx, p.sy - cy
    local d = dx * dx + dy * dy
    if d < best then target, best = p, d end
  end

  local kind = gather and "gather" or "drop"
  local eliteShare = elites / #members
  local cap = CLEAR_CAP[kind] * (1 - eliteShare) + ELITE_CAP * eliteShare
  local killsPerHour = math.min(#members * 3600 / RESPAWN[kind], cap)
  local chance = score / #members

  return {
    mapId = mapId,
    x = cx / ASPECT, y = cy,
    rx = radius / ASPECT, ry = radius,
    tx = target.x, ty = target.y,
    score = score,
    spawns = #members,
    chance = chance,
    killsPerHour = killsPerHour,
    perHour = killsPerHour * chance,
    -- spawns per 1% of the map's width x height, to compare how tightly packed areas are
    density = #members / (math.pi * (radius / ASPECT) * radius * 10000),
    eliteShare = eliteShare,
    route = buildRoute(members, target, radius),
    shape = buildShape(members, radius),
    npcs = npcs,
    trusted = trusted,
    hasDatabase = hasDatabase,
  }
end

-- Area radius from the spawn points: four times the typical distance from a point to its nearest neighbour, so a
-- tightly packed mob camp gets a small area and widely scattered spawns a big one (kept between MIN and MAX_RADIUS).
local function autoRadius(points)
  local n = #points
  if n < 2 then return MIN_RADIUS end
  local step = math.max(1, math.floor(n / 150))
  local nearest = {}
  for i = 1, n, step do
    local p, best = points[i], math.huge
    for j = 1, n do
      if j ~= i then
        local dx, dy = p.sx - points[j].sx, p.sy - points[j].sy
        local d = dx * dx + dy * dy
        if d > 0 and d < best then best = d end
      end
    end
    if best < math.huge then nearest[#nearest + 1] = math.sqrt(best) end
    FP.Jobs.Yield()
  end
  if #nearest == 0 then return MIN_RADIUS end
  table.sort(nearest)
  return math.min(MAX_RADIUS, math.max(MIN_RADIUS, nearest[math.ceil(#nearest / 2)] * 4))
end

-- Greedy search for up to MAX_AREAS non-overlapping circles holding the largest total weight of points.
local function cluster(points, npcInfo, radius, mapId, gather)
  radius = radius or autoRadius(points)
  local areas = {}
  local cell = radius
  local grid = buildGrid(points, cell)

  for n = 1, MAX_AREAS do
    local best, bestScore = nil, 0
    for _, p in ipairs(points) do
      if p.alive then
        local s = 0
        eachNear(grid, cell, p.sx, p.sy, radius, function(q) s = s + q.w end)
        if s > bestScore then best, bestScore = p, s end
      end
      FP.Jobs.Yield()
    end
    if not best then break end
    if n > 1 and bestScore < areas[1].score * MIN_ALT_SCORE then break end

    local cx, cy = best.sx, best.sy
    for _ = 1, 2 do
      local sw, sx, sy = 0, 0, 0
      eachNear(grid, cell, cx, cy, radius, function(q)
        sw = sw + q.w; sx = sx + q.sx * q.w; sy = sy + q.sy * q.w
      end)
      if sw > 0 then cx, cy = sx / sw, sy / sw end
    end

    local area = describeArea(grid, cell, cx, cy, radius, npcInfo, mapId, gather)
    if not area then break end
    areas[#areas + 1] = area

    eachNear(grid, cell, cx, cy, radius * 2, function(q) q.alive = false end)
  end
  -- best first: the estimated items per hour decides, not just the raw density
  table.sort(areas, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.score > b.score
  end)
  return areas
end

-- Finds up to MAX_AREAS non-overlapping circular areas where the most expected drops of
-- `itemId` are packed together (sum of per-kill chances of every spawn point in the circle).
local function findUncached(mapId, itemId, radius, filter)
  local Data = FP.Data
  local spawns = Data.GetSpawns(mapId)
  local npcInfo, points = {}, {}

  for _, npc in ipairs(sortedKeys(spawns)) do
    FP.Jobs.Yield()
    if Data.NpcDrops(npc, itemId) and Data.PassesFilter(npc, filter) then
      local p, hits, kills, basis = Data.GetRate(npc, itemId)
      local mob = Data.GetMobInfo(npc)
      npcInfo[npc] = {
        name = Data.GetNpcName(npc), p = p, hits = hits, kills = kills, basis = basis,
        level = mob.level, lmin = mob.lmin, lmax = mob.lmax, ctype = mob.ctype, caster = mob.caster, ranged = mob.ranged, elite = mob.elite,
      }
      for _, pt in ipairs(spawns[npc]) do
        points[#points + 1] = { x = pt.x, y = pt.y, sx = pt.x * ASPECT, sy = pt.y, w = p, npc = npc, alive = true }
      end
    end
  end

  local result = { areas = {}, points = #points, mobs = 0 }
  for _ in pairs(npcInfo) do result.mobs = result.mobs + 1 end
  if #points == 0 then return result end

  result.areas = cluster(points, npcInfo, radius, mapId)
  return result
end

local findCache, findVersion = {}, -1

-- Results are cached until the underlying data changes (the areas are shared: copy before changing them).
function Planner.Find(mapId, itemId, radius, filter)
  local Data = FP.Data
  if findVersion ~= Data.cacheVersion then findCache, findVersion = {}, Data.cacheVersion end
  local key = mapId .. "|" .. itemId .. "|" .. (radius or "auto") .. "|" .. Data.FilterKey(filter)
  local r = findCache[key]
  if not r then
    r = findUncached(mapId, itemId, radius, filter)
    findCache[key] = r
  end
  return r
end

-- Where to gather the item in one zone (herb and ore nodes, skinnable beasts). Mob filters do not apply
-- to nodes, so a type or style filter hides them; a level filter only affects skinned beasts.
function Planner.FindGather(mapId, itemId, radius, filter)
  local Data = FP.Data
  local result = { areas = {}, points = 0, sources = 0 }
  if not FP.Gather or (filter and (filter.type or filter.style)) then return result end

  local points, info = {}, {}
  for _, src in ipairs(FP.Gather.Sources(mapId, itemId)) do
    if src.kind == "skin" then
      local mob = Data.GetMobInfo(src.npc)
      if Data.PassesFilter(src.npc, filter and { minLevel = filter.minLevel, maxLevel = filter.maxLevel, noElite = filter.noElite, skipUnknown = filter.skipUnknown }) then
        info[src.key] = { name = src.name, p = src.w, hits = 0, kills = 0, level = mob.level, lmin = mob.lmin, lmax = mob.lmax,
          elite = mob.elite, label = "skin", id = src.npc, ctype = mob.ctype, caster = mob.caster, ranged = mob.ranged }
      end
    else
      info[src.key] = { name = src.name, p = src.w, hits = 0, kills = 0, label = src.kind }
    end
    if info[src.key] then
      for _, pt in ipairs(src.pins) do
        points[#points + 1] = { x = pt.x, y = pt.y, sx = pt.x * ASPECT, sy = pt.y, w = src.w, npc = src.key, alive = true }
      end
    end
  end
  result.points = #points
  for _ in pairs(info) do result.sources = result.sources + 1 end
  if #points == 0 then return result end

  result.areas = cluster(points, info, radius, mapId, true)
  for _, a in ipairs(result.areas) do a.kind = "gather" end
  return result
end

local function copyArea(a)
  local c = {}
  for k, v in pairs(a) do c[k] = v end
  return c
end

local function vendorAreas(itemId)
  local areas = {}
  local vendors = FP.Vendors and FP.Vendors.Nearest(itemId, MAX_VENDORS) or {}
  for _, r in ipairs(vendors) do
    local p = r.pin
    areas[#areas + 1] = {
      kind = "vendor", mapId = p.m, x = p.x, y = p.y, rx = 0.015, ry = 0.022, tx = p.x, ty = p.y,
      vendor = r.npc, distance = r.distance, label = r.npc.name, status = r.status, count = r.count, limited = r.limited,
    }
  end
  return areas
end

-- Everywhere the item can be had: the nearest vendors that sell it plus the best drop area and the best
-- gathering area of the strongest zones. Every entry is an area with its own mapId, kind and label.
-- Long loops yield, so run it through Planner.FindAnywhereAsync to keep the game responsive.
function Planner.FindAnywhere(itemId, radius, filter)
  local Data = FP.Data
  local J = FP.Jobs
  local areas = vendorAreas(itemId)
  local nVendors = #areas

  local drops = {}
  for _, z in ipairs(Data.GetZones()) do
    local top = Planner.Find(z.id, itemId, radius, filter).areas[1]
    if top then
      local a = copyArea(top)
      a.kind, a.zoneName = "drop", z.name
      a.label = string.format(a.chance < 0.1 and "%s %.1f%%" or "%s %.0f%%", z.name, a.chance * 100)
      a.btn = string.format("D: %s ~%.0f/h", a.label, a.perHour)
      drops[#drops + 1] = a
    end
    J.Yield()
  end
  table.sort(drops, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end)
  for i = 1, math.min(#drops, MAX_DROP_ZONES) do areas[#areas + 1] = drops[i] end

  local gather = {}
  if FP.Gather then
    for _, m in ipairs(FP.Gather.Maps(itemId)) do
      local a = Planner.FindGather(m, itemId, radius, filter).areas[1]
      if a then
        a.zoneName = Data.ZoneName(m) or ("map " .. m)
        a.label = a.zoneName
        a.btn = string.format("G: %s ~%.0f/h", a.zoneName, a.perHour)
        gather[#gather + 1] = a
      end
      J.Yield()
    end
  end
  table.sort(gather, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end)
  for i = 1, math.min(#gather, MAX_GATHER_ZONES) do areas[#areas + 1] = gather[i] end
  return { areas = areas, vendors = nVendors, drops = math.min(#drops, MAX_DROP_ZONES),
    gathers = math.min(#gather, MAX_GATHER_ZONES) }
end

-- Shows the vendors at once, then the full result when the time-sliced search is done.
-- Returns a handle; Jobs.Cancel(handle) drops a search that is no longer wanted.
function Planner.FindAnywhereAsync(itemId, radius, filter, onUpdate)
  local areas = vendorAreas(itemId)
  onUpdate({ areas = areas, vendors = #areas, drops = 0, gathers = 0, pending = true })
  local handle
  handle = FP.Jobs.Run(function()
    local res = Planner.FindAnywhere(itemId, radius, filter)
    if not handle.cancelled then onUpdate(res) end
  end, "Searching the whole world...")
  return handle
end

-- Everything for one zone: its best drop areas, gathering areas and the vendors that stand in it.
function Planner.FindInZone(mapId, itemId, radius, filter)
  local drops = Planner.Find(mapId, itemId, radius, filter)
  local gather = Planner.FindGather(mapId, itemId, radius, filter)
  local areas = {}
  for i, top in ipairs(drops.areas) do
    local a = copyArea(top)
    a.kind, a.btn = "drop", string.format("Drop #%d ~%.0f/h", i, a.perHour)
    areas[#areas + 1] = a
  end
  for i, a in ipairs(gather.areas) do
    a.btn = string.format("Gather #%d ~%.0f/h", i, a.perHour)
    areas[#areas + 1] = a
  end
  local nv = 0
  for _, r in ipairs(FP.Vendors and FP.Vendors.Nearest(itemId) or {}) do
    if r.pin.m == mapId and nv < 2 then
      nv = nv + 1
      local p = r.pin
      areas[#areas + 1] = {
        kind = "vendor", mapId = p.m, x = p.x, y = p.y, rx = 0.015, ry = 0.022, tx = p.x, ty = p.y,
        vendor = r.npc, distance = r.distance, label = r.npc.name, status = r.status, count = r.count, limited = r.limited,
      }
    end
  end
  return { areas = areas, vendors = nv, drops = #drops.areas, gathers = #gather.areas }
end

-- Level span of the mobs that make up most of an area's drops: lo, hi (nil when no levels are known).
function Planner.LevelRange(area)
  local top = area.npcs[1] and area.npcs[1].contrib or 0
  local lo, hi
  for _, n in ipairs(area.npcs) do
    if n.contrib >= top * 0.25 then
      local a, b = n.lmin or n.level, n.lmax or n.level
      if a then
        lo = lo and math.min(lo, a) or a
        hi = hi and math.max(hi, b) or b
      end
    end
  end
  return lo, hi
end

local suggestCache = {}

-- The zone with the best drop chance for the item, ignoring mob filters:
-- { zone, area, lo, hi } or nil when no mob with known spawns drops it.
function Planner.Suggest(itemId, radius)
  local Data = FP.Data
  local key = itemId .. "#" .. (radius or "auto")
  if suggestCache[key] ~= nil then return suggestCache[key] or nil end
  local best
  for _, z in ipairs(Data.GetZones()) do
    local a = Planner.Find(z.id, itemId, radius).areas[1]
    if a and (not best or a.perHour > best.area.perHour) then best = { zone = z, area = a } end
    FP.Jobs.Yield()
  end
  if best then best.lo, best.hi = Planner.LevelRange(best.area) end
  suggestCache[key] = best or false
  return best
end

-- The cached suggestion: a table, false (nothing found) or nil (not computed yet).
function Planner.SuggestCached(itemId, radius)
  return suggestCache[itemId .. "#" .. (radius or "auto")]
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
  suggestCache = {}
end

-- How dangerous a mob is for the player, as a colour band: green (3+ levels lower), yellow (2 lower to the same
-- level), orange (1 to 3 higher) and red (anything above). nil when a level is unknown.
function Planner.LevelBand(mobLevel, playerLevel)
  if not mobLevel or not playerLevel then return nil end
  local diff = mobLevel - playerLevel
  if diff <= -3 then return "green" end
  if diff <= 0 then return "yellow" end
  if diff <= 3 then return "orange" end
  return "red"
end

-- The mob level range (min, max) of a difficulty band for a player level; the inverse of LevelBand.
function Planner.BandRange(band, playerLevel)
  local p = playerLevel
  if band == "green" then return 1, math.max(1, p - 3) end
  if band == "yellow" then return math.max(1, p - 2), p end
  if band == "orange" then return p + 1, p + 3 end
  return p + 4, p + 10
end

local BAND_RANK = { green = 1, yellow = 2, orange = 3, red = 4 }

-- The band of a mob entry of an area (uses the middle of its level span).
function Planner.NpcBand(npc, playerLevel)
  local lv = npc.level
  if not lv and npc.lmin and npc.lmax then lv = (npc.lmin + npc.lmax) / 2 end
  return Planner.LevelBand(lv, playerLevel)
end

-- The band of the mob that makes up most of an area.
function Planner.AreaBand(area, playerLevel)
  local top = area.npcs and area.npcs[1]
  return top and Planner.NpcBand(top, playerLevel) or nil
end

-- Sort order for the best XP / gold rankings: green areas first, then by the rate.
local function byBandThenRate(playerLevel)
  return function(a, b)
    local ra = BAND_RANK[Planner.AreaBand(a, playerLevel)] or 2.5
    local rb = BAND_RANK[Planner.AreaBand(b, playerLevel)] or 2.5
    local ga, gb = ra == 1, rb == 1
    if ga ~= gb then return ga end
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    return a.mapId < b.mapId
  end
end

-- Warnings for an area as short strings; playerLevel may be nil.
function Planner.Danger(area, playerLevel)
  local out = {}
  if (area.eliteShare or 0) > 0 then
    out[#out + 1] = string.format("%.0f%% of the spawns are elites", area.eliteShare * 100)
  end
  local _, hi = Planner.LevelRange(area)
  if playerLevel and hi then
    if hi >= playerLevel + 5 then
      out[#out + 1] = string.format("mobs up to level %d, much higher than you (%d)", hi, playerLevel)
    elseif hi >= playerLevel + 3 then
      out[#out + 1] = string.format("mobs up to level %d, tough at your level (%d)", hi, playerLevel)
    end
  end
  return out
end

-- Items per hour you actually measured for this item on this map, from saved sessions of 5+ minutes:
-- perHour, sessions, seconds (nil when there is no usable session).
function Planner.Measured(itemId, mapId)
  local sessions = FP.DB.Get().sessions
  if not sessions then return nil end
  local secs, count, n = 0, 0, 0
  for _, s in ipairs(sessions) do
    if s.itemId == itemId and s.mapId == mapId and (s.secs or 0) >= 300 then
      secs, count, n = secs + s.secs, count + (s.target or 0), n + 1
    end
  end
  if n == 0 then return nil end
  return count * 3600 / secs, n, secs
end

-- ---------------------------------------------------------------------------
-- Step 3: Multi-item shopping list overlap scorer
-- ---------------------------------------------------------------------------
function Planner.FindShoppingAreas(radius, filter)
  local Data = FP.Data
  radius = radius or Planner.TYPICAL_RADIUS
  local needs = FP.Plan and FP.Plan.Needs(true) or {}
  if #needs == 0 then return { areas = {}, items = 0 } end

  local candidates, vendors, farmable, bought = {}, {}, {}, {}
  for _, need in ipairs(needs) do
    local res = Planner.FindAnywhere(need.id, radius, filter)
    -- the closest vendor that has it (vendors come nearest first, sold-out ones last): buying beats farming
    for _, a in ipairs(res.areas) do
      if a.kind == "vendor" and a.status ~= "out" then
        vendors[need.id] = a
        if not a.limited then bought[need.id] = a end
        break
      end
    end
    for _, a in ipairs(res.areas) do
      if a.kind ~= "vendor" and not bought[need.id] and (a.perHour or 0) > 0 then
        local c = copyArea(a)
        local sources = {}
        for i = 1, math.min(#(a.npcs or {}), 3) do sources[i] = a.npcs[i].name end
        c.needItem = { id = need.id, name = need.name, remaining = need.remaining, target = need.target, owned = need.owned }
        c.matchedItems = { [need.id] = need.name }
        c.items = { {
          id = need.id, name = need.name, remaining = need.remaining, target = need.target, owned = need.owned,
          perHour = a.perHour, hours = need.remaining / a.perHour, chance = a.chance, kind = a.kind, sources = sources,
        } }
        c.matchCount = 1
        c.quotaRate = c.perHour / math.max(1, need.remaining)
        candidates[#candidates + 1] = c
        farmable[need.id] = true
      end
    end
  end

  local merged = {}
  local mergeDist2 = (radius * 1.5) ^ 2
  for _, c in ipairs(candidates) do
    local joined = false
    for _, m in ipairs(merged) do
      if m.mapId == c.mapId and not m.matchedItems[c.needItem.id] then
        local dx, dy = (m.x - c.x) * ASPECT, m.y - c.y
        if dx * dx + dy * dy <= mergeDist2 then
          m.matchedItems[c.needItem.id] = c.needItem.name
          m.matchCount = m.matchCount + 1
          m.quotaRate = m.quotaRate + c.quotaRate
          m.perHour = m.perHour + c.perHour
          m.items[#m.items + 1] = c.items[1]
          local known = {}
          for _, n in ipairs(m.npcs or {}) do known[n.id] = true end
          m.npcs = m.npcs or {}
          for _, n in ipairs(c.npcs or {}) do
            if not known[n.id] then m.npcs[#m.npcs + 1] = n end
          end
          joined = true
          break
        end
      end
    end
    if not joined then
      merged[#merged + 1] = c
    end
  end

  table.sort(merged, function(a, b)
    if a.matchCount ~= b.matchCount then return a.matchCount > b.matchCount end
    if a.quotaRate ~= b.quotaRate then return a.quotaRate > b.quotaRate end
    return a.perHour > b.perHour
  end)

  -- Greedy plan: keep picking the stop that covers the most items still missing (ties: the quickest), so the
  -- list is finished in as few places as possible. The stops come first in the results, in the order to visit.
  local covered, stops, used = {}, {}, {}
  while true do
    local best, bestItems, bestCount, bestHours
    for _, m in ipairs(merged) do
      if not used[m] then
        local items, hours = {}, 0
        for _, it in ipairs(m.items) do
          if not covered[it.id] then
            items[#items + 1] = it
            hours = math.max(hours, it.hours)
          end
        end
        if #items > 0 and (not best or #items > bestCount or (#items == bestCount and hours < bestHours)) then
          best, bestItems, bestCount, bestHours = m, items, #items, hours
        end
      end
    end
    if not best then break end
    used[best] = true
    for _, it in ipairs(bestItems) do covered[it.id] = true end
    stops[#stops + 1] = { area = best, items = bestItems, hours = bestHours }
  end

  -- Items with a vendor are bought: one stop per vendor, folded into a farming stop on the same map when one is close.
  local byVendor, vendorStops = {}, {}
  for _, need in ipairs(needs) do
    local v = bought[need.id]
    if v then
      local s = byVendor[v.vendor.id]
      if not s then
        s = copyArea(v)
        s.items, s.shopping, s.matchCount = {}, true, 0
        byVendor[v.vendor.id] = s
        vendorStops[#vendorStops + 1] = s
      end
      s.items[#s.items + 1] = { id = need.id, name = need.name, remaining = need.remaining, target = need.target, owned = need.owned, buy = true }
      s.matchCount = s.matchCount + 1
      s.stopItems = s.items
    end
  end
  local foldDist2 = (radius * 3) ^ 2
  for _, vs in ipairs(vendorStops) do
    local host, hostD
    for _, s in ipairs(stops) do
      if s.area.mapId == vs.mapId then
        local dx, dy = (s.area.x - vs.x) * ASPECT, s.area.y - vs.y
        local d = dx * dx + dy * dy
        if d <= foldDist2 and (not hostD or d < hostD) then host, hostD = s, d end
      end
    end
    if host then
      host.area.buy = host.area.buy or {}
      host.area.buy[#host.area.buy + 1] = vs
    else
      stops[#stops + 1] = { area = vs, items = vs.items, hours = 0, vendor = true }
    end
  end

  -- Order the stops by distance: the nearest to you first, then always the nearest to the previous one.
  local function pos(a) return a.mapId, a.tx or a.x, a.ty or a.y end
  local function between(m1, x1, y1, a)
    if not m1 then return nil end
    local m2, x2, y2 = pos(a)
    local V = FP.Vendors
    local d = V and V.Distance and V.Distance(m1, x1, y1, m2, x2, y2)
    if d then return d end
    if m1 == m2 then return math.sqrt(((x1 - x2) * ASPECT) ^ 2 + (y1 - y2) ^ 2) * 1000 end
    return nil
  end
  local pm, px, py
  if FP.Vendors and FP.Vendors.PlayerPosition then pm, px, py = FP.Vendors.PlayerPosition() end
  local remaining, route = {}, {}
  for i, s in ipairs(stops) do remaining[i] = s end
  while #remaining > 0 do
    local bi, bd
    for i, s in ipairs(remaining) do
      local d = between(pm, px, py, s.area) or math.huge
      if not bd or d < bd then bi, bd = i, d end
    end
    local s = table.remove(remaining, bi)
    s.leg = bd ~= math.huge and bd or nil
    route[#route + 1] = s
    pm, px, py = pos(s.area)
  end
  stops = route

  local ordered, farmHours, travelHours = {}, 0, 0
  for i, s in ipairs(stops) do
    s.area.stop = i
    s.area.stopItems = s.items
    s.area.stopHours = not s.vendor and s.hours or nil
    s.area.leg = s.leg
    farmHours = farmHours + s.hours
    -- the leg is in yards; with no known distance (another continent, no path) a few minutes are assumed
    travelHours = travelHours + (s.leg and s.leg / TRAVEL_YARDS_PER_SEC / 3600 or UNKNOWN_LEG_HOURS)
    ordered[#ordered + 1] = s.area
  end
  local totalHours = farmHours + travelHours
  for _, m in ipairs(merged) do
    if not used[m] then ordered[#ordered + 1] = m end
  end

  for _, m in ipairs(ordered) do
    local zone = Data.ZoneName(m.mapId) or ("map " .. m.mapId)
    local tag = m.stop and string.format("Stop %d: ", m.stop) or ""
    m.shopping = true
    if m.kind == "vendor" then
      m.label = string.format("%sBuy at %s (%s)", tag, m.vendor.name, zone)
    elseif m.matchCount > 1 then
      m.label = string.format("%s%s (%d items)", tag, zone, m.matchCount)
    else
      m.label = string.format("%s%s (%s)", tag, zone, m.needItem.name)
    end
    m.btn = m.label
  end

  local noSource = {}
  for _, need in ipairs(needs) do
    if not farmable[need.id] and not bought[need.id] then
      noSource[#noSource + 1] = { id = need.id, name = need.name, remaining = need.remaining, vendor = vendors[need.id] }
    end
  end

  return {
    areas = ordered, items = #needs, shopping = true, needs = needs, listName = FP.Plan.ActiveList().name,
    stops = stops, totalHours = totalHours, farmHours = farmHours, travelHours = travelHours, noSource = noSource,
  }
end

-- ---------------------------------------------------------------------------
-- Step 4: Discovery Mode ("Best Gold/Hour" & "Best XP/Hour")
-- ---------------------------------------------------------------------------
local npcDropIndex
local function getNpcDropIndex()
  if npcDropIndex then return npcDropIndex end
  local idx = {}
  if FP.DropData and FP.DropData.items then
    for itemId, list in pairs(FP.DropData.items) do
      for npcStr, rateStr in list:gmatch("(%d+)~(%d+)") do
        local npc = tonumber(npcStr)
        local rate = tonumber(rateStr)
        if npc and rate and rate > 0 then
          idx[npc] = idx[npc] or {}
          idx[npc][#idx[npc] + 1] = { itemId = itemId, p = math.min(rate / 10000, 1) }
        end
      end
    end
  end
  npcDropIndex = idx
  return idx
end

-- Expected copper per kill for a mob: sum(dropChance * itemPrice) + coin baseline.
local function expectedCopperPerKill(npc, mobLevel)
  local idx = getNpcDropIndex()
  local drops = idx[npc]
  local total = 0
  if drops then
    for _, d in ipairs(drops) do
      -- very rare drops (fallback rates of unverified items) would swamp the value of an ordinary mob
      if d.p >= 0.01 then
        local price = (FP.Plan and FP.Plan.Price(d.itemId)) or (FP.Session and FP.Session.SellPrice(d.itemId)) or 0
        total = total + d.p * price
      end
    end
  end
  -- Base coin drop estimate by level when no specific drops dominate
  local lv = mobLevel or 1
  total = total + lv * 2.5
  return total
end

-- Discovers top farming areas across the world ranked by estimated Gold/Hour.
-- With zoneId only that zone is scanned and all its areas are listed instead of the best one of every zone.
function Planner.DiscoverGold(playerLevel, radius, filter, zoneId)
  local Data = FP.Data
  local lv = playerLevel or (FP.Compat and FP.Compat.PlayerLevel())
  local minLv = lv and math.max(1, lv - 8) or nil
  local maxLv = lv and (lv + 2) or nil

  local bestZones = {}
  for _, z in ipairs(Data.GetZones()) do
    local spawns = (not zoneId or z.id == zoneId) and Data.GetSpawns(z.id) or {}
    local npcInfo, points = {}, {}
    for _, npc in ipairs(sortedKeys(spawns)) do
      FP.Jobs.Yield()
      if Data.PassesFilter(npc, filter) and not Data.GetMobInfo(npc).special then
        local mob = Data.GetMobInfo(npc)
        local mlv = mob.level
        if not minLv or not mlv or (mlv >= minLv and mlv <= maxLv) then
          local ev = expectedCopperPerKill(npc, mlv)
          if ev > 0 then
            npcInfo[npc] = {
              name = Data.GetNpcName(npc), p = ev / 10000, hits = 0, kills = 0, basis = "database",
              level = mob.level, lmin = mob.lmin, lmax = mob.lmax, ctype = mob.ctype,
              caster = mob.caster, ranged = mob.ranged, elite = mob.elite,
            }
            for _, pt in ipairs(spawns[npc]) do
              points[#points + 1] = { x = pt.x, y = pt.y, sx = pt.x * ASPECT, sy = pt.y, w = ev / 10000, npc = npc, alive = true }
            end
          end
        end
      end
    end
    if #points > 0 then
      local found = cluster(points, npcInfo, radius, z.id)
      for i = 1, zoneId and #found or math.min(#found, 1) do
        local top = found[i]
        if top.perHour > 0 then
          local a = copyArea(top)
          a.kind, a.zoneName, a.discoverMode = "drop", z.name, "gold"
          a.goldPerHour = a.perHour * 10000
          a.label = string.format("%s (~%.1fg/h)", z.name, a.perHour)
          a.btn = string.format("Gold: %s ~%.1fg/h", z.name, a.perHour)
          bestZones[#bestZones + 1] = a
        end
      end
    end
  end

  table.sort(bestZones, byBandThenRate(lv))

  local out = {}
  for i = 1, math.min(#bestZones, MAX_DROP_ZONES) do out[i] = bestZones[i] end
  return { areas = out, vendors = 0, drops = #out, gathers = 0, mode = "gold" }
end

-- Classic/Forever base kill XP formula adjusted by level difference.
local function xpPerKill(playerLv, mobLv)
  if not mobLv or mobLv <= 0 then return 0 end
  playerLv = playerLv or mobLv
  local diff = mobLv - playerLv
  if diff < -7 then return 0 end
  local base = 45 + 5 * mobLv
  local mult = 1.0
  if diff > 0 then
    mult = 1.0 + math.min(diff, 4) * 0.05
  elseif diff < 0 then
    mult = math.max(0.2, 1.0 + diff * 0.12)
  end
  return math.floor(base * mult)
end

-- Discovers top grinding circuits across the world ranked by estimated XP/Hour.
function Planner.DiscoverXP(playerLevel, radius, filter, zoneId)
  local Data = FP.Data
  local lv = playerLevel or (FP.Compat and FP.Compat.PlayerLevel()) or 30
  local minLv = math.max(1, lv - 4)
  local maxLv = lv + 2

  local bestZones = {}
  for _, z in ipairs(Data.GetZones()) do
    local spawns = (not zoneId or z.id == zoneId) and Data.GetSpawns(z.id) or {}
    local npcInfo, points = {}, {}
    for _, npc in ipairs(sortedKeys(spawns)) do
      FP.Jobs.Yield()
      if Data.PassesFilter(npc, filter) and not Data.GetMobInfo(npc).special then
        local mob = Data.GetMobInfo(npc)
        local mlv = mob.level
        if mlv and mlv >= minLv and mlv <= maxLv then
          local xp = xpPerKill(lv, mlv)
          if xp > 0 then
            npcInfo[npc] = {
              name = Data.GetNpcName(npc), p = xp, hits = 0, kills = 0, basis = "database",
              level = mob.level, lmin = mob.lmin, lmax = mob.lmax, ctype = mob.ctype,
              caster = mob.caster, ranged = mob.ranged, elite = mob.elite,
            }
            for _, pt in ipairs(spawns[npc]) do
              points[#points + 1] = { x = pt.x, y = pt.y, sx = pt.x * ASPECT, sy = pt.y, w = xp, npc = npc, alive = true }
            end
          end
        end
      end
    end
    if #points > 0 then
      local found = cluster(points, npcInfo, radius, z.id)
      for i = 1, zoneId and #found or math.min(#found, 1) do
        local top = found[i]
        if top.perHour > 0 then
          local a = copyArea(top)
          a.kind, a.zoneName, a.discoverMode = "drop", z.name, "xp"
          a.xpPerHour = a.perHour
          a.label = string.format("%s (~%.0f xp/h)", z.name, a.perHour)
          a.btn = string.format("XP: %s ~%.1fk/h", z.name, a.perHour / 1000)
          bestZones[#bestZones + 1] = a
        end
      end
    end
  end

  table.sort(bestZones, byBandThenRate(lv))

  local out = {}
  for i = 1, math.min(#bestZones, MAX_DROP_ZONES) do out[i] = bestZones[i] end
  return { areas = out, vendors = 0, drops = #out, gathers = 0, mode = "xp" }
end