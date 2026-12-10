local ADDON, FP = ...

-- Everything around the item search: favourites and recent items, price comparison (farm or buy), item
-- tooltips, finding an item by name or link, and the slash commands.
local Plan = {}
FP.Plan = Plan

local Data, Planner = FP.Data, FP.Planner

local MAX_RECENT = 15

local function db()
  return FP.DB.Get()
end

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99FarmPlanner:|r " .. msg)
end
Plan.Say = chat

local function itemLabel(id)
  local name = Data.GetItemInfo(id, true) or (FP.Gather and FP.Gather.ItemName(id)) or ("item " .. id)
  return name
end

local function money(copper)
  return FP.Session.FormatMoney(copper)
end

-- ---------------------------------------------------------------------------
-- Favourites and recent items
-- ---------------------------------------------------------------------------
function Plan.IsFavorite(id)
  local f = db().favorites
  return f ~= nil and f[id] == true
end

function Plan.ToggleFavorite(id)
  local d = db()
  d.favorites = d.favorites or {}
  d.favorites[id] = (not d.favorites[id]) or nil
  return d.favorites[id] == true
end

function Plan.AddRecent(id)
  local d = db()
  d.recent = d.recent or {}
  for i = #d.recent, 1, -1 do
    if d.recent[i] == id then table.remove(d.recent, i) end
  end
  table.insert(d.recent, 1, id)
  while #d.recent > MAX_RECENT do table.remove(d.recent) end
end

function Plan.IsRecent(id)
  for _, r in ipairs(db().recent or {}) do
    if r == id then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Finding an item by name, link or id
