local ADDON, FP = ...

local Data = {}
FP.Data = Data

-- Observed rate is blended with a weak prior so mobs without kills still count a little
-- and a single lucky kill does not look like a 100% drop.
local PRIOR_KILLS = 3
local DB_PRIOR_KILLS = 10   -- a database chance counts like this many kills
local UNVERIFIED_RATE = 0.01
local WORLD_RATE = 0.001     -- a world drop (any mob of the right level may drop it) is rare per mob
local COMMON_RATE = 0.03     -- unless hundreds of mob kinds drop a white or grey item (cloth, junk)
local COMMON_KINDS = 150
local DEDUPE_GRID = 200

local function lookup(t, k)
  if type(t) ~= "table" then return nil end
  local v = t[k]
  if v == nil then v = t[tostring(k)] end
  return v
end

-- ---------------------------------------------------------------------------
-- World data. LootInsight 3 ships Wowhead Forever captures (spawns, drop lists, levels) in
-- LootTooltipRetailUI.Core.CreateWorldDatabase(). It is read directly, so it works even when the
-- "Forever database" option in LootInsight is off. Older LootInsight versions are still understood.
-- ---------------------------------------------------------------------------
local function decodeItems(packed)
  local items, item = {}, 0
  for token in (packed or ""):gmatch("[^.]+") do
    item = item + (tonumber(token, 36) or 0)
    items[item] = true
  end
  return items
end

local function buildWorldSeed(core)
  local ok, raw = pcall(core.CreateWorldDatabase)
  if not ok or type(raw) ~= "table" or type(raw.npcs) ~= "table" then return nil end
  local S = { npcMeta = {}, zoneMobs = {}, zoneNames = {}, spawnEncoded = {}, itemMeta = {}, rows = raw.npcs, itemSets = {} }
  for _, zone in pairs(raw.zones) do
    S.zoneNames[zone[1]] = zone[2]
    S.zoneMobs[zone[1]] = S.zoneMobs[zone[1]] or {}
  end
  for npc, row in pairs(raw.npcs) do
    local home = raw.zones[row.area]
    local level = tonumber(row.level) or tonumber(tostring(row.level or ""):match("^%d+"))
    S.npcMeta[npc] = { name = row.name, class = row.class, level = level }
    for _, area in ipairs(row.areas or { row.area }) do
      local z = raw.zones[area]
      if z then S.zoneMobs[z[1]][npc] = true end
    end
    if type(row.spawns) == "string" and row.spawns ~= "" and home then
      S.spawnEncoded[npc] = { [home[1]] = row.spawns }
    elseif type(row.spawns) == "table" then
      S.spawnEncoded[npc] = row.spawns
    end
  end
  function S.GetNpcItems(npc)
    local set = S.itemSets[npc]
    if set then return set end
    local row = S.rows[npc]
    if not row then return nil end
    set = decodeItems(row.drop)
    S.itemSets[npc] = set
    return set
  end
  return S
end

local seedCache
local function seed()
  if seedCache ~= nil then return seedCache or nil end
  local ui = _G.LootTooltipRetailUI
  local core = ui and ui.Core
  if not core then return nil end   -- LootInsight is not loaded (yet): ask again later
  if type(core.CreateWorldDatabase) == "function" then
    seedCache = buildWorldSeed(core)
  end
  if not seedCache and type(core.GetVisibleSeed) == "function" then
    local ok, s = pcall(core.GetVisibleSeed)
    seedCache = ok and s or nil
  end
  if not seedCache then seedCache = core.Seed end
  if not seedCache then seedCache = false end
  return seedCache or nil
end

