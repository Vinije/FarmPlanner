local ADDON, FP = ...

-- Drop evidence: what players really killed and looted, as numbers the rate calculation can add to the
-- player's own. Written by the player with /farm export, merged and shipped by tools/import_evidence.py.
local E = {}
FP.Export = E

local VERSION = "FPX1"
local function number(v) return tonumber(v) or 0 end

local function lookup(t, k)
  if type(t) ~= "table" then return nil end
  local v = t[k]
  if v == nil then v = t[tostring(k)] end
  return v
end

-- "FPX1;npc:kills:item.hits,item.hits;npc:kills:..." from LootInsight's recorded kills and drops. Only digits, ':',
-- ',', '.' and ';' are used, so it survives the saved-variables file unescaped.
function E.Build()
  local kills = _G.LootTooltipRetailNpcKills
  local out, mobs, drops = { VERSION }, 0, 0
  if type(kills) ~= "table" then return nil, 0, 0 end
  local ids = {}
  for npc, k in pairs(kills) do
    npc = tonumber(npc)
    if npc and number(k) > 0 then ids[#ids + 1] = npc end
  end
  table.sort(ids)
  for _, npc in ipairs(ids) do
    local k = math.floor(number(lookup(kills, npc)))
    local hits = {}
    local obs = lookup(_G.LootTooltipRetailObservedLoot, npc)
    if type(obs) == "table" then
      for item, h in pairs(obs) do
        if tonumber(item) and tonumber(h) then hits[tonumber(item)] = tonumber(h) end
      end
    end
    local per = lookup(_G.LootTooltipRetailNpcItemKills, npc)
    if type(per) == "table" then
      for item, h in pairs(per) do
        if tonumber(item) and tonumber(h) then hits[tonumber(item)] = tonumber(h) end
      end
    end
    local items = {}
    for item in pairs(hits) do items[#items + 1] = item end
    table.sort(items)
    local parts = {}
    for _, item in ipairs(items) do
      local h = math.min(math.floor(hits[item]), k)
      if h > 0 then parts[#parts + 1] = item .. "." .. h end
    end
    out[#out + 1] = npc .. ":" .. k .. ":" .. table.concat(parts, ",")
    mobs, drops = mobs + 1, drops + #parts
  end
  return table.concat(out, ";"), mobs, drops
end

-- /farm export: stores the evidence in the saved variables (written when you reload or log out).
function E.Run()
  local text, mobs, drops = E.Build()
  local say = function(s) DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. s) end
  if not text or mobs == 0 then
    say("nothing to export yet: LootInsight has no recorded kills.")
    return
  end
  FP.DB.Get().export = { at = time and time() or 0, text = text, mobs = mobs, drops = drops }
  say(string.format("exported %d mobs and %d drops. Type /reload (or log out) to write it to disk, then run tools/import_evidence.py.", mobs, drops))
end