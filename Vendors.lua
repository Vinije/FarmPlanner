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

-- Yards between two map points, or nil when they are on different continents (or unknown).
function V.Distance(mapA, xa, ya, mapB, xb, yb)
  local ca, ax, ay = worldPos(mapA, xa, ya)
  local cb, bx, by = worldPos(mapB, xb, yb)
  if not ca or ca ~= cb then return nil end
  local dx, dy = ax - bx, ay - by
  return sqrt(dx * dx + dy * dy)
end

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
        best = { npc = npc, pin = pin, distance = d }
      end
    end
    rows[#rows + 1] = best
  end
  table.sort(rows, function(a, b)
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