-- ---------------------------------------------------------------------------
-- Returns the best match { id =, name = } and up to four other candidates.
function Plan.FindItem(text)
  text = (text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil, {} end
  local id = tonumber(text:match("|Hitem:(%d+)")) or tonumber(text:match("^item:(%d+)$")) or tonumber(text:match("^%d+$"))
  if id then
    return { id = id, name = itemLabel(id) }, {}
  end
  local q = text:lower()
  local exact, prefix, partial = nil, {}, {}
  for _, it in ipairs(Data.GetAllItems()) do
    if it.key == q then
      exact = exact or it
    elseif it.key:sub(1, #q) == q then
      prefix[#prefix + 1] = it
    elseif #partial < 5 and it.key:find(q, 1, true) then
      partial[#partial + 1] = it
    end
  end
  local pool = {}
  for _, it in ipairs(prefix) do pool[#pool + 1] = it end
  for _, it in ipairs(partial) do pool[#pool + 1] = it end
  local best = exact or pool[1]
  local others = {}
  for _, it in ipairs(pool) do
    if it ~= best and #others < 4 then others[#others + 1] = it end
  end
  return best, others
end

-- ---------------------------------------------------------------------------
-- Prices: Auctionator or TSM when installed, the vendor sell price otherwise
-- ---------------------------------------------------------------------------
-- Returns copper and a source label, or nil when no price is known.
function Plan.Price(itemId)
  local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
  if api and api.GetAuctionPriceByItemID then
    local ok, p = pcall(api.GetAuctionPriceByItemID, "FarmPlanner", itemId)
    if ok and type(p) == "number" and p > 0 then return p, "auction house (Auctionator)" end
  end
  if _G.TSM_API and _G.TSM_API.GetCustomPriceValue then
    local ok, p = pcall(_G.TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemId)
    if ok and type(p) == "number" and p > 0 then return p, "auction house (TSM)" end
  end
  local sell = FP.Session.SellPrice(itemId)
  if sell and sell > 0 then return sell, "vendor sell price" end
  return nil
end

-- Lines that compare farming an item against buying it; area is the selected drop or gather area.
function Plan.CompareLines(itemId, area)
  local lines = {}
  if not area or not area.perHour then return lines end
  local price, source = Plan.Price(itemId)
  local vendors = FP.Vendors and #FP.Vendors.Sellers(itemId) or 0
  lines[#lines + 1] = "|cffffd100Farm or buy?|r"
  if price then
    lines[#lines + 1] = string.format("%s: %s each. Farming here (~%.0f/h) is worth about %s per hour.",
      source:gsub("^%l", string.upper), money(price), area.perHour, money(price * area.perHour))
  else
    lines[#lines + 1] = "No price known; install Auctionator or TSM to see what farming is worth."
  end
  if vendors > 0 then
    lines[#lines + 1] = string.format("%d vendor(s) sell it: buying is instant, farming only pays if the item is cheaper to farm.", vendors)
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Item tooltips: "Farm here" for the best spot when it is already known; hold Shift to look it up
-- ---------------------------------------------------------------------------
local searching = false

local function tooltipLine(tt, id)
  if not Data.IsAvailable() or db().noTooltip then return end
  local best = Planner.SuggestCached(id)
  if best then
    tt:AddLine(string.format("|cff33ff99FarmPlanner:|r %s, ~%.0f/h (%.0f%% per kill)",
      best.zone.name, best.area.perHour, best.area.chance * 100))
    tt:Show()
  elseif best == nil and IsShiftKeyDown and IsShiftKeyDown() then
    if not searching then
      searching = true
      Planner.SuggestAsync(id, nil, function() searching = false end)
    end
    tt:AddLine("|cff33ff99FarmPlanner:|r searching... hover again in a moment.")
    tt:Show()
  end
end

local function hookTooltips()
  local tdp, enum = _G.TooltipDataProcessor, _G.Enum
  if tdp and tdp.AddTooltipPostCall and enum and enum.TooltipDataType then
    tdp.AddTooltipPostCall(enum.TooltipDataType.Item, function(tt, data)
      if tt == GameTooltip and data and data.id then tooltipLine(tt, data.id) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      if id then tooltipLine(tt, id) end
    end)
  end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_LOGIN")
  hookTooltips()
end)

-- ---------------------------------------------------------------------------
-- Slash commands handled here: /farm <item>, /farm go, /farm route, /farm next, /farm fav, ...
-- ---------------------------------------------------------------------------
local function withItem(text, fn)
  local item, others = Plan.FindItem(text)
  if not item then chat("no item matches \"" .. text .. "\".") return end
  if #others > 0 then
    local names = {}
    for _, o in ipairs(others) do names[#names + 1] = o.name end
    chat("using " .. item.name .. "; also matches: " .. table.concat(names, ", "))
  end
  fn(item)
end

-- Returns true when the command was handled.
function Plan.Slash(msg)
  local cmd, rest = msg:match("^(%S+)%s*(.-)$")
  cmd = cmd and cmd:lower()
  if cmd == "go" and rest ~= "" then
    Plan.Go(rest)
  elseif cmd == "route" and rest ~= "" then
    FP.Travel.Slash(rest)
  elseif cmd == "minimap" or cmd == "routeview" then
    FP.RouteView.Toggle()
  elseif cmd == "travel" then
    FP.UI.ShowTravel()
  elseif cmd == "next" then
    FP.Journey.Next()
  elseif cmd == "back" then
    FP.Journey.Prev()
  elseif cmd == "endtrip" or cmd == "stopjourney" then
    FP.Journey.Stop()
  elseif cmd == "journey" then
    FP.JourneyHud.Toggle()
  elseif cmd == "start" then
    FP.UI.StartSessionHere()
  elseif cmd == "tooltip" then
    db().noTooltip = not db().noTooltip or nil
    chat("item tooltip line " .. (db().noTooltip and "off." or "on."))
  elseif cmd == "fav" or cmd == "favorites" then
    if rest ~= "" then
      withItem(rest, function(it)
        chat(it.name .. (Plan.ToggleFavorite(it.id) and " added to favourites." or " removed from favourites."))
      end)
    else
      local names = {}
      for id in pairs(db().favorites or {}) do names[#names + 1] = itemLabel(id) end
      table.sort(names)
      chat(#names > 0 and ("favourites: " .. table.concat(names, ", ")) or "no favourites yet; use /farm fav <item>.")
    end
  elseif cmd == "recent" then
    local names = {}
    for _, id in ipairs(db().recent or {}) do names[#names + 1] = itemLabel(id) end
    chat(#names > 0 and ("recent: " .. table.concat(names, ", ")) or "no recent items yet.")
  else
    return false
  end
  return true
end

-- /farm go <item>: no window; find the most efficient place for the item and start a journey there.
function Plan.Go(text)
  withItem(text, function(item)
    chat("looking for the best place for " .. item.name .. "...")
    FP.Jobs.Run(function()
      local res = Planner.FindAnywhere(item.id, nil, db().filter or {})
      local best
      for _, a in ipairs(res.areas) do
        if a.kind ~= "vendor" and (not best or a.perHour > best.perHour) then best = a end
      end
      best = best or res.areas[1]
      if not best then chat("no known source for " .. item.name .. ".") return end
      FP.Plan.AddRecent(item.id)
      if best.kind ~= "vendor" then
        chat(string.format("%s: ~%.0f/h, %.0f%% per kill. The session starts when you arrive.", best.zoneName or "best area",
          best.perHour or 0, (best.chance or 0) * 100))
      end
      FP.Journey.StartFor(best, item)
    end, "Looking for the best place...")
  end)
end

-- /farm <item name or item link>: opens the window on that item, searching the whole world.
function Plan.Search(text)
  withItem(text, function(item) FP.UI.ShowItem(item) end)
end
