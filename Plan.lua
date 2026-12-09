local ADDON, FP = ...

-- Everything that goes beyond a single search: favourites and recent items, the shopping list that finds
-- the one zone covering most of your needs, multi-stop itineraries, price comparison, item tooltips and
-- the item search used by the slash command.
local Plan = {}
FP.Plan = Plan

local Data, Planner = FP.Data, FP.Planner

local MAX_RECENT = 15

local function db()
  _G.FarmPlannerDB = _G.FarmPlannerDB or {}
  return _G.FarmPlannerDB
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
-- Itineraries: a list of stops with one waypoint at a time
-- ---------------------------------------------------------------------------
local trip = { stops = {}, index = 0 }
local watcher

local function stopTitle(stop)
  return stop.title or "stop"
end

local function goTo(i)
  local stop = trip.stops[i]
  if not stop then return end
  trip.index = i
  local method = FP.Map.Navigate(stop.area, stopTitle(stop))
  chat(string.format("stop %d/%d: %s%s", i, #trip.stops, stopTitle(stop),
    method and "" or " (no waypoint could be set; open the map)"))
  FP.Map.SetAreas(nil, { stop.area }, 1)
  stop.announced = false
end

function Plan.StartTrip(stops)
  trip.stops = stops
  trip.index = 0
  if #stops == 0 then return end
  goTo(1)
  if C_Timer and C_Timer.NewTicker and not watcher then
    watcher = C_Timer.NewTicker(2, function()
      local stop = trip.stops[trip.index]
      if stop and not stop.announced and FP.Session.HasArrived(stop.area) then
        stop.announced = true
        if trip.index < #trip.stops then
          chat("arrived. Type /farm next when you are done here.")
        else
          chat("arrived at the last stop.")
        end
      end
    end)
  end
end

