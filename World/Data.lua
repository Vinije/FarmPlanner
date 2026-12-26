local _, FP = ...

-- Unified read/query layer over bundled static data (SpawnData, DropData, Evidence, MobLevels, NpcData,
-- DungeonData, ItemNames) and optional live LootInsight captures.
local Data = {}
FP.Data = Data

local PRIOR_KILLS = 3
local DB_PRIOR_KILLS = 10
local UNVERIFIED_RATE = 0.01
local WORLD_RATE = 0.001
local COMMON_RATE = 0.03
local COMMON_KINDS = 150
local DEDUPE_GRID = 200

local function lookupById(tbl, key)
  if type(tbl) ~= "table" then return nil end
  local value = tbl[key]
  if value == nil then
    value = tbl[tostring(key)]
  end
  return value
end

local function isSecretValue(value)
  return issecretvalue and issecretvalue(value)
end

-- ---------------------------------------------------------------------------
-- LootInsight seed & bundled static index
-- ---------------------------------------------------------------------------
local function decodeDeltaItems(packed)
  local items, currentId = {}, 0
  for token in (packed or ""):gmatch("[^.]+") do
    currentId = currentId + (tonumber(token, 36) or 0)
    items[currentId] = true
  end
  return items
end

local function buildLootInsightSeed(core)
  local ok, raw = pcall(core.CreateWorldDatabase)
  if not ok or type(raw) ~= "table" or type(raw.npcs) ~= "table" then return nil end

  local seedData = {
    npcMeta = {},
    zoneMobs = {},
    zoneNames = {},
    spawnEncoded = {},
    itemMeta = {},
    rows = raw.npcs,
    itemSets = {},
  }

  for _, zone in pairs(raw.zones) do
    seedData.zoneNames[zone[1]] = zone[2]
    seedData.zoneMobs[zone[1]] = seedData.zoneMobs[zone[1]] or {}
  end

  for npcId, row in pairs(raw.npcs) do
    local homeZone = raw.zones[row.area]
    local level = tonumber(row.level) or tonumber(tostring(row.level or ""):match("^%d+"))
    seedData.npcMeta[npcId] = { name = row.name, class = row.class, level = level }

    for _, area in ipairs(row.areas or { row.area }) do
      local zone = raw.zones[area]
      if zone then seedData.zoneMobs[zone[1]][npcId] = true end
    end

    if type(row.spawns) == "string" and row.spawns ~= "" and homeZone then
      seedData.spawnEncoded[npcId] = { [homeZone[1]] = row.spawns }
    elseif type(row.spawns) == "table" then
      seedData.spawnEncoded[npcId] = row.spawns
    end
  end

  function seedData.GetNpcItems(npcId)
    local cached = seedData.itemSets[npcId]
    if cached then return cached end
    local row = seedData.rows[npcId]
    if not row then return nil end
    cached = decodeDeltaItems(row.drop)
    seedData.itemSets[npcId] = cached
    return cached
  end

  return seedData
end

local seedCache
local function getSeed()
  if seedCache ~= nil then return seedCache or nil end
  local ui = _G.LootTooltipRetailUI
  local core = ui and ui.Core
  if not core then return nil end

  if type(core.CreateWorldDatabase) == "function" then
    seedCache = buildLootInsightSeed(core)
  end
  if not seedCache and type(core.GetVisibleSeed) == "function" then
    local ok, visible = pcall(core.GetVisibleSeed)
    seedCache = ok and visible or nil
  end
  seedCache = seedCache or core.Seed or false
  return seedCache or nil
end

