local _, FP = ...

-- Drop evidence export: formats recorded kills and drops into a compact string for SavedVariables,
-- written by /farm export and merged offline by tools/import_evidence.py.
local Export = {}
FP.Export = Export

local FORMAT_VERSION = "FPX1"

local function toNumberOrZero(value)
  return tonumber(value) or 0
end

local function lookupById(tbl, key)
  if type(tbl) ~= "table" then return nil end
  local value = tbl[key]
  if value == nil then
    value = tbl[tostring(key)]
  end
  return value
end

-- Returns "FPX1;npc:kills:item.hits,item.hits;..." from LootInsight's recorded kills and drops.
-- Uses only digits, ':', ',', '.', and ';' so it survives SavedVariables unescaped.
function Export.Build()
  local killsByNpc = _G.LootTooltipRetailNpcKills
  local records, mobCount, dropCount = { FORMAT_VERSION }, 0, 0
  if type(killsByNpc) ~= "table" then return nil, 0, 0 end

  local npcIds = {}
  for npcKey, killCount in pairs(killsByNpc) do
    local npcId = tonumber(npcKey)
    if npcId and toNumberOrZero(killCount) > 0 then
      npcIds[#npcIds + 1] = npcId
    end
  end
  table.sort(npcIds)

  for _, npcId in ipairs(npcIds) do
    local totalKills = math.floor(toNumberOrZero(lookupById(killsByNpc, npcId)))
    local hitsByItem = {}

    local observed = lookupById(_G.LootTooltipRetailObservedLoot, npcId)
    if type(observed) == "table" then
      for itemKey, hitCount in pairs(observed) do
        local itemId, hits = tonumber(itemKey), tonumber(hitCount)
        if itemId and hits then hitsByItem[itemId] = hits end
      end
    end

    local perItemKills = lookupById(_G.LootTooltipRetailNpcItemKills, npcId)
    if type(perItemKills) == "table" then
      for itemKey, hitCount in pairs(perItemKills) do
        local itemId, hits = tonumber(itemKey), tonumber(hitCount)
        if itemId and hits then hitsByItem[itemId] = hits end
      end
    end

    local itemIds = {}
    for itemId in pairs(hitsByItem) do itemIds[#itemIds + 1] = itemId end
    table.sort(itemIds)

    local encodedItems = {}
    for _, itemId in ipairs(itemIds) do
      local clampedHits = math.min(math.floor(hitsByItem[itemId]), totalKills)
      if clampedHits > 0 then
        encodedItems[#encodedItems + 1] = itemId .. "." .. clampedHits
      end
    end

    records[#records + 1] = npcId .. ":" .. totalKills .. ":" .. table.concat(encodedItems, ",")
    mobCount = mobCount + 1
    dropCount = dropCount + #encodedItems
  end

  return table.concat(records, ";"), mobCount, dropCount
end

-- Stores the exported evidence string in SavedVariables (persisted on /reload or logout).
function Export.Run()
  local payload, mobCount, dropCount = Export.Build()
  local function printChat(message)
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
  end

  if not payload or mobCount == 0 then
    printChat("nothing to export yet: no recorded kills.")
    return
  end

  FP.DB.Get().export = {
    at = time and time() or 0,
    text = payload,
    mobs = mobCount,
    drops = dropCount,
  }
  printChat(string.format(
    "exported %d mobs and %d drops. Type /reload (or log out) to write it to disk, then run tools/import_evidence.py.",
    mobCount, dropCount
  ))
end
