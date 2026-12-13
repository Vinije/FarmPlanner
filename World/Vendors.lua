local ADDON, FP = ...

local V = {}
FP.Vendors = V

local floor, sqrt = math.floor, math.sqrt

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local REV = {}
for i = 1, #B64 do REV[B64:byte(i)] = i - 1 end

local function dec2(s, pos)
  return REV[s:byte(pos)] * 64 + REV[s:byte(pos + 1)]
end

local function secret(v)
  return issecretvalue and issecretvalue(v)
end

local function data()
  return FP.VendorData
end

-- "map:xyxy;map:xyxy" with x and y as two base-64 characters in per-mille
local function decodeSpots(spots)
  local pins = {}
  for part in spots:gmatch("[^;]+") do
    local m, xy = part:match("^(%d+):([%w+/]*)$")
    m = tonumber(m)
    if m then
      for i = 1, #xy - 3, 4 do
        pins[#pins + 1] = { m = m, x = dec2(xy, i) / 1000, y = dec2(xy, i + 2) / 1000 }
      end
    end
  end
  return pins
end

local npcCache = {}

function V.GetNpc(npc)
  local c = npcCache[npc]
  if c then return c end
  local raw = data() and data().npcs[npc]
  if not raw then return nil end
  local name, side, spots = raw:match("^([^|]*)|([^|]*)|(.*)$")
  c = { id = npc, name = name, side = side ~= "" and side or nil, pins = decodeSpots(spots or "") }
  npcCache[npc] = c
  return c
end

function V.Available()
  return data() ~= nil
end

V.DecodeSpots = decodeSpots

function V.ItemName(itemId)
  return data() and data().names[itemId] or nil
end

-- { {id=, name=}, ... } of every item at least one vendor sells.
function V.AllItems()
  local out = {}
  local d = data()
  if not d then return out end
  for id, name in pairs(d.names) do out[#out + 1] = { id = id, name = name } end
  return out
end

local function playerSide()
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  if faction == "Alliance" then return "a" end
  if faction == "Horde" then return "h" end
  return nil
end

-- The shipped vendor lists come from the classic data, and nothing in them says how much a vendor stocks. Every
-- merchant window you open is recorded (V.RecordStock). V.Status(npc, item) is:
--   "confirmed"  the item was in the window;  count is how many were left, or -1 when the stock is unlimited
--   "out"        the window was seen without it: sold out (limited stock comes back later) or no longer sold
--   nil          the vendor was never checked
-- Vendors are never hidden because of this: limited stock reappears, so they are only ranked lower and labelled.
local function stock()
  local d = FP.DB.Get()
  d.vendorStock = d.vendorStock or {}
  return d.vendorStock
end

function V.Status(npcId, itemId)
  local s = stock()[npcId]
  if not s then return nil end
  local n = s.items[itemId]
  if n ~= nil then return "confirmed", n end
  return "out", nil, s.limited and s.limited[itemId] or false
end

-- Stores what a merchant sells. items is a list of item ids or { id, available } pairs (available is -1 for an
-- unlimited item); an empty window (not loaded yet) is ignored. Items seen with a limited count are remembered as
-- limited even after they sell out.
function V.RecordStock(npcId, items)
  if not npcId or not items or #items == 0 then return end
  local old = stock()[npcId]
  local set, limited = {}, old and old.limited or {}
  for _, it in ipairs(items) do
    local id, n
    if type(it) == "table" then id, n = it[1], it[2] else id = it end
    n = n or -1
    set[id] = n
    if n >= 0 then limited[id] = true end
  end
  stock()[npcId] = { at = time and time() or 0, items = set, limited = limited }
end

-- Vendors that sell the item and that your faction can use.
function V.Sellers(itemId)
  local d = data()
  local list = d and d.items[itemId]
  local out = {}
  if not list then return out end
  local mine = playerSide()
  for id in list:gmatch("%d+") do
    local npc = V.GetNpc(tonumber(id))
    if npc and #npc.pins > 0 and (not mine or not npc.side or npc.side == mine) then
      out[#out + 1] = npc
    end
  end
  return out
end

-- Player map and position (0..1), or nil when the game will not tell (instance, loading, secret values).
function V.PlayerPosition()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  if not map or secret(map) then return nil end
  local pos = C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  local x, y = pos:GetXY()
  if secret(x) or secret(y) then return nil end
  return map, x, y
end

local function worldPos(map, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not ok or not continent or not pos then return nil end
  local wx, wy = pos:GetXY()
  return continent, wx, wy
end

V.WorldPos = worldPos

-- The same point on another map of the same continent (a city map instead of the zone around it), as x, y in 0..1,
-- or nil when it is not on that map.
function V.ToMap(map, x, y, targetMap)
  if map == targetMap then return x, y end
  if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local continent, wx, wy = worldPos(map, x, y)
  if not continent then return nil end
  -- returns the map id, then the position
  local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), targetMap)
  if not ok or type(pos) ~= "table" or not pos.GetXY then return nil end
  local tx, ty = pos:GetXY()
  if not tx or secret(tx) or tx < 0 or tx > 1 or ty < 0 or ty > 1 then return nil end
  return tx, ty
end

-- Yards between two map points, or nil when they are on different continents (or unknown).
function V.Distance(mapA, xa, ya, mapB, xb, yb)
  local ca, ax, ay = worldPos(mapA, xa, ya)
  local cb, bx, by = worldPos(mapB, xb, yb)
  if not ca or ca ~= cb then return nil end
  local dx, dy = ax - bx, ay - by
  return sqrt(dx * dx + dy * dy)
end

local RANK = { confirmed = 1, [""] = 2, out = 3 }

-- Sellers of an item ordered by distance from the player: { {npc=, pin=, distance=}, ... }.
-- distance is nil for vendors on another continent; those come last, in the player's zone first.
function V.Nearest(itemId, limit)
  local pm, px, py = V.PlayerPosition()
  local rows = {}
  for _, npc in ipairs(V.Sellers(itemId)) do
    local best
    for _, pin in ipairs(npc.pins) do
      local d
      if pm then
        if pin.m == pm then
          -- same map: cheap and exact enough, falls back to the world position when available
          d = V.Distance(pm, px, py, pin.m, pin.x, pin.y)
          d = d or sqrt((pin.x - px) ^ 2 + (pin.y - py) ^ 2) * 1000
        else
          d = V.Distance(pm, px, py, pin.m, pin.x, pin.y)
        end
      end
      if not best or (d and (not best.distance or d < best.distance)) then
        local status, count, wasLimited = V.Status(npc.id, itemId)
        best = { npc = npc, pin = pin, distance = d, status = status, count = count, limited = wasLimited or (count or -1) >= 0 }
      end
    end
    rows[#rows + 1] = best
  end
  table.sort(rows, function(a, b)
    local ra, rb = RANK[a.status or ""], RANK[b.status or ""]
    if ra ~= rb then return ra < rb end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
    if a.distance and a.distance ~= b.distance then return a.distance < b.distance end
    if a.npc.name ~= b.npc.name then return a.npc.name < b.npc.name end
    return a.npc.id < b.npc.id
  end)
  if limit and #rows > limit then
    for i = #rows, limit + 1, -1 do rows[i] = nil end
  end
  return rows, pm
end

-- Reads the open merchant window and records it; says so when the vendor you were sent to does not sell the item.
local function npcFromGuid(guid)
  if type(guid) ~= "string" or secret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end

function V.ScanMerchant()
  if not (GetMerchantNumItems and GetMerchantItemLink and GetMerchantItemInfo and UnitGUID) then return end
  local npcId = npcFromGuid(UnitGUID("npc"))
  if not npcId then return end
  local items = {}
  for i = 1, GetMerchantNumItems() or 0 do
    local link = GetMerchantItemLink(i)
    if type(link) == "string" and not secret(link) then
      local id = tonumber(link:match("item:(%d+)"))
      if id then
        local available = select(5, GetMerchantItemInfo(i))
        items[#items + 1] = { id, tonumber(available) or -1 }
      end
    end
  end
  V.RecordStock(npcId, items)
  local j = FP.Journey and FP.Journey.Get()
  local want = j and j.item and j.area and j.area.vendor
  if want and want.id == npcId and V.Status(npcId, j.item.id) == "out" then
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. want.name .. " has no " .. j.item.name
      .. " right now: sold out (limited stock comes back later) or no longer sold. It is ranked lower; search again for the next vendor.")
    if FP.UI and FP.UI.frame and FP.UI.Recompute then FP.UI.Recompute() end
  end
end

local merchant = CreateFrame("Frame")
merchant:RegisterEvent("MERCHANT_SHOW")
merchant:RegisterEvent("MERCHANT_UPDATE")
merchant:SetScript("OnEvent", function() V.ScanMerchant() end)