local staticIndexCache
local function getStaticIndex()
  if staticIndexCache ~= nil then return staticIndexCache or nil end
  if not FP.SpawnData then
    staticIndexCache = false
    return nil
  end
  if not (FP.Vendors and FP.Vendors.DecodeSpots) then
    return nil
  end

  local index = {
    npcNames = {},
    npcSpots = {},
    zoneMobs = {},
    npcItems = {},
  }

  for npcId, raw in pairs(FP.SpawnData) do
    local name, encodedSpots = raw:match("^([^|]*)|(.*)$")
    index.npcNames[npcId] = name
    local pins = FP.Vendors.DecodeSpots(encodedSpots or "")
    if #pins > 0 then
      local byMap = {}
      for _, pin in ipairs(pins) do
        byMap[pin.m] = byMap[pin.m] or {}
        byMap[pin.m][#byMap[pin.m] + 1] = { x = pin.x, y = pin.y }
        index.zoneMobs[pin.m] = index.zoneMobs[pin.m] or {}
        index.zoneMobs[pin.m][npcId] = true
      end
      index.npcSpots[npcId] = byMap
    end
  end

  if FP.DropData and FP.DropData.items then
    for itemId, rawList in pairs(FP.DropData.items) do
      for npcStr in rawList:gmatch("(%d+)~") do
        local npcId = tonumber(npcStr)
        if npcId and index.npcSpots[npcId] then
          index.npcItems[npcId] = index.npcItems[npcId] or {}
          index.npcItems[npcId][itemId] = true
        end
      end
    end
  end

  if FP.Evidence then
    for npcId, raw in pairs(FP.Evidence) do
      if index.npcSpots[npcId] then
        local _, itemPart = raw:match("^(%d+)|(.*)$")
        for itemStr in (itemPart or ""):gmatch("(%d+)%.%d+") do
          index.npcItems[npcId] = index.npcItems[npcId] or {}
          index.npcItems[npcId][tonumber(itemStr)] = true
        end
      end
    end
  end

  staticIndexCache = index
  return index
end

function Data.Warm()
  return getSeed() ~= nil or getStaticIndex() ~= nil
end

function Data.IsAvailable()
  return getSeed() ~= nil or getStaticIndex() ~= nil
end

local spawnCache, itemCache, mobCache = {}, {}, {}
local allItemsCache, npcDungeonCache, npcSearchCache
local npcInfoCache = {}
Data.cacheVersion = 0

function Data.ResetCache()
  seedCache, staticIndexCache, allItemsCache, npcDungeonCache = nil, nil, nil, nil
  spawnCache, itemCache, mobCache = {}, {}, {}
  Data.cacheVersion = Data.cacheVersion + 1
end

-- ---------------------------------------------------------------------------
-- Mob traits and filtering
-- ---------------------------------------------------------------------------
Data.TYPES = { "Humanoid", "Beast", "Undead", "Demon", "Elemental", "Dragonkin", "Giant", "Mechanical" }

local TYPE_KEYWORDS = {
  { "Undead", { "skeleton", "skeletal", "zombie", "ghoul", "ghost", "wraith", "spectre", "specter", "banshee", "lich", "scourge", "undead", "bonewalker", "revenant", "flesh eater", "plague", "risen", "mummy", "abomination", "geist" } },
  { "Demon", { "imp", "felhound", "voidwalker", "succubus", "satyr", "infernal", "doomguard", "felguard", "demon", "hellcaller", "shadowstalker", "lasher" } },
  { "Elemental", { "elemental", "wisp", "spirit", "totem", "ooze", "slime", "jelly" } },
  { "Mechanical", { "robot", "mechanical", "shredder", "mech", "gnomish", "automaton", "sentry bot", "harvest golem", "harvest reaper" } },
  { "Giant", { "ogre", "giant", "ettin" } },
  { "Dragonkin", { "dragon", "whelp", "drake", "wyrm" } },
  { "Beast", { "wolf", "boar", "bear", "spider", "raptor", "cat", "panther", "tiger", "lion", "crab", "turtle", "hawk", "bat", "scorpid", "snake", "viper", "gorilla", "owl", "stag", "deer", "rat", "crocolisk", "coyote", "jackal", "hyena", "vulture", "strider", "harpy", "mongrel", "worg", "fox", "sheep", "chicken", "rabbit", "squirrel", "snapjaw", "tallstrider", "kodo", "crawler", "lizard", "basilisk", "wasp", "bee", "beetle", "scarab", "lynx", "shark", "fish", "eel", "toad", "frog", "gazelle", "elk", "yeti", "ape", "monkey", "silithid", "carrion", "cobra", "ravager", "devilsaur", "pterrordax", "oxen", "thresher", "moth", "mastiff", "dog", "hound", "razormaw" } },
  { "Humanoid", { "defias", "riverpaw", "gnoll", "kobold", "murloc", "bandit", "brigand", "thug", "mage", "pillager", "looter", "smuggler", "trapper", "digger", "miner", "geomancer", "tunneler", "shaman", "warlock", "priest", "troll", "centaur", "naga", "quilboar", "razorfen", "dark iron", "scarlet", "syndicate", "witherbark", "venture co", "bloodscalp", "stonard", "guard", "footpad", "cutpurse", "thief", "enforcer", "wizard", "mystic", "seer", "hunter", "warrior", "scout", "outrunner", "overseer", "taskmaster", "lookout", "watchman", "cultist", "acolyte", "necromancer", "conjurer", "invoker", "enchanter", "enchantress", "witch", "summoner", "sorcerer", "magus", "druid", "archer", "marksman", "sniper", "gunner", "rifleman", "bowman", "mercenary", "assassin", "night blade", "night runner", "sentinel", "raider", "pirate", "cutthroat", "outlaw", "worker", "peon", "foreman", "dockworker", "ruffian", "bruiser", "goblin", "tauren", "dwarf", "gnome", "elf", "human", "orc", "gnash", "harpoon", "vagrant", "farmer", "villager", "forsaken", "grunt", "knight", "monk", "paladin", "crusader", "zealot", "inquisitor", "chaplain", "fanatic", "defender", "chieftain", "warden", "battlemaster", "headhunter", "witchdoctor", "witch doctor", "prophet", "stormcaller", "windcaller" } },
}

local CASTER_KEYWORDS = { "mage", "wizard", "warlock", "shaman", "priest", "mystic", "seer", "geomancer", "necromancer", "acolyte", "cultist", "conjurer", "invoker", "enchanter", "enchantress", "witch", "summoner", "sorcerer", "oracle", "magus", "druid", "theurgist", "shadowmage", "stormcaller", "windcaller", "prophet", "chaplain", "inquisitor", "hellcaller", "elemental", "spellbinder", "sage", "illusionist", "pyromancer", "cryomancer", "voidcaller" }
local RANGED_KEYWORDS = { "archer", "marksman", "sniper", "hunter", "crossbow", "gunner", "rifleman", "bowman", "spitter", "spitting", "ranger", "slinger", "thrower", "axe thrower", "spearman" }

local function matchesKeyword(lowerName, keywords)
  local padded = " " .. lowerName:gsub("[^%a]", " ") .. " "
  for _, word in ipairs(keywords) do
    if padded:find(" " .. word .. " ", 1, true)
      or padded:find(" " .. word .. "s ", 1, true)
      or padded:find(" " .. word .. "es ", 1, true)
    then
      return true
    end
  end
  return false
end

local function guessCreatureType(lowerName)
  for _, group in ipairs(TYPE_KEYWORDS) do
    if matchesKeyword(lowerName, group[2]) then return group[1] end
  end
  return nil
end

function Data.GetMobInfo(npcId)
  local cached = mobCache[npcId]
  if cached then return cached end

  local lowerName = Data.GetNpcName(npcId):lower()
  local meta = lookupById(_G.LootTooltipRetailNpcMeta, npcId)
  local recorded = lookupById(FP.DB.Get().npc, npcId)

  local level = tonumber(recorded and recorded.level) or tonumber(type(meta) == "table" and meta.level) or nil
  if level and level <= 0 then level = nil end
  local classification = (recorded and recorded.class) or (type(meta) == "table" and meta.class) or nil

  local seedData = getSeed()
  local seedMeta = seedData and seedData.npcMeta and seedData.npcMeta[npcId]
  if seedMeta then
    level = level or tonumber(seedMeta.level)
    if level and level <= 0 then level = nil end
    classification = classification or seedMeta.class
  end

  local minLevel = level
  local maxLevel = level
  local isElite = classification == "elite" or classification == "rareelite" or classification == "worldboss" or classification == "boss"
  local isSpecial = classification == "rareelite" or classification == "worldboss" or classification == "boss" or classification == "rare"

  local rangeRecord = FP.MobLevels and FP.MobLevels[npcId]
  if rangeRecord then
    local loStr, hiStr, rankStr = rangeRecord:match("^(%d+)%-?(%d*)|(%d+)$")
    local lo, hi, rank = tonumber(loStr), tonumber(hiStr), tonumber(rankStr)
    if lo then
      if not level then minLevel, maxLevel = lo, hi or lo end
      if not classification and rank and rank >= 1 and rank <= 3 then isElite = true end
      if not classification and rank and rank >= 2 then isSpecial = true end
    end
  end

  if minLevel and not level then
    level = math.floor((minLevel + maxLevel) / 2)
  end

  local info = {
    level = level,
    lmin = minLevel,
    lmax = maxLevel,
    elite = isElite,
    special = isSpecial,
    ctype = (recorded and recorded.ctype) or guessCreatureType(lowerName),
    caster = (recorded and recorded.caster) or matchesKeyword(lowerName, CASTER_KEYWORDS),
    ranged = matchesKeyword(lowerName, RANGED_KEYWORDS),
  }
  mobCache[npcId] = info
  return info
end

function Data.PassesFilter(npcId, filter)
  filter = filter or {}
  local info = Data.GetMobInfo(npcId)
  if info.lmin then
    if filter.minLevel and info.lmax < filter.minLevel then return false end
    if filter.maxLevel and info.lmin > filter.maxLevel then return false end
  else
    return false
  end
  if filter.noElite and info.elite then return false end
  if filter.type and filter.type ~= info.ctype then return false end
  if filter.style == "NOCASTER" and info.caster then return false end
  if filter.style == "MELEE" and (info.caster or info.ranged) then return false end
  return true
end

function Data.FilterKey(filter)
  if not filter then return "" end
  if not (filter.minLevel or filter.maxLevel or filter.noElite or filter.type or filter.style) then
    return ""
  end
  return table.concat({
    filter.minLevel or "",
    filter.maxLevel or "",
    filter.noElite and 1 or 0,
    filter.type or "",
    filter.style or "",
  }, "|")
end

function Data.Record(unit)
  if not UnitExists or not UnitExists(unit) or UnitIsPlayer(unit) then return end
  local guid = UnitGUID(unit)
  if not guid or isSecretValue(guid) then return end

  local kind, _, _, _, _, idStr = strsplit("-", guid)
  if kind ~= "Creature" then return end
  local npcId = tonumber(idStr)
  if not npcId then return end

  local level = UnitLevel(unit)
  local ctype = UnitCreatureType(unit)
  local classification = UnitClassification(unit)
  if isSecretValue(level) or isSecretValue(ctype) or isSecretValue(classification) then return end

  local db = FP.DB.Get()
  local record = db.npc[npcId] or {}
  db.npc[npcId] = record
  if type(level) == "number" and level > 0 then record.level = level end
  if type(ctype) == "string" and ctype ~= "" then record.ctype = ctype end
  if type(classification) == "string" then record.class = classification end
  if ctype == "Humanoid" then
    local ok, maxMana = pcall(UnitPowerMax, unit, 0)
    if ok and type(maxMana) == "number" and not isSecretValue(maxMana) then
      record.caster = maxMana > 0
    end
  end

  mobCache[npcId] = nil
  itemCache = {}
  Data.cacheVersion = Data.cacheVersion + 1
end

-- ---------------------------------------------------------------------------
-- Spawns, drops, and evidence
-- ---------------------------------------------------------------------------
local function decodePackedSpawns(packed, addFn)
  for i = 1, #packed - 7, 8 do
    local x = tonumber(packed:sub(i, i + 3))
    local y = tonumber(packed:sub(i + 4, i + 7))
    if x and y then addFn(x / 10000, y / 10000) end
  end
end

function Data.GetSpawns(mapId)
  if spawnCache[mapId] then return spawnCache[mapId] end

  local seedData = getSeed()
  local staticIdx = getStaticIndex()
  local result = {}
  if not seedData and not staticIdx then return result end

  local npcIds = {}
  if staticIdx and staticIdx.zoneMobs[mapId] then
    for npcId in pairs(staticIdx.zoneMobs[mapId]) do npcIds[npcId] = true end
  end
  if seedData and seedData.zoneMobs and seedData.zoneMobs[mapId] then
    for npcId in pairs(seedData.zoneMobs[mapId]) do npcIds[npcId] = true end
  end

  local liveSpawns = _G.LootTooltipRetailSpawns
  if type(liveSpawns) == "table" then
    for npcKey, maps in pairs(liveSpawns) do
      if type(maps) == "table" and lookupById(maps, mapId) then
        npcIds[tonumber(npcKey) or npcKey] = true
      end
    end
  end

  for npcId in pairs(npcIds) do
    local points, seenCells = {}, {}
    local function addPoint(x, y)
      if type(x) ~= "number" or type(y) ~= "number" or x <= 0 or y <= 0 or x >= 1 or y >= 1 then return end
      local cellKey = math.floor(x * DEDUPE_GRID) * 1000 + math.floor(y * DEDUPE_GRID)
      if seenCells[cellKey] then return end
      seenCells[cellKey] = true
      points[#points + 1] = { x = x, y = y }
    end

    local staticPoints = staticIdx and staticIdx.npcSpots[npcId] and staticIdx.npcSpots[npcId][mapId]
    if staticPoints then
      for _, pt in ipairs(staticPoints) do addPoint(pt.x, pt.y) end
    end

    local encodedByMap = seedData and seedData.spawnEncoded and seedData.spawnEncoded[npcId]
    local packed = encodedByMap and encodedByMap[mapId]
    if type(packed) == "string" then decodePackedSpawns(packed, addPoint) end

    local liveByMap = type(liveSpawns) == "table" and lookupById(liveSpawns, npcId)
    local livePoints = liveByMap and lookupById(liveByMap, mapId)
    if type(livePoints) == "table" then
      for _, pt in ipairs(livePoints) do addPoint(tonumber(pt.x), tonumber(pt.y)) end
    end

    if #points > 0 then result[npcId] = points end
  end

  spawnCache[mapId] = result
  return result
end

function Data.GetNpcName(npcId)
  local meta = lookupById(_G.LootTooltipRetailNpcMeta, npcId)
  if type(meta) == "table" and meta.name then return meta.name end

  local seedData = getSeed()
  local seedMeta = seedData and seedData.npcMeta and seedData.npcMeta[npcId]
  if seedMeta and seedMeta.name then return seedMeta.name end

  local staticIdx = getStaticIndex()
  if staticIdx and staticIdx.npcNames[npcId] then return staticIdx.npcNames[npcId] end

  return "NPC " .. tostring(npcId)
end

local evidenceCache = {}
local function getShippedEvidence(npcId)
  local cached = evidenceCache[npcId]
  if cached then return cached end

  cached = { kills = 0, hits = {} }
  local raw = FP.Evidence and FP.Evidence[npcId]
  if raw then
    local killsStr, itemsStr = raw:match("^(%d+)|(.*)$")
    cached.kills = tonumber(killsStr) or 0
    for itemStr, hitsStr in (itemsStr or ""):gmatch("(%d+)%.(%d+)") do
      cached.hits[tonumber(itemStr)] = tonumber(hitsStr)
    end
  end
  evidenceCache[npcId] = cached
  return cached
end

local CLOTH_LEVEL_BANDS = {
  [2589] = { 1, 20 },
  [2592] = { 14, 32 },
  [4306] = { 26, 44 },
  [4338] = { 38, 54 },
  [14047] = { 48, 63 },
}

local function matchesStaticClothDrop(npcId, itemId)
  local band = CLOTH_LEVEL_BANDS[itemId]
  if not band then return false end
  local mob = Data.GetMobInfo(npcId)
  if mob.ctype ~= "Humanoid" and mob.ctype ~= "Undead" then return false end
  return mob.level ~= nil and mob.level >= band[1] and mob.level <= band[2]
end

function Data.NpcDrops(npcId, itemId)
  if getShippedEvidence(npcId).hits[itemId] then return true end
  local staticIdx = getStaticIndex()
  if staticIdx then
    if staticIdx.npcItems[npcId] and staticIdx.npcItems[npcId][itemId] then return true end
    if staticIdx.npcSpots[npcId] and matchesStaticClothDrop(npcId, itemId) then return true end
  end
  local seedData = getSeed()
  if seedData and seedData.GetNpcItems then
    local itemSet = seedData.GetNpcItems(npcId)
    if itemSet and itemSet[itemId] then return true end
  end
  local observed = lookupById(_G.LootTooltipRetailObservedLoot, npcId)
  return observed ~= nil and lookupById(observed, itemId) ~= nil
end

function Data.GetRate(npcId, itemId)
  local kills = tonumber(lookupById(_G.LootTooltipRetailNpcKills, npcId)) or 0
  local hits
  local perItem = lookupById(_G.LootTooltipRetailNpcItemKills, npcId)
  if perItem then hits = tonumber(lookupById(perItem, itemId)) end
  if not hits then
    local observed = lookupById(_G.LootTooltipRetailObservedLoot, npcId)
    hits = observed and tonumber(lookupById(observed, itemId)) or 0
  end

  local evidence = getShippedEvidence(npcId)
  kills = kills + evidence.kills
  hits = hits + (evidence.hits[itemId] or 0)
  if hits > kills then hits = kills end

  local prior, strength, basis = UNVERIFIED_RATE, PRIOR_KILLS, "unverified"
  local dropData = FP.DropData
  local dropList = dropData and dropData.items[itemId]
  if dropList then
    local rateStr = dropList:match("[,^]" .. npcId .. "~(%d+)") or dropList:match("^" .. npcId .. "~(%d+)")
    if rateStr then
      prior = math.min(tonumber(rateStr) / 10000, 1)
      strength = DB_PRIOR_KILLS
      basis = "database"
    end
  end

  if basis == "unverified" and dropData and (dropList or dropData.world[itemId]) then
    local _, quality = Data.GetItemInfo(itemId, true)
    local isCommon = (dropData.world[itemId] or 0) >= COMMON_KINDS and (quality or 2) <= 1
    prior = isCommon and COMMON_RATE or WORLD_RATE
  end

  local probability = (hits + prior * strength) / (kills + strength)
  if kills >= 5 then basis = "measured" end
  return probability, hits, kills, basis
end

-- ---------------------------------------------------------------------------
-- Items, categories, zones, and dungeons
-- ---------------------------------------------------------------------------
local requestedItemIds = {}

function Data.GetItemInfo(itemId, noIcon)
  local name, quality, icon
  local meta = lookupById(_G.LootTooltipRetailItemMeta, itemId)
  if type(meta) == "table" then name, quality = meta.name, meta.quality end

  if not name then
    local seedData = getSeed()
    local seedMeta = seedData and seedData.itemMeta and seedData.itemMeta[itemId]
    if seedMeta then name, quality = seedMeta.name, quality or seedMeta.quality end
  end

  if not name and FP.ItemNames then
    local packed = FP.ItemNames[itemId]
    if packed then
      name = packed:sub(2)
      quality = tonumber(packed:sub(1, 1))
      if quality == 9 then quality = nil end
    end
  end

  if C_Item and not (noIcon and name) then
    if not name and C_Item.GetItemInfo then
      local ok, itemName, _, itemQuality = pcall(C_Item.GetItemInfo, itemId)
      if ok and itemName then name, quality = itemName, quality or itemQuality end
    end
    if not name and not requestedItemIds[itemId] and C_Item.RequestLoadItemDataByID then
      requestedItemIds[itemId] = true
      pcall(C_Item.RequestLoadItemDataByID, itemId)
    end
    if not noIcon and C_Item.GetItemIconByID then
      local ok, itemIcon = pcall(C_Item.GetItemIconByID, itemId)
      if ok then icon = itemIcon end
    end
  end
  return name, quality, icon
end

function Data.ItemColor(quality)
  if C_Item and C_Item.GetItemQualityColor and type(quality) == "number" then
    local ok, r, g, b = pcall(C_Item.GetItemQualityColor, quality)
    if ok and type(r) == "number" then return r, g, b end
  end
  local color = _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality or 1]
  if color then return color.r, color.g, color.b end
  return 1, 1, 1
end

local function collectNpcItems(targetSet, npcId)
  local staticIdx = getStaticIndex()
  if staticIdx then
    if staticIdx.npcItems[npcId] then
      for itemId in pairs(staticIdx.npcItems[npcId]) do targetSet[itemId] = true end
    end
    if staticIdx.npcSpots[npcId] then
      for clothId in pairs(CLOTH_LEVEL_BANDS) do
        if matchesStaticClothDrop(npcId, clothId) then targetSet[clothId] = true end
      end
    end
  end

  local seedData = getSeed()
  if seedData and seedData.GetNpcItems then
    local items = seedData.GetNpcItems(npcId)
    if items then
      for itemId in pairs(items) do targetSet[itemId] = true end
    end
  end

  local observed = lookupById(_G.LootTooltipRetailObservedLoot, npcId)
  if type(observed) == "table" then
    for itemId in pairs(observed) do targetSet[tonumber(itemId) or itemId] = true end
  end
end

function Data.NpcItemList(npcId, limit)
  local itemSet, list = {}, {}
  collectNpcItems(itemSet, npcId)
  for itemId in pairs(itemSet) do
    if type(itemId) == "number" then
      local prob, _, _, basis = Data.GetRate(npcId, itemId)
      list[#list + 1] = { id = itemId, p = prob, basis = basis }
    end
  end
  table.sort(list, function(a, b)
    if a.p ~= b.p then return a.p > b.p end
    return a.id < b.id
  end)
  for i = #list, (limit or #list) + 1, -1 do list[i] = nil end
  return list
end

Data.CATEGORIES = {
  { key = nil, text = "All sources" },
  { key = "herb", text = "Herbs" },
  { key = "ore", text = "Ore / mining" },
  { key = "skin", text = "Skinning" },
  { key = "vendor", text = "Vendor-sold" },
  { key = "fav", text = "Favourites" },
  { key = "recent", text = "Recent" },
}

function Data.InCategory(itemId, categoryKey)
  if not categoryKey then return true end
  if categoryKey == "fav" then return FP.Plan.IsFavorite(itemId) end
  if categoryKey == "recent" then return FP.Plan.IsRecent(itemId) end
  if categoryKey == "vendor" then
    return FP.VendorData ~= nil and FP.VendorData.items[itemId] ~= nil
  end
  return FP.Gather ~= nil and FP.Gather.HasCategory(itemId, categoryKey)
end

function Data.GetZoneItems(mapId, filter)
  local cacheKey = mapId .. "#" .. Data.FilterKey(filter)
  if itemCache[cacheKey] then return itemCache[cacheKey] end

  local itemSet = {}
  for npcId in pairs(Data.GetSpawns(mapId)) do
    if Data.PassesFilter(npcId, filter) then collectNpcItems(itemSet, npcId) end
  end
  if FP.Gather and not (filter and (filter.type or filter.style)) then
    for _, itemId in ipairs(FP.Gather.Items(mapId)) do itemSet[itemId] = true end
  end

  local list = {}
  for itemId in pairs(itemSet) do
    local name, quality = Data.GetItemInfo(itemId, true)
    name = name or (FP.Gather and FP.Gather.ItemName(itemId))
    if name then list[#list + 1] = { id = itemId, name = name, quality = quality } end
  end
  for _, item in ipairs(list) do item.key = item.name:lower() end
  table.sort(list, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.id < b.id
  end)

  itemCache[cacheKey] = list
  return list
end

function Data.GetAllItems()
  if allItemsCache then return allItemsCache end
  local Jobs = FP.Jobs
  local byId = {}
  local seedData = getSeed()

  local function addItem(itemId, name, quality)
    itemId = tonumber(itemId)
    if itemId and type(name) == "string" and name ~= "" and not byId[itemId] then
      byId[itemId] = { id = itemId, name = name, quality = quality }
    end
  end

  if FP.ItemNames then
    local processed = 0
    for itemId, packed in pairs(FP.ItemNames) do
      local quality = tonumber(packed:sub(1, 1))
      addItem(itemId, packed:sub(2), quality ~= 9 and quality or nil)
      processed = processed + 1
      if processed % 1000 == 0 and Jobs then Jobs.Yield() end
    end
  end

  if seedData and seedData.itemMeta then
    for itemId, meta in pairs(seedData.itemMeta) do addItem(itemId, meta.name, meta.quality) end
  end
  if type(_G.LootTooltipRetailItemMeta) == "table" then
    for itemId, meta in pairs(_G.LootTooltipRetailItemMeta) do
      if type(meta) == "table" then addItem(itemId, meta.name, meta.quality) end
    end
  end
  if FP.VendorData then
    for itemId, name in pairs(FP.VendorData.names) do addItem(itemId, name) end
  end
  if FP.GatherData then
    for itemId, name in pairs(FP.GatherData.names) do addItem(itemId, name) end
  end

  local list = {}
  for _, item in pairs(byId) do
    item.key = item.name:lower()
    list[#list + 1] = item
  end
  if Jobs then Jobs.Yield() end
  table.sort(list, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.id < b.id
  end)

  allItemsCache = list
  return list
end

local function getZoneInfo(mapId)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
  if info and info.name then return info.name, info.mapType end
  local names = _G.LootTooltipRetailZoneNames
  return names and lookupById(names, mapId) or nil, nil
end

function Data.ZoneName(mapId)
  return (getZoneInfo(mapId))
end

function Data.NpcDungeon(npcId, mapId)
  if not FP.DungeonData or type(npcId) ~= "number" then return nil end
  if not npcDungeonCache then
    npcDungeonCache = {}
    for _, dungeon in pairs(FP.DungeonData) do
      for idStr in (dungeon.mobs or ""):gmatch("%d+") do
        npcDungeonCache[tonumber(idStr)] = { name = dungeon.name, mapId = dungeon.mapId }
      end
    end
  end
  local entry = npcDungeonCache[npcId]
  if not entry then return nil end
  -- Only report the dungeon when the area is on the dungeon's actual entrance zone (if known)
  if mapId and entry.mapId and entry.mapId ~= mapId then return nil end
  return entry.name
end

function Data.GetZones()
  local seedData = getSeed()
  local staticIdx = getStaticIndex()
  if not seedData and not staticIdx then return {} end

  local mapIds = {}
  if staticIdx and staticIdx.zoneMobs then
    for mapId in pairs(staticIdx.zoneMobs) do mapIds[mapId] = true end
  end
  if seedData and seedData.zoneMobs then
    for mapId in pairs(seedData.zoneMobs) do mapIds[mapId] = true end
  end

  local mapTypes = _G.Enum and _G.Enum.UIMapType
  local zones = {}
  for mapId in pairs(mapIds) do
    if type(mapId) == "number" and mapId < 100000 then
      local name, mapType = getZoneInfo(mapId)
      local shouldSkip = not name
      if not shouldSkip and mapTypes and mapType then
        shouldSkip = mapType == mapTypes.Cosmic
          or mapType == mapTypes.World
          or mapType == mapTypes.Continent
          or mapType == mapTypes.Dungeon
          or mapType == mapTypes.Orphan
      end
      if not shouldSkip then
        zones[#zones + 1] = { id = mapId, name = name }
      end
    end
  end

  table.sort(zones, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return zones
end

-- ---------------------------------------------------------------------------
-- NPC search: vendors, trainers, quest givers, and creatures
-- ---------------------------------------------------------------------------
local function getNpcRoleRow(npcId)
  local raw = FP.NpcData and FP.NpcData[npcId]
  if not raw then return nil end
  return raw:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|?(.*)$")
end

local function getNpcSearchList()
  if npcSearchCache then return npcSearchCache end
  local list, seenIds = {}, {}

  local function addNpc(npcId, name, role)
    if name and name ~= "" and not seenIds[npcId] then
      seenIds[npcId] = true
      list[#list + 1] = { id = npcId, name = name, lower = name:lower(), role = role }
    end
  end

  for npcId, raw in pairs(FP.NpcData or {}) do
    local name, _, flags = raw:match("^([^|]*)|([^|]*)|([^|]*)")
    addNpc(npcId, name, flags ~= "" and flags or false)
  end
  for npcId, raw in pairs(FP.SpawnData or {}) do
    addNpc(npcId, raw:match("^([^|]*)"), false)
  end

  table.sort(list, function(a, b)
    local hasRoleA, hasRoleB = (a.role and true or false), (b.role and true or false)
    if hasRoleA ~= hasRoleB then return hasRoleA end
    if a.lower ~= b.lower then return a.lower < b.lower end
    return a.id < b.id
  end)

  npcSearchCache = list
  return list
end

function Data.SearchNpcs(text, limit)
  local query = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if #query < 2 then return {} end
  limit = limit or 30

  local prefixMatches, substringMatches = {}, {}
  for _, entry in ipairs(getNpcSearchList()) do
    local pos = entry.lower:find(query, 1, true)
    if pos == 1 then
      prefixMatches[#prefixMatches + 1] = entry
    elseif pos and (#prefixMatches + #substringMatches) < limit * 4 then
      substringMatches[#substringMatches + 1] = entry
    end
    if #prefixMatches >= limit then break end
  end

  local results = {}
  for _, entry in ipairs(prefixMatches) do
    if #results < limit then results[#results + 1] = entry end
  end
  for _, entry in ipairs(substringMatches) do
    if #results < limit then results[#results + 1] = entry end
  end
  return results
end

function Data.GetNpc(npcId)
  if npcInfoCache[npcId] then return npcInfoCache[npcId] end

  local name, title, flags, spotStr, questStr = getNpcRoleRow(npcId)
  local info = {
    id = npcId,
    name = name or Data.GetNpcName(npcId),
    title = title ~= "" and title or nil,
    vendor = flags and flags:find("v", 1, true) ~= nil,
    trainer = flags and flags:find("t", 1, true) ~= nil,
    quest = flags and flags:find("q", 1, true) ~= nil,
    quests = {},
    spots = {},
  }

  for questName, levelStr in (questStr or ""):gmatch("([^;~]+)~(%d+)") do
    info.quests[#info.quests + 1] = { name = questName, level = tonumber(levelStr) }
  end

  local Vendors = FP.Vendors
  if spotStr and spotStr ~= "" and Vendors and Vendors.DecodeSpots then
    for _, pin in ipairs(Vendors.DecodeSpots(spotStr)) do
      info.spots[pin.m] = info.spots[pin.m] or {}
      table.insert(info.spots[pin.m], { x = pin.x, y = pin.y })
    end
  end

  if next(info.spots) == nil then
    local staticIdx = getStaticIndex()
    for mapId, points in pairs(staticIdx and staticIdx.npcSpots[npcId] or {}) do
      info.spots[mapId] = points
    end
  end

  if FP.SpawnData and FP.SpawnData[npcId] and not (info.vendor or info.trainer or info.quest) then
    info.mob = true
    local mobInfo = Data.GetMobInfo(npcId)
    info.level, info.lmin, info.lmax = mobInfo.level, mobInfo.lmin, mobInfo.lmax
    info.elite, info.ctype = mobInfo.elite, mobInfo.ctype
  end

  npcInfoCache[npcId] = info
  return info
end
