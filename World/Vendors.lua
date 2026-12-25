local _, FP = ...

-- Vendor lookup, coordinate decoding, distance calculations, and live merchant stock tracking.
local Vendors = {}
FP.Vendors = Vendors

local sqrt = math.sqrt
local BASE64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local BASE64_DECODE = {}
for i = 1, #BASE64_CHARS do
  BASE64_DECODE[BASE64_CHARS:byte(i)] = i - 1
end

local STATUS_RANK = { confirmed = 1, [""] = 2, out = 3 }
local npcCache = {}

local function decodeBase64Pair(encoded, pos)
  return BASE64_DECODE[encoded:byte(pos)] * 64 + BASE64_DECODE[encoded:byte(pos + 1)]
end

local function isSecretValue(value)
  return issecretvalue and issecretvalue(value)
end

local function getVendorData()
  return FP.VendorData
end

local function getStockStore()
  local db = FP.DB.Get()
  db.vendorStock = db.vendorStock or {}
  return db.vendorStock
end

-- Decodes "map:xyxy;map:xyxy" where x and y are two base-64 characters in per-mille.
local function decodeSpots(encodedSpots)
  local pins = {}
  for segment in encodedSpots:gmatch("[^;]+") do
    local mapStr, coords = segment:match("^(%d+):([%w+/]*)$")
    local mapId = tonumber(mapStr)
    if mapId then
      for i = 1, #coords - 3, 4 do
        pins[#pins + 1] = {
          m = mapId,
          x = decodeBase64Pair(coords, i) / 1000,
          y = decodeBase64Pair(coords, i + 2) / 1000,
        }
      end
    end
  end
  return pins
end

Vendors.DecodeSpots = decodeSpots