local staticIndex
local function getStatic()
  if staticIndex ~= nil then return staticIndex or nil end
  if not FP.SpawnData then
    staticIndex = false
    return nil
  end
  -- World/Vendors.lua loads after World/Data.lua in .toc; wait until DecodeSpots is available
  if not (FP.Vendors and FP.Vendors.DecodeSpots) then
    return nil
  end

  local idx = {
    npcNames = {},
    npcSpots = {},   -- [npcId] = { [mapId] = { {x=, y=}, ... } }
    zoneMobs = {},   -- [mapId] = { [npcId] = true }
    npcItems = {},   -- [npcId] = { [itemId] = true }
  }

  for npc, raw in pairs(FP.SpawnData) do
    local name, spots = raw:match("^([^|]*)|(.*)$")
    idx.npcNames[npc] = name
    local pins = FP.Vendors.DecodeSpots(spots or "")
    if #pins > 0 then
      local byMap = {}
      for _, p in ipairs(pins) do
        byMap[p.m] = byMap[p.m] or {}
        byMap[p.m][#byMap[p.m] + 1] = { x = p.x, y = p.y }
        idx.zoneMobs[p.m] = idx.zoneMobs[p.m] or {}
        idx.zoneMobs[p.m][npc] = true
      end
      idx.npcSpots[npc] = byMap
    end
  end

  if FP.DropData and FP.DropData.items then
    for itemId, list in pairs(FP.DropData.items) do
      for npcStr in list:gmatch("(%d+)~") do
        local npc = tonumber(npcStr)
        if npc and idx.npcSpots[npc] then
          idx.npcItems[npc] = idx.npcItems[npc] or {}
          idx.npcItems[npc][itemId] = true
        end
      end
    end
  end

  if FP.Evidence then
    for npc, raw in pairs(FP.Evidence) do
      if idx.npcSpots[npc] then
        local _, items = raw:match("^(%d+)|(.*)$")
        for itemStr in (items or ""):gmatch("(%d+)%.%d+") do
          idx.npcItems[npc] = idx.npcItems[npc] or {}
          idx.npcItems[npc][tonumber(itemStr)] = true
        end
      end
    end
  end

  staticIndex = idx
  return idx
end

-- Builds the world data now (it takes a moment, so the login warm-up does it).
function Data.Warm()
  return seed() ~= nil or getStatic() ~= nil
end

function Data.IsAvailable()
  return seed() ~= nil or getStatic() ~= nil
end

local spawnCache, itemCache, mobCache = {}, {}, {}

Data.cacheVersion = 0
local allCache

function Data.ResetCache()
  seedCache, staticIndex, allCache = nil, nil, nil
  spawnCache, itemCache, mobCache = {}, {}, {}
  Data.cacheVersion = Data.cacheVersion + 1
end

-- ---------------------------------------------------------------------------
-- Mob traits. LootInsight only knows level/elite for mobs you have met, and nobody ships
-- creature type or caster info, so those come from (1) what FarmPlanner saw on your target /
-- mouseover and (2) name keywords as a fallback.
-- ---------------------------------------------------------------------------
Data.TYPES = { "Humanoid", "Beast", "Undead", "Demon", "Elemental", "Dragonkin", "Giant", "Mechanical" }

-- Checked in order; first match wins.
local TYPE_WORDS = {
  { "Undead", { "skeleton", "skeletal", "zombie", "ghoul", "ghost", "wraith", "spectre", "specter", "banshee", "lich", "scourge", "undead", "bonewalker", "revenant", "flesh eater", "plague", "risen", "mummy", "abomination", "geist" } },
  { "Demon", { "imp", "felhound", "voidwalker", "succubus", "satyr", "infernal", "doomguard", "felguard", "demon", "hellcaller", "shadowstalker", "lasher" } },
  { "Elemental", { "elemental", "wisp", "spirit", "totem", "ooze", "slime", "jelly" } },
  { "Mechanical", { "robot", "mechanical", "shredder", "mech", "gnomish", "automaton", "sentry bot", "harvest golem", "harvest reaper" } },
  { "Giant", { "ogre", "giant", "ettin" } },
  { "Dragonkin", { "dragon", "whelp", "drake", "wyrm" } },
  { "Beast", { "wolf", "boar", "bear", "spider", "raptor", "cat", "panther", "tiger", "lion", "crab", "turtle", "hawk", "bat", "scorpid", "snake", "viper", "gorilla", "owl", "stag", "deer", "rat", "crocolisk", "coyote", "jackal", "hyena", "vulture", "strider", "harpy", "mongrel", "worg", "fox", "sheep", "chicken", "rabbit", "squirrel", "snapjaw", "tallstrider", "kodo", "boar", "crawler", "lizard", "basilisk", "wasp", "bee", "beetle", "scarab", "lynx", "shark", "fish", "eel", "toad", "frog", "gazelle", "elk", "yeti", "ape", "monkey", "silithid", "carrion", "cobra", "ravager", "devilsaur", "pterrordax", "oxen", "thresher", "moth", "mastiff", "dog", "hound", "razormaw" } },
  { "Humanoid", { "defias", "riverpaw", "gnoll", "kobold", "murloc", "bandit", "brigand", "thug", "mage", "pillager", "looter", "smuggler", "trapper", "digger", "miner", "geomancer", "tunneler", "shaman", "warlock", "priest", "troll", "centaur", "naga", "quilboar", "razorfen", "dark iron", "scarlet", "syndicate", "witherbark", "venture co", "bloodscalp", "stonard", "guard", "footpad", "cutpurse", "thief", "enforcer", "wizard", "mystic", "seer", "hunter", "warrior", "scout", "outrunner", "overseer", "taskmaster", "lookout", "watchman", "cultist", "acolyte", "necromancer", "conjurer", "invoker", "enchanter", "enchantress", "witch", "summoner", "sorcerer", "magus", "druid", "archer", "marksman", "sniper", "gunner", "rifleman", "bowman", "mercenary", "assassin", "night blade", "night runner", "sentinel", "raider", "pirate", "cutthroat", "outlaw", "worker", "peon", "foreman", "dockworker", "ruffian", "bruiser", "goblin", "tauren", "dwarf", "gnome", "elf", "human", "orc", "gnash", "harpoon", "vagrant", "farmer", "villager", "forsaken", "grunt", "knight", "monk", "paladin", "crusader", "zealot", "inquisitor", "chaplain", "fanatic", "defender", "chieftain", "warden", "battlemaster", "headhunter", "witchdoctor", "witch doctor", "mystic", "prophet", "stormcaller", "windcaller" } },
}

local CASTER_WORDS = { "mage", "wizard", "warlock", "shaman", "priest", "mystic", "seer", "geomancer", "necromancer", "acolyte", "cultist", "conjurer", "invoker", "enchanter", "enchantress", "witch", "summoner", "sorcerer", "oracle", "magus", "druid", "theurgist", "shadowmage", "stormcaller", "windcaller", "prophet", "chaplain", "inquisitor", "hellcaller", "elemental", "spellbinder", "sage", "illusionist", "pyromancer", "cryomancer", "voidcaller" }
local RANGED_WORDS = { "archer", "marksman", "sniper", "hunter", "crossbow", "gunner", "rifleman", "bowman", "spitter", "spitting", "ranger", "slinger", "thrower", "axe thrower", "spearman" }

local function hasWord(name, words)
  local padded = " " .. name:gsub("[^%a]", " ") .. " "
  for _, w in ipairs(words) do
    if padded:find(" " .. w .. " ", 1, true) or padded:find(" " .. w .. "s ", 1, true)
        or padded:find(" " .. w .. "es ", 1, true) then
      return true
    end
  end
  return false
end

local function guessType(name)
  for _, group in ipairs(TYPE_WORDS) do
    if hasWord(name, group[2]) then return group[1] end
  end
  return nil
end

function Data.GetMobInfo(npc)
  local cached = mobCache[npc]
  if cached then return cached end

  local lname = Data.GetNpcName(npc):lower()
  local meta = lookup(_G.LootTooltipRetailNpcMeta, npc)
  local mine = lookup(FP.DB.Get().npc, npc)

  local level = tonumber(mine and mine.level) or tonumber(type(meta) == "table" and meta.level) or nil
  if level and level <= 0 then level = nil end
  local class = (mine and mine.class) or (type(meta) == "table" and meta.class) or nil
  local S = seed()
  local sm = S and S.npcMeta and S.npcMeta[npc]
  if sm then
    level = level or tonumber(sm.level)
    if level and level <= 0 then level = nil end
    class = class or sm.class
  end

  -- Forever Item Finder's level ranges cover mobs nobody has recorded yet.
  local lmin, lmax, elite = level, level, class == "elite" or class == "rareelite" or class == "worldboss" or class == "boss"
  -- bosses and rares are not something to grind: the best gold / XP rankings leave them out
  local special = class == "rareelite" or class == "worldboss" or class == "boss" or class == "rare"
  local ranges = FP.MobLevels
  local rec = ranges and ranges[npc]
  if rec then
    local a, b, rank = rec:match("^(%d+)%-?(%d*)|(%d+)$")
    a, b, rank = tonumber(a), tonumber(b), tonumber(rank)
    if a then
      if not level then lmin, lmax = a, b or a end
      if not class and rank and rank >= 1 and rank <= 3 then elite = true end
      if not class and rank and rank >= 2 then special = true end
    end
  end
  if lmin and not level then level = math.floor((lmin + lmax) / 2) end

  local info = {
    level = level, lmin = lmin, lmax = lmax,
    elite = elite, special = special,
    ctype = (mine and mine.ctype) or guessType(lname),
    caster = (mine and mine.caster) or hasWord(lname, CASTER_WORDS),
    ranged = hasWord(lname, RANGED_WORDS),
  }
  mobCache[npc] = info
  return info
end

-- filter = { minLevel, maxLevel, noElite, skipUnknown, type, style = "NOCASTER" | "MELEE" }
function Data.PassesFilter(npc, f)
  if not f then return true end
  local i = Data.GetMobInfo(npc)
  if i.lmin then
    -- a mob whose level is a range passes when any part of it fits
    if f.minLevel and i.lmax < f.minLevel then return false end
    if f.maxLevel and i.lmin > f.maxLevel then return false end
  elseif f.skipUnknown then
    return false
  end
  if f.noElite and i.elite then return false end
  if f.type and f.type ~= i.ctype then return false end
  if f.style == "NOCASTER" and i.caster then return false end
  if f.style == "MELEE" and (i.caster or i.ranged) then return false end
  return true
end

function Data.FilterKey(f)
  if not f then return "" end
  if not (f.minLevel or f.maxLevel or f.noElite or f.skipUnknown or f.type or f.style) then return "" end
  return table.concat({ f.minLevel or "", f.maxLevel or "", f.noElite and 1 or 0, f.skipUnknown and 1 or 0, f.type or "", f.style or "" }, "|")
end

-- Remembers what the game tells us about a mob (type, level, classification) for next time.
function Data.Record(unit)
  if not UnitExists or not UnitExists(unit) or UnitIsPlayer(unit) then return end
  local guid = UnitGUID(unit)
  if not guid or (issecretvalue and issecretvalue(guid)) then return end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return end
  id = tonumber(id)
  if not id then return end

  local level = UnitLevel(unit)
  local ctype = UnitCreatureType(unit)
  local class = UnitClassification(unit)
  if (issecretvalue and (issecretvalue(level) or issecretvalue(ctype) or issecretvalue(class))) then return end

  local db = FP.DB.Get()
  local rec = db.npc[id] or {}
  db.npc[id] = rec
  if type(level) == "number" and level > 0 then rec.level = level end
  if type(ctype) == "string" and ctype ~= "" then rec.ctype = ctype end
  if type(class) == "string" then rec.class = class end
  if ctype == "Humanoid" then
    local ok, mana = pcall(UnitPowerMax, unit, 0)
    if ok and type(mana) == "number" and not (issecretvalue and issecretvalue(mana)) then
      rec.caster = mana > 0
    end
  end
  mobCache[id] = nil
  itemCache = {}
  Data.cacheVersion = Data.cacheVersion + 1
end

local function decodeReference(packed, add)
  for i = 1, #packed - 7, 8 do
    local x = tonumber(packed:sub(i, i + 3))
    local y = tonumber(packed:sub(i + 4, i + 7))
    if x and y then add(x / 10000, y / 10000) end
  end
end

-- Returns { [npcId] = { {x=, y=}, ... } } for every mob that has known spawn points on the map.
function Data.GetSpawns(mapId)
  if spawnCache[mapId] then return spawnCache[mapId] end
  local S = seed()
  local ST = getStatic()
  local result = {}
  if not S and not ST then return result end

  local npcs = {}
  if ST and ST.zoneMobs[mapId] then
    for npc in pairs(ST.zoneMobs[mapId]) do npcs[npc] = true end
  end
  if S and S.zoneMobs and S.zoneMobs[mapId] then
    for npc in pairs(S.zoneMobs[mapId]) do npcs[npc] = true end
  end
  local own = _G.LootTooltipRetailSpawns
  if type(own) == "table" then
    for npc, maps in pairs(own) do
      if type(maps) == "table" and lookup(maps, mapId) then npcs[tonumber(npc) or npc] = true end
    end
  end

  for npc in pairs(npcs) do
    local pts, seen = {}, {}
    local function add(x, y)
      if type(x) ~= "number" or type(y) ~= "number" or x <= 0 or y <= 0 or x >= 1 or y >= 1 then return end
      local key = math.floor(x * DEDUPE_GRID) * 1000 + math.floor(y * DEDUPE_GRID)
      if seen[key] then return end
      seen[key] = true
      pts[#pts + 1] = { x = x, y = y }
    end

    local stPts = ST and ST.npcSpots[npc] and ST.npcSpots[npc][mapId]
    if stPts then
      for _, p in ipairs(stPts) do add(p.x, p.y) end
    end

    local enc = S and S.spawnEncoded and S.spawnEncoded[npc]
    local packed = enc and enc[mapId]
    if type(packed) == "string" then decodeReference(packed, add) end

    local mine = type(own) == "table" and lookup(own, npc)
    local minePts = mine and lookup(mine, mapId)
    if type(minePts) == "table" then
      for _, p in ipairs(minePts) do add(tonumber(p.x), tonumber(p.y)) end
    end

    if #pts > 0 then result[npc] = pts end
  end

  spawnCache[mapId] = result
  return result
end

function Data.GetNpcName(npc)
  local meta = lookup(_G.LootTooltipRetailNpcMeta, npc)
  if type(meta) == "table" and meta.name then return meta.name end
  local S = seed()
  local sm = S and S.npcMeta and S.npcMeta[npc]
  if sm and sm.name then return sm.name end
  local ST = getStatic()
  if ST and ST.npcNames[npc] then return ST.npcNames[npc] end
  return "NPC " .. tostring(npc)
end

-- Evidence shipped with the addon (Data\Evidence.lua): kills and drops recorded by players, added to your own.
local evidenceCache = {}
local function shipped(npc)
  local c = evidenceCache[npc]
  if c then return c end
  c = { kills = 0, hits = {} }
  local raw = FP.Evidence and FP.Evidence[npc]
  if raw then
    local k, items = raw:match("^(%d+)|(.*)$")
    c.kills = tonumber(k) or 0
    for item, h in (items or ""):gmatch("(%d+)%.(%d+)") do c.hits[tonumber(item)] = tonumber(h) end
  end
  evidenceCache[npc] = c
  return c
end

-- Cloth level brackets for world-drop fallback when LootInsight is disabled
local CLOTH_BANDS = {
  [2589] = { 1, 20 },   -- Linen Cloth
  [2592] = { 14, 32 },  -- Wool Cloth
  [4306] = { 26, 44 },  -- Silk Cloth
  [4338] = { 38, 54 },  -- Mageweave Cloth
  [14047] = { 48, 63 }, -- Runecloth
}

local function staticWorldDrop(npc, itemId)
  local band = CLOTH_BANDS[itemId]
  if not band then return false end
  local mob = Data.GetMobInfo(npc)
  if mob.ctype ~= "Humanoid" and mob.ctype ~= "Undead" then return false end
  local lv = mob.level
  return lv ~= nil and lv >= band[1] and lv <= band[2]
end

function Data.NpcDrops(npc, itemId)
  if shipped(npc).hits[itemId] then return true end
  local ST = getStatic()
  if ST then
    if ST.npcItems[npc] and ST.npcItems[npc][itemId] then return true end
    if ST.npcSpots[npc] and staticWorldDrop(npc, itemId) then return true end
  end
  local S = seed()
  if S and S.GetNpcItems then
    local set = S.GetNpcItems(npc)
    if set and set[itemId] then return true end
  end
  local obs = lookup(_G.LootTooltipRetailObservedLoot, npc)
  return obs ~= nil and lookup(obs, itemId) ~= nil
end

-- Per-kill chance that the mob drops the item, plus the raw evidence (hits / kills).
function Data.GetRate(npc, itemId)
  local kills = tonumber(lookup(_G.LootTooltipRetailNpcKills, npc)) or 0
  local hits
  local per = lookup(_G.LootTooltipRetailNpcItemKills, npc)
  if per then hits = tonumber(lookup(per, itemId)) end
  if not hits then
    local obs = lookup(_G.LootTooltipRetailObservedLoot, npc)
    hits = obs and tonumber(lookup(obs, itemId)) or 0
  end
  local ev = shipped(npc)
  kills = kills + ev.kills
  hits = hits + (ev.hits[itemId] or 0)
  if hits > kills then hits = kills end
  -- Starting guess before our own kills: the database chance if it lists this mob for the item,
  -- else a very low one. A mob that only shows up in a loose reference list is no real source.
  local prior, strength, basis = UNVERIFIED_RATE, PRIOR_KILLS, "unverified"
  local dd = FP.DropData
  local list = dd and dd.items[itemId]
  if list then
    local c = list:match("[,^]" .. npc .. "~(%d+)") or list:match("^" .. npc .. "~(%d+)")
    if c then
      prior, strength, basis = math.min(tonumber(c) / 10000, 1), DB_PRIOR_KILLS, "database"
    end
  end
  if basis == "unverified" and dd and (list or dd.world[itemId]) then
    local _, quality = Data.GetItemInfo(itemId, true)
    local common = (dd.world[itemId] or 0) >= COMMON_KINDS and (quality or 2) <= 1
    prior = common and COMMON_RATE or WORLD_RATE
  end
  local p = (hits + prior * strength) / (kills + strength)
  if kills >= 5 then basis = "measured" end
  return p, hits, kills, basis
end

local requested = {}

-- noIcon skips the client calls, which is all a list of thousands of names needs.
function Data.GetItemInfo(itemId, noIcon)
  local name, quality, icon
  local meta = lookup(_G.LootTooltipRetailItemMeta, itemId)
  if type(meta) == "table" then name, quality = meta.name, meta.quality end
  if not name then
    local S = seed()
    local sm = S and S.itemMeta and S.itemMeta[itemId]
    if sm then name, quality = sm.name, quality or sm.quality end
  end
  if not name and FP.ItemNames then
    local nm = FP.ItemNames[itemId]
    if nm then name, quality = nm:sub(2), tonumber(nm:sub(1, 1)) end
    if quality == 9 then quality = nil end
  end
  if C_Item and not (noIcon and name) then
    if not name and C_Item.GetItemInfo then
      local ok, n, _, q = pcall(C_Item.GetItemInfo, itemId)
      if ok and n then name, quality = n, quality or q end
    end
    if not name and not requested[itemId] and C_Item.RequestLoadItemDataByID then
      requested[itemId] = true
      pcall(C_Item.RequestLoadItemDataByID, itemId)
    end
    if not noIcon and C_Item.GetItemIconByID then
      local ok, i = pcall(C_Item.GetItemIconByID, itemId)
      if ok then icon = i end
    end
  end
  return name, quality, icon
end

function Data.ItemColor(quality)
  if C_Item and C_Item.GetItemQualityColor and type(quality) == "number" then
    local ok, r, g, b = pcall(C_Item.GetItemQualityColor, quality)
    if ok and type(r) == "number" then return r, g, b end
  end
  local c = _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality or 1]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function collectItems(set, npc)
  local ST = getStatic()
  if ST then
    if ST.npcItems[npc] then
      for id in pairs(ST.npcItems[npc]) do set[id] = true end
    end
    if ST.npcSpots[npc] then
      for clothId in pairs(CLOTH_BANDS) do
        if staticWorldDrop(npc, clothId) then set[clothId] = true end
      end
    end
  end
  local S = seed()
  if S and S.GetNpcItems then
    local items = S.GetNpcItems(npc)
    if items then for id in pairs(items) do set[id] = true end end
  end
  local obs = lookup(_G.LootTooltipRetailObservedLoot, npc)
  if type(obs) == "table" then
    for id in pairs(obs) do set[tonumber(id) or id] = true end
  end
end

-- The items a mob can drop with their per-kill chance, best first: { { id =, p =, basis = }, ... }, at most `limit`.
function Data.NpcItemList(npc, limit)
  local set, list = {}, {}
  collectItems(set, npc)
  for id in pairs(set) do
    if type(id) == "number" then
      local p, _, _, basis = Data.GetRate(npc, id)
      list[#list + 1] = { id = id, p = p, basis = basis }
    end
  end
  table.sort(list, function(a, b)
    if a.p ~= b.p then return a.p > b.p end
    return a.id < b.id
  end)
  for i = #list, (limit or #list) + 1, -1 do list[i] = nil end
  return list
end

-- Item categories for the picker: herb / ore / skin (gathering), vendor, fav, recent.
Data.CATEGORIES = {
  { key = nil, text = "All sources" },
  { key = "herb", text = "Herbs" },
  { key = "ore", text = "Ore / mining" },
  { key = "skin", text = "Skinning" },
  { key = "vendor", text = "Vendor-sold" },
  { key = "fav", text = "Favourites" },
  { key = "recent", text = "Recent" },
}

function Data.InCategory(itemId, key)
  if not key then return true end
  if key == "fav" then return FP.Plan.IsFavorite(itemId) end
  if key == "recent" then return FP.Plan.IsRecent(itemId) end
  if key == "vendor" then
    return FP.VendorData ~= nil and FP.VendorData.items[itemId] ~= nil
  end
  return FP.Gather ~= nil and FP.Gather.HasCategory(itemId, key)
end

-- Every item that at least one (filter-matching) mob with known spawns in the zone can drop.
function Data.GetZoneItems(mapId, filter)
  local key = mapId .. "#" .. Data.FilterKey(filter)
  if itemCache[key] then return itemCache[key] end
  local set = {}
  for npc in pairs(Data.GetSpawns(mapId)) do
    if Data.PassesFilter(npc, filter) then collectItems(set, npc) end
  end
  if FP.Gather and not (filter and (filter.type or filter.style)) then
    for _, id in ipairs(FP.Gather.Items(mapId)) do set[id] = true end
  end
  local list = {}
  for id in pairs(set) do
    local name, quality = Data.GetItemInfo(id, true)
    name = name or (FP.Gather and FP.Gather.ItemName(id))
    if name then list[#list + 1] = { id = id, name = name, quality = quality } end
  end
  for _, it in ipairs(list) do it.key = it.name:lower() end
  table.sort(list, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.id < b.id
  end)
  itemCache[key] = list
  return list
end

-- Every item the addon knows a source for: static data, LootInsight's seed, your own loot, and vendor stock.
function Data.GetAllItems()
  if allCache then return allCache end
  local J = FP.Jobs
  local map = {}
  local S = seed()
  local function add(id, name, quality)
    id = tonumber(id)
    if id and type(name) == "string" and name ~= "" and not map[id] then
      map[id] = { id = id, name = name, quality = quality }
    end
  end
  if FP.ItemNames then
    local n = 0
    for id, nm in pairs(FP.ItemNames) do
      local q = tonumber(nm:sub(1, 1))
      add(id, nm:sub(2), q ~= 9 and q or nil)
      n = n + 1
      if n % 1000 == 0 and J then J.Yield() end
    end
  end
  if S and S.itemMeta then
    for id, m in pairs(S.itemMeta) do add(id, m.name, m.quality) end
  end
  if type(_G.LootTooltipRetailItemMeta) == "table" then
    for id, m in pairs(_G.LootTooltipRetailItemMeta) do
      if type(m) == "table" then add(id, m.name, m.quality) end
    end
  end
  if FP.VendorData then
    for id, name in pairs(FP.VendorData.names) do add(id, name) end
  end
  if FP.GatherData then
    for id, name in pairs(FP.GatherData.names) do add(id, name) end
  end
  local list = {}
  for _, it in pairs(map) do
    it.key = it.name:lower()
    list[#list + 1] = it
  end
  if J then J.Yield() end
  table.sort(list, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.id < b.id
  end)
  allCache = list
  return list
end

local function zoneName(mapId)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
  if info and info.name then return info.name, info.mapType end
  local names = _G.LootTooltipRetailZoneNames
  local n = names and lookup(names, mapId)
  return n, nil
end

function Data.ZoneName(mapId)
  return (zoneName(mapId))
end

-- Overworld zones (and cities) that have spawn data.
function Data.GetZones()
  local S = seed()
  local ST = getStatic()
  if not S and not ST then return {} end
  local ids = {}
  if ST and ST.zoneMobs then for mid in pairs(ST.zoneMobs) do ids[mid] = true end end
  if S and S.zoneMobs then for mid in pairs(S.zoneMobs) do ids[mid] = true end end

  local UIMapType = _G.Enum and _G.Enum.UIMapType
  local list = {}
  for mid in pairs(ids) do
    if type(mid) == "number" and mid < 100000 then
      local name, mapType = zoneName(mid)
      local skip = not name
      if not skip and UIMapType and mapType then
        skip = mapType == UIMapType.Cosmic or mapType == UIMapType.World
          or mapType == UIMapType.Continent or mapType == UIMapType.Dungeon
          or mapType == UIMapType.Orphan
      end
      if not skip then list[#list + 1] = { id = mid, name = name } end
    end
  end
  table.sort(list, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return list
end
-- ---------------------------------------------------------------------------
-- NPC search: vendors, trainers and quest givers (FP.NpcData) plus every creature with spawn data
-- ---------------------------------------------------------------------------
local npcList
local npcInfoCache = {}

local function npcRoleRow(npc)
  local raw = FP.NpcData and FP.NpcData[npc]
  if not raw then return nil end
  local name, title, flags, spots, quests = raw:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|?(.*)$")
  return name, title, flags, spots, quests
end

local function npcSearchList()
  if npcList then return npcList end
  local list, seen = {}, {}
  local function add(npc, name, role)
    if name and name ~= "" and not seen[npc] then
      seen[npc] = true
      list[#list + 1] = { id = npc, name = name, lower = name:lower(), role = role }
    end
  end
  for npc, raw in pairs(FP.NpcData or {}) do
    local name, _, flags = raw:match("^([^|]*)|([^|]*)|([^|]*)")
    add(npc, name, flags ~= "" and flags or false)
  end
  for npc, raw in pairs(FP.SpawnData or {}) do
    add(npc, raw:match("^([^|]*)"), false)
  end
  table.sort(list, function(a, b)
    if (a.role and true or false) ~= (b.role and true or false) then return a.role and true or false end
    if a.lower ~= b.lower then return a.lower < b.lower end
    return a.id < b.id
  end)
  npcList = list
  return list
end

-- Creatures and NPCs whose name starts with, or else contains, text (at least 2 letters); role NPCs come first.
function Data.SearchNpcs(text, limit)
  text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if #text < 2 then return {} end
  limit = limit or 30
  local starts, inside = {}, {}
  for _, e in ipairs(npcSearchList()) do
    local at = e.lower:find(text, 1, true)
    if at == 1 then
      starts[#starts + 1] = e
    elseif at and #starts + #inside < limit * 4 then
      inside[#inside + 1] = e
    end
    if #starts >= limit then break end
  end
  local out = {}
  for _, e in ipairs(starts) do if #out < limit then out[#out + 1] = e end end
  for _, e in ipairs(inside) do if #out < limit then out[#out + 1] = e end end
  return out
end

-- { id, name, title, vendor, trainer, quest, quests = { {name, level} }, spots = { [mapId] = { {x, y} } }, level, mob }
function Data.GetNpc(npc)
  if npcInfoCache[npc] then return npcInfoCache[npc] end
  local name, title, flags, spotStr, questStr = npcRoleRow(npc)
  local info = {
    id = npc, name = name or Data.GetNpcName(npc), title = title ~= "" and title or nil,
    vendor = flags and flags:find("v", 1, true) ~= nil, trainer = flags and flags:find("t", 1, true) ~= nil,
    quest = flags and flags:find("q", 1, true) ~= nil, quests = {}, spots = {},
  }
  for q, lv in (questStr or ""):gmatch("([^;~]+)~(%d+)") do
    info.quests[#info.quests + 1] = { name = q, level = tonumber(lv) }
  end
  local V = FP.Vendors
  if spotStr and spotStr ~= "" and V and V.DecodeSpots then
    for _, p in ipairs(V.DecodeSpots(spotStr)) do
      info.spots[p.m] = info.spots[p.m] or {}
      table.insert(info.spots[p.m], { x = p.x, y = p.y })
    end
  end
  if next(info.spots) == nil then
    local ST = getStatic()
    for mp, pts in pairs(ST and ST.npcSpots[npc] or {}) do info.spots[mp] = pts end
  end
  if FP.SpawnData and FP.SpawnData[npc] and not (info.vendor or info.trainer or info.quest) then
    info.mob = true
    local mi = Data.GetMobInfo(npc)
    info.level, info.lmin, info.lmax, info.elite, info.ctype = mi.level, mi.lmin, mi.lmax, mi.elite, mi.ctype
  end
  npcInfoCache[npc] = info
  return info
end
