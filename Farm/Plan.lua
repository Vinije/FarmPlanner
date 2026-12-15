local ADDON, FP = ...

-- Everything around the item search: favourites and recent items, shopping list, price comparison (farm or buy),
-- item tooltips, crafting frame hooks, finding an item by name or link, and the slash commands.
local Plan = {}
FP.Plan = Plan

local Data, Planner = FP.Data, FP.Planner

local MAX_RECENT = 15

local function db()
  return FP.DB.Get()
end

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. msg)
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
-- Shopping list: { [itemId] = targetCount }
-- ---------------------------------------------------------------------------
function Plan.AddNeed(itemId, count)
  itemId = tonumber(itemId)
  count = math.max(1, math.floor(tonumber(count) or 1))
  if not itemId then return end
  local d = db()
  d.shoppingList = d.shoppingList or {}
  d.shoppingList[itemId] = (d.shoppingList[itemId] or 0) + count
end

function Plan.SetNeed(itemId, count)
  itemId = tonumber(itemId)
  if not itemId then return end
  local d = db()
  d.shoppingList = d.shoppingList or {}
  if not count or count <= 0 then
    d.shoppingList[itemId] = nil
  else
    d.shoppingList[itemId] = math.floor(count)
  end
end

function Plan.RemoveNeed(itemId)
  Plan.SetNeed(itemId, nil)
end

function Plan.ClearNeeds()
  db().shoppingList = {}
end

function Plan.NeedTarget(itemId)
  local list = db().shoppingList
  return list and list[itemId] or nil
end

function Plan.OwnedCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then
    return _G.C_Item.GetItemCount(itemId, true) or 0
  end
  if _G.GetItemCount then
    return _G.GetItemCount(itemId, true) or 0
  end
  return 0
end