function Plan.Next()
  if trip.index == 0 or trip.index >= #trip.stops then
    chat(#trip.stops == 0 and "no trip planned. Use /farm plan to build one from your shopping list." or "that was the last stop.")
    return
  end
  goTo(trip.index + 1)
end

function Plan.StopTrip()
  trip.stops, trip.index = {}, 0
  if watcher then watcher:Cancel(); watcher = nil end
end

-- Farm area -> nearest vendor -> ...: one farm stop followed by the nearest vendor that sells it.
function Plan.TripFor(itemId, area)
  local stops = {}
  if area and area.kind ~= "vendor" then
    stops[#stops + 1] = { area = area, title = string.format("Farm %s (~%.0f/h)", itemLabel(itemId), area.perHour or 0) }
  end
  local v = FP.Vendors and FP.Vendors.Nearest(itemId, 1)[1]
  if v then
    local p = v.pin
    stops[#stops + 1] = {
      area = { kind = "vendor", mapId = p.m, x = p.x, y = p.y, rx = 0.015, ry = 0.022, tx = p.x, ty = p.y, vendor = v.npc, label = v.npc.name },
      title = string.format("Sell/buy at %s", v.npc.name),
    }
  end
  return stops
end

-- ---------------------------------------------------------------------------
-- Shopping list
-- ---------------------------------------------------------------------------
function Plan.List()
  local d = db()
  d.needs = d.needs or {}
  return d.needs
end

function Plan.ListHas(id)
  for _, n in ipairs(Plan.List()) do
    if n == id then return true end
  end
  return false
end

function Plan.ListAdd(id)
  if Plan.ListHas(id) then return false end
  table.insert(Plan.List(), id)
  return true
end

function Plan.ListRemove(id)
  local list = Plan.List()
  for i = #list, 1, -1 do
    if list[i] == id then table.remove(list, i) return true end
  end
  return false
end

function Plan.ListClear()
  db().needs = {}
end

-- Picks the single zone from which most of the listed items can be farmed or gathered, breaking ties by
-- the combined items per hour. Runs time-sliced; onDone receives
-- { zone =, covered = { {id=, area=}, ... }, missing = { id, ... } } or nil when the list is empty.
function Plan.Optimize(onDone)
  local needs = Plan.List()
  if #needs == 0 then onDone(nil) return end
  local filter = db().filter or {}
  FP.Jobs.Run(function()
    local best
    for _, z in ipairs(Data.GetZones()) do
      local here = {}
      for _, it in ipairs(Data.GetZoneItems(z.id, filter)) do here[it.id] = true end
      local covered, total = {}, 0
      for _, id in ipairs(needs) do
        if here[id] then
          local drop = Planner.Find(z.id, id, nil, filter).areas[1]
          local gather = Planner.FindGather(z.id, id, nil, filter).areas[1]
          local a = drop
          if gather and (not a or gather.perHour > a.perHour) then a = gather end
          if a then
            local copy = {}
            for k, v in pairs(a) do copy[k] = v end
            copy.kind = copy.kind or "drop"
            covered[#covered + 1] = { id = id, area = copy }
            total = total + a.perHour
          end
        end
        FP.Jobs.Yield()
      end
      if #covered > 0 and (not best or #covered > #best.covered or (#covered == #best.covered and total > best.total)) then
        best = { zone = z, covered = covered, total = total }
      end
    end
    if not best then
      onDone({ covered = {}, missing = { unpack(needs) } })
      return
    end
    local got, missing = {}, {}
    for _, c in ipairs(best.covered) do got[c.id] = true end
    for _, id in ipairs(needs) do
      if not got[id] then missing[#missing + 1] = id end
    end
    best.missing = missing
    onDone(best)
  end)
end

-- Prints the plan and starts the trip: the best zone's areas, then the vendors for what is missing.
function Plan.Run()
  if #Plan.List() == 0 then
    chat("your shopping list is empty. Select an item in the window and press Add to list, or use /farm list add <item>.")
    return
  end
  chat("working out the best zone for your list...")
  Plan.Optimize(function(res)
    local stops = {}
    if res.zone then
      chat(string.format("best zone: |cffffd100%s|r covers %d of %d items.", res.zone.name, #res.covered, #Plan.List()))
      -- visit the areas in a nearest-neighbour order so the trip is a short loop
      local left = {}
      for _, c in ipairs(res.covered) do left[#left + 1] = c end
      local cx, cy
      while #left > 0 do
        local bi, bd = 1, math.huge
        for i, c in ipairs(left) do
          local d = cx and ((c.area.tx - cx) ^ 2 + (c.area.ty - cy) ^ 2) or -c.area.perHour
          if d < bd then bi, bd = i, d end
        end
        local c = table.remove(left, bi)
        cx, cy = c.area.tx, c.area.ty
        chat(string.format("  %s: ~%.0f/h", itemLabel(c.id), c.area.perHour))
        stops[#stops + 1] = { area = c.area, title = string.format("%s in %s (~%.0f/h)", itemLabel(c.id), res.zone.name, c.area.perHour) }
      end
    else
      chat("no zone found for these items (spawn data missing?).")
    end
    for _, id in ipairs(res.missing or {}) do
      local sug = Planner.Suggest(id)
      local v = FP.Vendors and FP.Vendors.Nearest(id, 1)[1]
      if v then
        local p = v.pin
        chat(string.format("  %s: not in this zone, buy it from %s.", itemLabel(id), v.npc.name))
        stops[#stops + 1] = {
          area = { kind = "vendor", mapId = p.m, x = p.x, y = p.y, rx = 0.015, ry = 0.022, tx = p.x, ty = p.y, vendor = v.npc, label = v.npc.name },
          title = string.format("Buy %s from %s", itemLabel(id), v.npc.name),
        }
      elseif sug then
        chat(string.format("  %s: not in this zone, best elsewhere: %s (~%.0f/h).", itemLabel(id), sug.zone.name, sug.area.perHour))
      else
        chat(string.format("  %s: no known source.", itemLabel(id)))
      end
    end
    if #stops > 0 then
      chat("heading to the first stop; type /farm next to continue.")
      Plan.StartTrip(stops)
    end
  end)
end

function Plan.PrintList()
  local list = Plan.List()
  if #list == 0 then chat("shopping list is empty.") return end
  chat("shopping list:")
  for i, id in ipairs(list) do chat(string.format("  %d. %s", i, itemLabel(id))) end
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
-- Slash commands handled here: /farm <item>, /farm list ..., /farm next, ...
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
  elseif cmd == "travel" then
    FP.UI.ShowTravel()
  elseif cmd == "next" then
    Plan.Next()
  elseif cmd == "endtrip" then
    Plan.StopTrip()
    chat("trip cancelled.")
  elseif cmd == "plan" then
    Plan.Run()
  elseif cmd == "tooltip" then
    db().noTooltip = not db().noTooltip or nil
    chat("item tooltip line " .. (db().noTooltip and "off." or "on."))
  elseif cmd == "list" then
    local sub, arg = rest:match("^(%S*)%s*(.-)$")
    sub = sub:lower()
    if sub == "add" and arg ~= "" then
      withItem(arg, function(it) chat(Plan.ListAdd(it.id) and ("added " .. it.name .. ".") or (it.name .. " is already on the list.")) end)
    elseif sub == "remove" and arg ~= "" then
      withItem(arg, function(it) chat(Plan.ListRemove(it.id) and ("removed " .. it.name .. ".") or (it.name .. " is not on the list.")) end)
    elseif sub == "clear" then
      Plan.ListClear()
      chat("shopping list cleared.")
    elseif sub == "plan" then
      Plan.Run()
    else
      Plan.PrintList()
    end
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

-- /farm go <item>: no window, just walk to the most efficient place for the item and start a session.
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
      local stops = Plan.TripFor(item.id, best)
      Plan.StartTrip(stops)
      if best.kind ~= "vendor" then
        FP.Session.Prepare(best, item.id, item.name)
        chat(string.format("%s: ~%.0f/h, %.0f%% per kill. Session starts when you arrive.", best.zoneName or "best area",
          best.perHour or 0, (best.chance or 0) * 100))
      end
    end)
  end)
end

-- /farm <item name or item link>: opens the window on that item, searching the whole world.
function Plan.Search(text)
  withItem(text, function(item) FP.UI.ShowItem(item) end)
end