function Vendors.GetNpc(npcId)
  local cached = npcCache[npcId]
  if cached then return cached end

  local data = getVendorData()
  local raw = data and data.npcs[npcId]
  if raw then
    local name, side, encodedSpots = raw:match("^([^|]*)|([^|]*)|(.*)$")
    cached = {
      id = npcId,
      name = name,
      side = side ~= "" and side or nil,
      pins = decodeSpots(encodedSpots or ""),
    }
    npcCache[npcId] = cached
    return cached
  end

  -- Fallback: if missing from VendorData.npcs, check Data.GetNpc and only accept confirmed vendors with spots.
  local info = FP.Data and FP.Data.GetNpc and FP.Data.GetNpc(npcId)
  if info and info.vendor and info.spots then
    local pins = {}
    for mapId, pts in pairs(info.spots) do
      for _, pt in ipairs(pts) do
        pins[#pins + 1] = { m = mapId, x = pt.x, y = pt.y }
      end
    end
    if #pins > 0 then
      cached = {
        id = npcId,
        name = info.name,
        side = nil,
        pins = pins,
      }
      npcCache[npcId] = cached
      return cached
    end
  end

  return nil
end

function Vendors.Available()
  return getVendorData() ~= nil
end

function Vendors.ItemName(itemId)
  local data = getVendorData()
  return data and data.names[itemId] or nil
end

local function getPlayerSideCode()
  local faction = FP.Compat.GetFaction()
  if faction == "A" then return "a" end
  if faction == "H" then return "h" end
  return nil
end

function Vendors.Status(npcId, itemId)
  local record = getStockStore()[npcId]
  if not record then return nil end
  local count = record.items[itemId]
  if count ~= nil then return "confirmed", count end
  return "out", nil, (record.limited and record.limited[itemId]) or false
end

function Vendors.RecordStock(npcId, items)
  if not npcId or not items or #items == 0 then return end
  local store = getStockStore()
  local previous = store[npcId]
  local itemCounts = {}
  local limitedItems = previous and previous.limited or {}

  for _, entry in ipairs(items) do
    local itemId, available
    if type(entry) == "table" then
      itemId, available = entry[1], entry[2]
    else
      itemId = entry
    end
    available = available or -1
    itemCounts[itemId] = available
    if available >= 0 then
      limitedItems[itemId] = true
    end
  end

  store[npcId] = {
    at = time and time() or 0,
    items = itemCounts,
    limited = limitedItems,
  }
end

function Vendors.Sellers(itemId)
  local data = getVendorData()
  local rawList = data and data.items[itemId]
  local sellers = {}
  if not rawList then return sellers end

  local sideCode = getPlayerSideCode()
  for idStr in rawList:gmatch("%d+") do
    local npc = Vendors.GetNpc(tonumber(idStr))
    if npc and #npc.pins > 0 and (not sideCode or not npc.side or npc.side == sideCode) then
      sellers[#sellers + 1] = npc
    end
  end
  return sellers
end

function Vendors.PlayerPosition()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
  local mapId = C_Map.GetBestMapForUnit("player")
  if not mapId or isSecretValue(mapId) then return nil end
  local pos = C_Map.GetPlayerMapPosition(mapId, "player")
  if not pos then return nil end
  local x, y = pos:GetXY()
  if isSecretValue(x) or isSecretValue(y) then return nil end
  return mapId, x, y
end

local function getWorldPosition(mapId, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapId, CreateVector2D(x, y))
  if not ok or not continent or not pos then return nil end
  local wx, wy = pos:GetXY()
  return continent, wx, wy
end

Vendors.WorldPos = getWorldPosition

function Vendors.Distance(mapA, xA, yA, mapB, xB, yB)
  local contA, ax, ay = getWorldPosition(mapA, xA, yA)
  local contB, bx, by = getWorldPosition(mapB, xB, yB)
  if not contA or contA ~= contB then return nil end
  local dx, dy = ax - bx, ay - by
  return sqrt(dx * dx + dy * dy)
end

function Vendors.Nearest(itemId, limit)
  local playerMap, playerX, playerY = Vendors.PlayerPosition()
  local rows = {}

  for _, npc in ipairs(Vendors.Sellers(itemId)) do
    local best
    for _, pin in ipairs(npc.pins) do
      local distance
      if playerMap then
        distance = Vendors.Distance(playerMap, playerX, playerY, pin.m, pin.x, pin.y)
        if not distance and pin.m == playerMap then
          distance = sqrt((pin.x - playerX) ^ 2 + (pin.y - playerY) ^ 2) * 1000
        end
      end
      if not best or (distance and (not best.distance or distance < best.distance)) then
        local status, count, wasLimited = Vendors.Status(npc.id, itemId)
        best = {
          npc = npc,
          pin = pin,
          distance = distance,
          status = status,
          count = count,
          limited = wasLimited or (count or -1) >= 0,
        }
      end
    end
    rows[#rows + 1] = best
  end

  table.sort(rows, function(a, b)
    local rankA = STATUS_RANK[a.status or ""]
    local rankB = STATUS_RANK[b.status or ""]
    if rankA ~= rankB then return rankA < rankB end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
    if a.distance and a.distance ~= b.distance then return a.distance < b.distance end
    if a.npc.name ~= b.npc.name then return a.npc.name < b.npc.name end
    return a.npc.id < b.npc.id
  end)

  if limit and #rows > limit then
    for i = #rows, limit + 1, -1 do rows[i] = nil end
  end
  return rows, playerMap
end

local function extractNpcIdFromGuid(guid)
  if type(guid) ~= "string" or isSecretValue(guid) then return nil end
  local kind, _, _, _, _, idStr = strsplit("-", guid)
  if kind ~= "Creature" then return nil end
  return tonumber(idStr)
end

function Vendors.ScanMerchant()
  if not (GetMerchantNumItems and GetMerchantItemLink and GetMerchantItemInfo and UnitGUID) then return end
  local npcId = extractNpcIdFromGuid(UnitGUID("npc"))
  if not npcId then return end

  local items = {}
  for i = 1, GetMerchantNumItems() or 0 do
    local link = GetMerchantItemLink(i)
    if type(link) == "string" and not isSecretValue(link) then
      local itemId = tonumber(link:match("item:(%d+)"))
      if itemId then
        local available = select(5, GetMerchantItemInfo(i))
        items[#items + 1] = { itemId, tonumber(available) or -1 }
      end
    end
  end

  Vendors.RecordStock(npcId, items)

  local navTarget = FP.Nav and FP.Nav.target
  local targetVendor = navTarget and navTarget.item and navTarget.area and navTarget.area.vendor
  if targetVendor and targetVendor.id == npcId and Vendors.Status(npcId, navTarget.item.id) == "out" then
    DEFAULT_CHAT_FRAME:AddMessage(
      FP.PREFIX .. targetVendor.name .. " has no " .. navTarget.item.name
        .. " right now: sold out (limited stock comes back later) or no longer sold. It is ranked lower; search again for the next vendor."
    )
    if FP.UI and FP.UI.frame and FP.UI.Recompute then FP.UI.Recompute() end
  end
end

local merchantFrame = CreateFrame("Frame")
merchantFrame:RegisterEvent("MERCHANT_SHOW")
merchantFrame:RegisterEvent("MERCHANT_UPDATE")
merchantFrame:SetScript("OnEvent", function() Vendors.ScanMerchant() end)