-- Returns { { id=, name=, target=, owned=, remaining= }, ... } sorted by name.
function Plan.Needs(onlyMissing)
  local out = {}
  for id, target in pairs(db().shoppingList or {}) do
    local owned = Plan.OwnedCount(id)
    local rem = math.max(0, target - owned)
    if not onlyMissing or rem > 0 then
      out[#out + 1] = {
        id = id,
        name = itemLabel(id),
        target = target,
        owned = owned,
        remaining = rem,
      }
    end
  end
  table.sort(out, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return out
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
-- Prices: Auctionator or TSM when installed, then the bundled auction house snapshot, then the vendor sell price
-- ---------------------------------------------------------------------------
local function bundledPrice(itemId)
  local md = FP.MarketData
  if not md then return nil end
  local region = (_G.GetCVar and tostring(_G.GetCVar("portal") or "") or ""):lower()
  local r = md[region] or md.eu
  local p = r and r.p[itemId]
  if p and p > 0 then return p, "auction house snapshot, " .. (md[region] and region or "eu"):upper() end
end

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
  local ah, label = bundledPrice(itemId)
  -- Whatever the auction house says, the vendor always pays the sell price.
  if ah and (not sell or ah >= sell) then return ah, label end
  if sell and sell > 0 then return sell, "vendor sell price" end
  return nil
end

-- ---------------------------------------------------------------------------
-- Recipes: what makes an item and what it costs to craft
-- ---------------------------------------------------------------------------
-- Returns { { spell=, profession=, name=, skill=, count=, reagents = { {id=, n=}, ... } }, ... } for an item.
function Plan.Recipes(itemId)
  local raw = FP.RecipeData and FP.RecipeData[itemId]
  local out = {}
  if not raw then return out end
  for row in raw:gmatch("[^;]+") do
local spell, prof, name, skill, _, count, reag = row:match("^(%d+)|([^|]*)|([^|]*)|(%d+)|(%d+)|(%d+)|(.*)$")
    if spell then
      local reagents = {}
      for id, n in reag:gmatch("(%d+):(%d+)") do reagents[#reagents + 1] = { id = tonumber(id), n = tonumber(n) } end
      out[#out + 1] = { spell = tonumber(spell), profession = prof, name = name, skill = tonumber(skill),
        count = math.max(1, tonumber(count)), reagents = reagents }
    end
  end
  return out
end

-- Cheapest known cost of crafting one item from priced reagents: copper, recipe. nil when a reagent has no price.
function Plan.CraftCost(itemId)
  local best, bestRecipe
  for _, r in ipairs(Plan.Recipes(itemId)) do
    local total = 0
    for _, re in ipairs(r.reagents) do
      local p = Plan.Price(re.id)
      if not p then total = nil break end
      total = total + p * re.n
    end
    if total then
      total = total / r.count
      if not best or total < best then best, bestRecipe = total, r end
    end
  end
  return best, bestRecipe
end

-- Adds the reagents for crafting `count` of an item to the shopping list. Returns the recipe, or nil.
function Plan.AddRecipeNeeds(itemId, count)
  local recipes = Plan.Recipes(itemId)
  if #recipes == 0 then return nil end
  local _, recipe = Plan.CraftCost(itemId)
  recipe = recipe or recipes[1]
  local crafts = math.ceil(math.max(1, count or 1) / recipe.count)
  for _, re in ipairs(recipe.reagents) do Plan.AddNeed(re.id, re.n * crafts) end
  return recipe, crafts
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
    lines[#lines + 1] = "No price known for this item."
  end
  local craft, recipe = Plan.CraftCost(itemId)
  if craft then
    lines[#lines + 1] = string.format("Crafting (%s) costs about %s each from auction house reagents%s.",
      recipe.profession, money(math.floor(craft)),
      (price and craft < price) and ", cheaper than buying" or "")
  end
  if vendors > 0 then
    lines[#lines + 1] = string.format("%d vendor(s) sell it: buying is instant, farming only pays if the item is cheaper to farm.", vendors)
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Item tooltips & Crafting window hooks
-- ---------------------------------------------------------------------------
local searching = false

local function tooltipLine(tt, id)
  if not Data.IsAvailable() or db().noTooltip then return end
  local best = Planner.SuggestCached(id)
  if best then
    tt:AddLine(string.format(FP.PREFIX .. "%s, ~%.0f/h (%.0f%% per kill)",
      best.zone.name, best.area.perHour, best.area.chance * 100))
    tt:Show()
  elseif best == nil and IsShiftKeyDown and IsShiftKeyDown() then
    if not searching then
      searching = true
      Planner.SuggestAsync(id, nil, function() searching = false end)
    end
    tt:AddLine(FP.PREFIX .. "searching... hover again in a moment.")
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

local function hookCraftingFrames()
  local function attachButton(frameName, getSelection, getNumReagents, getReagentInfo, getReagentLink)
    local parent = _G[frameName]
    if not parent or parent._fpFarmBtn then return end
    local btn = FP.Widgets and FP.Widgets.NewButton(parent) or CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(84, 20)
    btn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -36, -42)
    btn:SetText("Farm Mats")
    btn:SetScript("OnClick", function()
      local idx = getSelection and getSelection()
      if not idx or idx <= 0 then return end
      local added = 0
      for i = 1, (getNumReagents(idx) or 0) do
        local _, _, reqCount, playerCount = getReagentInfo(idx, i)
        local link = getReagentLink(idx, i)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id and reqCount then
          local owned = playerCount or Plan.OwnedCount(id)
          local missing = reqCount - owned
          if missing > 0 then
            Plan.AddNeed(id, missing)
            added = added + 1
          end
        end
      end
      if added > 0 then
        chat(string.format("added %d missing reagent(s) to your shopping list. Use /farm list to see overlapping zones.", added))
        if FP.UI and FP.UI.ShowShoppingList then FP.UI.ShowShoppingList() end
      else
        chat("you already have all reagents for this recipe!")
      end
    end)
    parent._fpFarmBtn = btn
  end

  local f = CreateFrame("Frame")
  f:RegisterEvent("TRADE_SKILL_SHOW")
  f:RegisterEvent("CRAFT_SHOW")
  f:SetScript("OnEvent", function(_, event)
    if event == "TRADE_SKILL_SHOW" then
      attachButton("TradeSkillFrame", _G.GetTradeSkillSelectionIndex, _G.GetTradeSkillNumReagents,
        _G.GetTradeSkillReagentInfo, _G.GetTradeSkillReagentItemLink)
    elseif event == "CRAFT_SHOW" then
      attachButton("CraftFrame", _G.GetCraftSelectionIndex, _G.GetCraftNumReagents,
        _G.GetCraftReagentInfo, _G.GetCraftReagentItemLink)
    end
  end)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_LOGIN")
  hookTooltips()
  hookCraftingFrames()
end)

-- ---------------------------------------------------------------------------
-- Slash commands handled here: /farm <item>, /farm go, /farm fav, /farm need, /farm list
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
  elseif cmd == "minimap" or cmd == "routeview" then
    FP.RouteView.Toggle()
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
  elseif cmd == "need" and rest ~= "" then
    local qty, itemText = rest:match("^(%d+)%s+(.+)$")
    if not qty then qty, itemText = 1, rest end
    withItem(itemText, function(it)
      Plan.AddNeed(it.id, tonumber(qty))
      chat(string.format("added %dx %s to shopping list (have %d/%d).",
        tonumber(qty), it.name, Plan.OwnedCount(it.id), Plan.NeedTarget(it.id)))
    end)
  elseif cmd == "craft" and rest ~= "" then
    local qty, itemText = rest:match("^(%d+)%s+(.+)$")
    if not qty then qty, itemText = 1, rest end
    withItem(itemText, function(it)
      local recipe, crafts = Plan.AddRecipeNeeds(it.id, tonumber(qty))
      if not recipe then
        chat("no known recipe makes " .. it.name .. ".")
        return
      end
      chat(string.format("added the reagents for %d craft(s) of %s (%s) to your shopping list. See /farm list.",
        crafts, recipe.name, recipe.profession))
    end)
  elseif cmd == "list" then
    if rest:lower() == "clear" then
      Plan.ClearNeeds()
      chat("shopping list cleared.")
    else
      local needs = Plan.Needs(false)
      if #needs == 0 then
        chat("shopping list is empty. Use /farm need <count> <item> or click 'Farm Mats' in a profession window.")
      else
        for _, n in ipairs(needs) do
          chat(string.format("  %s: %d / %d", n.name, n.owned, n.target))
        end
      end
    end
  else
    return false
  end
  return true
end

-- /farm go <item>: no window; find the most efficient place for the item and navigate there.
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
      FP.Nav.Start(best, item)
    end, "Looking for the best place...")
  end)
end

-- /farm <item name or item link>: opens the window on that item, searching the whole world.
function Plan.Search(text)
  withItem(text, function(item) FP.UI.ShowItem(item) end)
end