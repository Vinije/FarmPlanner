local _, FP = ...

-- Herb/ore node and skinnable beast query layer over the bundled FP.GatherData table.
local Gather = {}
FP.Gather = Gather

Gather.CATEGORIES = {
  { key = "herb", text = "Herbs" },
  { key = "ore", text = "Ore / mining" },
  { key = "skin", text = "Skinning" },
}

local function getGatherData()
  return FP.GatherData
end

function Gather.Available()
  return getGatherData() ~= nil
end

local objectCache, beastCache = {}, {}

local function getObject(objectId)
  local cached = objectCache[objectId]
  if cached then return cached end

  local raw = getGatherData().objects[objectId]
  if not raw then return nil end

  local name, kind, encodedSpots = raw:match("^([^|]*)|([^|]*)|(.*)$")
  cached = {
    id = objectId,
    name = name,
    kind = kind,
    pins = FP.Vendors.DecodeSpots(encodedSpots or ""),
  }
  objectCache[objectId] = cached
  return cached
end

local function getBeast(npcId)
  local cached = beastCache[npcId]
  if cached then return cached end

  local raw = getGatherData().beasts[npcId]
  if not raw then return nil end

  local name, encodedSpots = raw:match("^([^|]*)|(.*)$")
  cached = {
    id = npcId,
    name = name,
    pins = FP.Vendors.DecodeSpots(encodedSpots or ""),
  }
  beastCache[npcId] = cached
  return cached
end

local function filterPinsByMap(pins, mapId)
  local matched = {}
  for _, pin in ipairs(pins) do
    if pin.m == mapId then
      matched[#matched + 1] = pin
    end
  end
  return matched
end

function Gather.Categories(itemId)
  local data = getGatherData()
  local categories = {}
  if not data then return categories end

  local nodeRefs = data.nodes[itemId]
  if nodeRefs then
    for ref in nodeRefs:gmatch("[^,]+") do
      local obj = getObject(tonumber(ref:match("^(%d+)")))
      if obj then categories[obj.kind] = true end
    end
  end
  if data.skin[itemId] then categories.skin = true end
  return categories
end

function Gather.HasCategory(itemId, categoryKey)
  return Gather.Categories(itemId)[categoryKey] == true
end

function Gather.Sources(mapId, itemId)
  local data = getGatherData()
  local sources = {}
  if not data then return sources end

  local nodeRefs = data.nodes[itemId]
  if nodeRefs then
    for ref in nodeRefs:gmatch("[^,]+") do
      local idStr, chanceStr = ref:match("^(%d+)~(%d+)$")
      local obj = idStr and getObject(tonumber(idStr))
      if obj then
        local pins = filterPinsByMap(obj.pins, mapId)
        if #pins > 0 then
          local rawChance = tonumber(chanceStr) or 0
          sources[#sources + 1] = {
            kind = obj.kind,
            name = obj.name,
            key = obj.id,
            pins = pins,
            w = rawChance > 0 and (rawChance / 10000) or 0.5,
          }
        end
      end
    end
  end

  local skinRefs = data.skin[itemId]
  if skinRefs then
    local seenNpcs = {}
    for npcStr, mapStr, chanceStr in skinRefs:gmatch("(%d+)%.(%d+)~?(%d*)") do
      local npcId = tonumber(npcStr)
      if tonumber(mapStr) == mapId and not seenNpcs[npcId] then
        seenNpcs[npcId] = true
        local beast = getBeast(npcId)
        local pins = beast and filterPinsByMap(beast.pins, mapId)
        if pins and #pins > 0 then
          local chance = tonumber(chanceStr)
          sources[#sources + 1] = {
            kind = "skin",
            name = beast.name,
            key = -npcId,
            npc = npcId,
            pins = pins,
            w = chance and (chance / 10000) or 1,
          }
        end
      end
    end
  end

  return sources
end

function Gather.Maps(itemId)
  local seenMaps, mapList = {}, {}
  local data = getGatherData()
  if not data then return mapList end

  local function addMap(mapId)
    if not seenMaps[mapId] then
      seenMaps[mapId] = true
      mapList[#mapList + 1] = mapId
    end
  end

  local nodeRefs = data.nodes[itemId]
  if nodeRefs then
    for ref in nodeRefs:gmatch("[^,]+") do
      local obj = getObject(tonumber(ref:match("^(%d+)")))
      if obj then
        for _, pin in ipairs(obj.pins) do addMap(pin.m) end
      end
    end
  end

  local skinRefs = data.skin[itemId]
  if skinRefs then
    for _, mapStr in skinRefs:gmatch("(%d+)%.(%d+)") do
      addMap(tonumber(mapStr))
    end
  end

  table.sort(mapList)
  return mapList
end

function Gather.Items(mapId)
  local data = getGatherData()
  local itemIds = {}
  if not data then return itemIds end

  for itemId in pairs(data.names) do
    if not mapId or #Gather.Sources(mapId, itemId) > 0 then
      itemIds[#itemIds + 1] = itemId
    end
  end
  return itemIds
end

function Gather.ItemName(itemId)
  local data = getGatherData()
  return data and data.names[itemId] or nil
end
