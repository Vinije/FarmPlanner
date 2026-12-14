-- A tiny world for the tests: a few zones, mobs with spawn clusters and drops, and the map / player APIs.
-- It is what LootInsight provides in the game, reduced to what the tests need.
local ROOT = ROOT

-- zones: those the travel data mentions plus the farming ones
local zoneId, nameOf, nextId = {}, {}, 10
local function addZone(name)
  if not zoneId[name] then
    nextId = nextId + 1
    zoneId[name], nameOf[nextId] = nextId, name
  end
end
for _, z in ipairs({ "Stormwind City", "Hillsbrad Foothills", "Arathi Highlands", "Westfall", "Ironforge", "Dun Morogh", "Darnassus", "Teldrassil" }) do addZone(z) end
local f = assert(io.open(ROOT .. "/Travel/TravelData.lua"))
local travel = f:read("*a")
f:close()
for zone in travel:gmatch("\n%a+|%a|([^|]+)|") do addZone(zone) end
ZONE = zoneId

local eastern = {}
for z in ("Stormwind City,Ironforge,Dun Morogh,Westfall,Redridge Mountains,Duskwood,Loch Modan,Wetlands,Hillsbrad Foothills,Arathi Highlands,The Hinterlands,Western Plaguelands,Burning Steppes,Blasted Lands,Eastern Plaguelands,Searing Gorge,Stranglethorn Vale,Badlands,Swamp of Sorrows,Silverpine Forest,Undercity,Tirisfal Glades,Alterac Mountains,Elwynn Forest,Riverglades"):gmatch("[^,]+") do eastern[z] = true end

Enum = { UIMapType = { Zone = 3 }, FlightPathState = { Unreachable = 2 } }
local function vec(x, y) return { GetXY = function() return x, y end } end
CreateVector2D = vec

-- zones sit at fixed places on a grid so distances are stable
local function origin(id) return ((id * 37) % 13) * 1500, ((id * 53) % 9) * 1200 end
local layers = { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } }
PLAYER = { map = zoneId["Stormwind City"], x = 0.66, y = 0.62 }
C_Map = {
  GetMapInfo = function(id) return nameOf[id] and { name = nameOf[id], mapType = Enum.UIMapType.Zone } or nil end,
  GetBestMapForUnit = function() return PLAYER.map end,
  GetPlayerMapPosition = function() return vec(PLAYER.x, PLAYER.y) end,
  GetMapArtLayers = function(id) return nameOf[id] and layers or nil end,
  GetMapArtLayerTextures = function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } end,
  GetWorldPosFromMapPos = function(id, v)
    if not nameOf[id] then return nil end
    local x, y = v.GetXY()
    local ox, oy = origin(id)
    return eastern[nameOf[id]] and 0 or 1, vec(ox + x * 2400, oy + y * 1600)
  end,
}

-- LootInsight's world database, packed the way the addon expects
local function base36(n)
  if n == 0 then return "0" end
  local digits, s = "0123456789abcdefghijklmnopqrstuvwxyz", ""
  while n > 0 do
    local d = n % 36
    s = digits:sub(d + 1, d + 1) .. s
    n = math.floor((n - d) / 36)
  end
  return s
end
local function packItems(ids)
  table.sort(ids)
  local out, prev = {}, 0
  for _, id in ipairs(ids) do
    out[#out + 1] = base36(id - prev)
    prev = id
  end
  return table.concat(out, ".")
end
local function packSpawns(points)
  local out = {}
  for _, p in ipairs(points) do out[#out + 1] = string.format("%04d%04d", p[1] * 10000, p[2] * 10000) end
  return table.concat(out)
end
local function cluster(cx, cy, n, spread)
  local pts = {}
  for i = 1, n do
    local a = i * 2.399
    local r = spread * math.sqrt(i / n)
    pts[i] = { cx + math.cos(a) * r, cy + math.sin(a) * r * 1.3 }
  end
  return pts
end

local npcs = {}
local function mob(id, name, level, zone, points, items)
  npcs[id] = { name = name, class = "", level = level, area = zoneId[zone] - 10, areas = { zoneId[zone] - 10 },
    spawns = { [zoneId[zone]] = packSpawns(points) }, drop = packItems(items) }
end
mob(900001, "Hammerfall Peon", 33, "Arathi Highlands", cluster(0.73, 0.33, 27, 0.05), { 2589, 2592, 4306 })
mob(900002, "Hammerfall Grunt", 34, "Arathi Highlands", cluster(0.72, 0.30, 12, 0.04), { 2589, 2592, 4306 })
mob(900003, "Syndicate Footpad", 30, "Hillsbrad Foothills", cluster(0.45, 0.50, 20, 0.06), { 2589, 4306 })
mob(900004, "Defias Bandit", 12, "Westfall", cluster(0.55, 0.45, 18, 0.06), { 2589, 2592 })

local raw = { npcs = npcs, zones = {} }
for name, id in pairs(zoneId) do raw.zones[id - 10] = { id, name } end
LootTooltipRetailUI = { Core = { CreateWorldDatabase = function() return raw end } }
LootTooltipRetailItemMeta = {
  [2589] = { name = "Linen Cloth", quality = 1, sell = 55 },
  [2592] = { name = "Wool Cloth", quality = 1, sell = 138 },
  [4306] = { name = "Silk Cloth", quality = 1, sell = 450 },
}

-- the player
UnitLevel = function() return 34 end
UnitFactionGroup = function() return "Alliance" end
UnitXP = function() return 0 end
UnitXPMax = function() return 1000 end
GetBindLocation = function() return "Ironforge" end
GetItemCount = function() return 1 end
GetItemCooldown = function() return 0, 0 end
KNOWN_SPELLS = { [3565] = true, [3562] = true }   -- teleports to Darnassus and Ironforge
IsSpellKnown = function(id) return KNOWN_SPELLS[id] == true end
IsIndoors = function() return false end
GetPlayerFacing = function() return 0 end
GetCVar = function() return "0" end
