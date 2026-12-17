local ADDON, FP = ...

-- Herb and ore nodes and skinnable beasts, from the bundled data (see tools/build_data.py).
-- Fishing is not covered: no data source maps fishing pools to the items they give.
local G = {}
FP.Gather = G

G.CATEGORIES = {
  { key = "herb", text = "Herbs" },
  { key = "ore", text = "Ore / mining" },
  { key = "skin", text = "Skinning" },
}

local function data()
  return FP.GatherData
end

function G.Available()
  return data() ~= nil
end

local objCache, beastCache = {}, {}

local function getObject(id)
  local c = objCache[id]
  if c then return c end
  local raw = data().objects[id]
  if not raw then return nil end
  local name, kind, spots = raw:match("^([^|]*)|([^|]*)|(.*)$")
  c = { id = id, name = name, kind = kind, pins = FP.Vendors.DecodeSpots(spots or "") }
  objCache[id] = c
  return c
end

local function getBeast(id)
  local c = beastCache[id]
  if c then return c end
  local raw = data().beasts[id]
  if not raw then return nil end
  local name, spots = raw:match("^([^|]*)|(.*)$")
  c = { id = id, name = name, pins = FP.Vendors.DecodeSpots(spots or "") }
  beastCache[id] = c
  return c
end

local function onMap(pins, mapId)
  local out = {}
  for _, p in ipairs(pins) do
    if p.m == mapId then out[#out + 1] = p end
  end
  return out
end

-- Categories an item belongs to: { herb = true, ore = true, skin = true }.
function G.Categories(itemId)
  local d = data()
  local cats = {}
  if not d then return cats end
  local nodes = d.nodes[itemId]
  if nodes then
    for ref in nodes:gmatch("[^,]+") do
      local o = getObject(tonumber(ref:match("^(%d+)")))
      if o then cats[o.kind] = true end
    end
  end
  if d.skin[itemId] then cats.skin = true end
  return cats
end

function G.HasCategory(itemId, key)
  return G.Categories(itemId)[key] == true
end

-- Sources of the item on one map: { {kind, name, w, pins, key, npc}, ... }.
-- w is the expected yield per point (a node's chance, 1 for a skinned beast).
function G.Sources(mapId, itemId)
  local d = data()
  local out = {}
  if not d then return out end

  local nodes = d.nodes[itemId]
  if nodes then
    for ref in nodes:gmatch("[^,]+") do
      local id, chance = ref:match("^(%d+)~(%d+)$")
      local o = id and getObject(tonumber(id))
      if o then
        local pins = onMap(o.pins, mapId)
        if #pins > 0 then
          local c = tonumber(chance) or 0
          out[#out + 1] = { kind = o.kind, name = o.name, key = o.id, pins = pins, w = c > 0 and c / 10000 or 0.5 }
        end
      end
    end
  end

  local skin = d.skin[itemId]
  if skin then
    local seen = {}
    for npcStr, map, chance in skin:gmatch("(%d+)%.(%d+)~?(%d*)") do
      local npc = tonumber(npcStr)
      if tonumber(map) == mapId and not seen[npc] then
        seen[npc] = true
        local b = getBeast(npc)
        local pins = b and onMap(b.pins, mapId)
        if pins and #pins > 0 then
          -- the share of skinnings that give the item (1 when the data has no figure)
          local w = tonumber(chance) and tonumber(chance) / 10000 or 1
          out[#out + 1] = { kind = "skin", name = b.name, key = -npc, npc = npc, pins = pins, w = w }
        end
      end
    end
  end
  return out
end

-- Zones (map ids) where the item can be gathered.
function G.Maps(itemId)
  local seen, list = {}, {}
  local d = data()
  if not d then return list end
  local function add(m)
    if not seen[m] then seen[m] = true; list[#list + 1] = m end
  end
  local nodes = d.nodes[itemId]
  if nodes then
    for ref in nodes:gmatch("[^,]+") do
      local o = getObject(tonumber(ref:match("^(%d+)")))
      if o then for _, p in ipairs(o.pins) do add(p.m) end end
    end
  end
  local skin = d.skin[itemId]
  if skin then
    for _, map in skin:gmatch("(%d+)%.(%d+)") do add(tonumber(map)) end
  end
  table.sort(list)
  return list
end

-- Item ids that can be gathered on the given map (nil = anywhere).
function G.Items(mapId)
  local d = data()
  local out = {}
  if not d then return out end
  for id in pairs(d.names) do
    if not mapId or #G.Sources(mapId, id) > 0 then out[#out + 1] = id end
  end
  return out
end

function G.ItemName(itemId)
  return data() and data().names[itemId] or nil
end
