-- Minimal fake world for tests: zones, mobs with spawn clusters/drops, and mocked map/player APIs.
local ROOT = ROOT

local zoneIdByName, zoneNameById, nextZoneId = {}, {}, 10
local function registerZone(name)
  if not zoneIdByName[name] then
    nextZoneId = nextZoneId + 1
    zoneIdByName[name] = nextZoneId
    zoneNameById[nextZoneId] = name
  end
end

local CORE_ZONES = {
  "Stormwind City", "Hillsbrad Foothills", "Arathi Highlands",
  "Westfall", "Ironforge", "Dun Morogh", "Darnassus", "Teldrassil",
}
for _, zoneName in ipairs(CORE_ZONES) do
  registerZone(zoneName)
end

local travelFile = assert(io.open(ROOT .. "/Travel/TravelData.lua"))
local travelText = travelFile:read("*a")
travelFile:close()
for zoneName in travelText:gmatch("\n%a+|%a|([^|]+)|") do
  registerZone(zoneName)
end
ZONE = zoneIdByName

local easternKingdoms = {}
local EK_LIST = "Stormwind City,Ironforge,Dun Morogh,Westfall,Redridge Mountains,Duskwood,Loch Modan,"
  .. "Wetlands,Hillsbrad Foothills,Arathi Highlands,The Hinterlands,Western Plaguelands,"
  .. "Burning Steppes,Blasted Lands,Eastern Plaguelands,Searing Gorge,Stranglethorn Vale,"
  .. "Badlands,Swamp of Sorrows,Silverpine Forest,Undercity,Tirisfal Glades,"
  .. "Alterac Mountains,Elwynn Forest,Riverglades"
for zoneName in EK_LIST:gmatch("[^,]+") do
  easternKingdoms[zoneName] = true
end

Enum = {
  UIMapType = { Zone = 3 },
  FlightPathState = { Unreachable = 2 },
}

local function makeVector2D(x, y)
  return { GetXY = function() return x, y end }
end
CreateVector2D = makeVector2D

local function getZoneOrigin(id)
  return ((id * 37) % 13) * 1500, ((id * 53) % 9) * 1200
end

local DEFAULT_MAP_LAYERS = { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } }
PLAYER = { map = zoneIdByName["Stormwind City"], x = 0.66, y = 0.62 }

C_Map = {
  GetMapInfo = function(id)
    return zoneNameById[id] and { name = zoneNameById[id], mapType = Enum.UIMapType.Zone } or nil
  end,
  GetBestMapForUnit = function() return PLAYER.map end,
  GetPlayerMapPosition = function() return makeVector2D(PLAYER.x, PLAYER.y) end,
  GetMapArtLayers = function(id) return zoneNameById[id] and DEFAULT_MAP_LAYERS or nil end,
  GetMapArtLayerTextures = function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } end,
  GetWorldPosFromMapPos = function(id, vector)
    if not zoneNameById[id] then return nil end
    local x, y = vector.GetXY()
    local originX, originY = getZoneOrigin(id)
    local continentId = easternKingdoms[zoneNameById[id]] and 0 or 1
    return continentId, makeVector2D(originX + x * 2400, originY + y * 1600)
  end,
}

local BASE36_DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function toBase36(value)
  if value == 0 then return "0" end
  local encoded = ""
  while value > 0 do
    local digit = value % 36
    encoded = BASE36_DIGITS:sub(digit + 1, digit + 1) .. encoded
    value = math.floor((value - digit) / 36)
  end
  return encoded
end

local function packItemIds(ids)
  table.sort(ids)
  local parts, prevId = {}, 0
  for _, id in ipairs(ids) do
    parts[#parts + 1] = toBase36(id - prevId)
    prevId = id
  end
  return table.concat(parts, ".")
end

local function packSpawnCoords(points)
  local parts = {}
  for _, point in ipairs(points) do
    parts[#parts + 1] = string.format("%04d%04d", point[1] * 10000, point[2] * 10000)
  end
  return table.concat(parts)
end

local function makeCluster(centerX, centerY, count, spread)
  local points = {}
  for i = 1, count do
    local angle = i * 2.399
    local radius = spread * math.sqrt(i / count)
    points[i] = { centerX + math.cos(angle) * radius, centerY + math.sin(angle) * radius * 1.3 }
  end
  return points
end

local npcs = {}
local function addMob(npcId, name, level, zoneName, points, itemIds)
  local mapId = zoneIdByName[zoneName]
  local areaId = mapId - 10
  npcs[npcId] = {
    name = name,
    class = "",
    level = level,
    area = areaId,
    areas = { areaId },
    spawns = { [mapId] = packSpawnCoords(points) },
    drop = packItemIds(itemIds),
  }
end

addMob(900001, "Hammerfall Peon", 33, "Arathi Highlands", makeCluster(0.73, 0.33, 27, 0.05), { 2589, 2592, 4306 })
addMob(900002, "Hammerfall Grunt", 34, "Arathi Highlands", makeCluster(0.72, 0.30, 12, 0.04), { 2589, 2592, 4306 })
addMob(900003, "Syndicate Footpad", 30, "Hillsbrad Foothills", makeCluster(0.45, 0.50, 20, 0.06), { 2589, 4306 })
addMob(900004, "Defias Bandit", 12, "Westfall", makeCluster(0.55, 0.45, 18, 0.06), { 2589, 2592 })

local rawWorldDb = { npcs = npcs, zones = {} }
for zoneName, mapId in pairs(zoneIdByName) do
  rawWorldDb.zones[mapId - 10] = { mapId, zoneName }
end

LootTooltipRetailUI = { Core = { CreateWorldDatabase = function() return rawWorldDb end } }
LootTooltipRetailItemMeta = {
  [2589] = { name = "Linen Cloth", quality = 1, sell = 55 },
  [2592] = { name = "Wool Cloth", quality = 1, sell = 138 },
  [4306] = { name = "Silk Cloth", quality = 1, sell = 450 },
}

-- Player mocks
UnitLevel = function() return 34 end
UnitFactionGroup = function() return "Alliance" end
UnitXP = function() return 0 end
UnitXPMax = function() return 1000 end
GetBindLocation = function() return "Ironforge" end
GetItemCount = function() return 1 end
GetItemCooldown = function() return 0, 0 end
KNOWN_SPELLS = { [3565] = true, [3562] = true } -- Darnassus and Ironforge teleports
IsSpellKnown = function(spellId) return KNOWN_SPELLS[spellId] == true end
IsIndoors = function() return false end
GetPlayerFacing = function() return 0 end
GetCVar = function() return "0" end
