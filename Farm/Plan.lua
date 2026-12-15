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
-- Farm lists: named lists of items with a target count each. One list is active: the slash commands, the profession
-- window button and the session goals all work on it.
--   db().farmLists = { { id =, name =, fav =, items = { [itemId] = targetCount } }, ... }, db().activeList = id
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
function Plan.Lists()
  return db().farmLists
end

function Plan.GetList(id)
  for _, l in ipairs(db().farmLists) do
    if l.id == id then return l end
  end
end

local function uniqueName(name, except)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then name = "Farm list" end
  local taken, n, candidate = {}, 1, name
  for _, l in ipairs(db().farmLists) do
    if l ~= except then taken[l.name:lower()] = true end
  end
  while taken[candidate:lower()] do
    n = n + 1
    candidate = string.format("%s %d", name, n)
  end
  return candidate
end

-- Creates an empty list (a repeated name gets a number) and returns it.
function Plan.NewList(name)
  local d = db()
  local id = 0
  for _, l in ipairs(d.farmLists) do id = math.max(id, l.id) end
  local list = { id = id + 1, name = uniqueName(name), items = {} }
  d.farmLists[#d.farmLists + 1] = list
  d.activeList = d.activeList or list.id
  return list
end

-- The list the commands work on; one is created when there is none.
function Plan.ActiveList()
  local d = db()
  local list = d.activeList and Plan.GetList(d.activeList)
  if not list then
    list = d.farmLists[1] or Plan.NewList("Farm list")
    d.activeList = list.id
  end
  return list
end

function Plan.SetActive(id)
  if Plan.GetList(id) then db().activeList = id end
end

function Plan.RenameList(id, name)
  local list = Plan.GetList(id)
  if list then list.name = uniqueName(name, list) end
  return list
end

function Plan.ToggleListFavorite(id)
  local list = Plan.GetList(id)
  if not list then return false end
  list.fav = not list.fav or nil
  return list.fav == true
end

function Plan.DeleteList(id)
  local d = db()
  for i, l in ipairs(d.farmLists) do
    if l.id == id then table.remove(d.farmLists, i) break end
  end
  if d.activeList == id then d.activeList = nil end
end

-- Lists whose name, or an item in them, contains the text; favourites first, then by name.
function Plan.SearchLists(text)
  text = (text or ""):lower()
  local out = {}
  for _, l in ipairs(db().farmLists) do
    local hit = text == "" or l.name:lower():find(text, 1, true) ~= nil
    if not hit then
      for id in pairs(l.items) do
        if itemLabel(id):lower():find(text, 1, true) then hit = true break end
      end
    end
    if hit then out[#out + 1] = l end
  end
  table.sort(out, function(a, b)
    if (a.fav == true) ~= (b.fav == true) then return a.fav == true end
    if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
    return a.id < b.id
  end)
  return out
end

function Plan.ListSize(list)
  local n = 0
  for _ in pairs(list.items) do n = n + 1 end
  return n
end

function Plan.AddNeed(itemId, count)
  itemId = tonumber(itemId)
  count = math.max(1, math.floor(tonumber(count) or 1))
  if not itemId then return end
  local items = Plan.ActiveList().items
  items[itemId] = (items[itemId] or 0) + count
end

function Plan.SetNeed(itemId, count)
  itemId = tonumber(itemId)
  if not itemId then return end
  local items = Plan.ActiveList().items
  if not count or count <= 0 then
    items[itemId] = nil
  else
    items[itemId] = math.floor(count)
  end
end

function Plan.RemoveNeed(itemId)
  Plan.SetNeed(itemId, nil)
end

function Plan.ClearNeeds()
  Plan.ActiveList().items = {}
end

function Plan.NeedTarget(itemId)
  return Plan.ActiveList().items[itemId]
end

-- Bags only: items in the bank do not count as owned until they are picked up.
function Plan.OwnedCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then
    return _G.C_Item.GetItemCount(itemId, false) or 0
  end
  if _G.GetItemCount then
    return _G.GetItemCount(itemId, false) or 0
  end
  return 0
end
Plan.BagCount = Plan.OwnedCount

-- Bags plus bank, used only to hint that mats are waiting in the bank.
function Plan.TotalCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then
    return _G.C_Item.GetItemCount(itemId, true) or 0
  end
  if _G.GetItemCount then
    return _G.GetItemCount(itemId, true) or 0
  end
  return 0
end

-- Returns { { id=, name=, target=, owned=, remaining= }, ... } sorted by name.
function Plan.Needs(onlyMissing, list)
  local out = {}
  for id, target in pairs((list or Plan.ActiveList()).items) do
    local owned = Plan.OwnedCount(id)
    local rem = math.max(0, target - owned)
    if not onlyMissing or rem > 0 then
      out[#out + 1] = {
        id = id,
        name = itemLabel(id),
        target = target,
        owned = owned,
        remaining = rem,
        banked = math.max(0, Plan.TotalCount(id) - owned),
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

-- Asks how many crafts to gather mats for, then calls onDone(crafts). Without popups (tests) it assumes 1.
local pendingCrafts
local function askCrafts(recipeName, onDone)
  if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then return onDone(1) end
  pendingCrafts = onDone
  local function accept(box)
    local n = math.floor(tonumber(box and box:GetText()) or 0)
    local cb = pendingCrafts
    pendingCrafts = nil
    if cb and n >= 1 then cb(math.min(n, 9999)) end
  end
  local function editBox(self) return self.editBox or self.EditBox end
  _G.StaticPopupDialogs["FARMPLANNER_CRAFTS"] = {
    text = "How many crafts do you want to gather mats for?",
    button1 = _G.ACCEPT or "OK",
    button2 = _G.CANCEL or "Cancel",
    hasEditBox = true,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
      local box = editBox(self)
      if box then box:SetText("1") box:HighlightText() box:SetFocus() end
    end,
    OnAccept = function(self) accept(editBox(self)) end,
    EditBoxOnEnterPressed = function(box)
      accept(box)
      local parent = box:GetParent()
      if parent and parent.Hide then parent:Hide() end
    end,
    EditBoxOnEscapePressed = function(box)
      pendingCrafts = nil
      local parent = box:GetParent()
      if parent and parent.Hide then parent:Hide() end
    end,
  }
  _G.StaticPopup_Show("FARMPLANNER_CRAFTS")
end

local function hookCraftingFrames()
  Plan.craftButtons = {}
  local function attachButtons(frameName, getSelection, getNumReagents, getReagentInfo, getReagentLink, getName)
    local parent = _G[frameName]
    if not parent or parent._fpFarmBtn then return end

    -- Adds the reagents still missing for the selected recipe to the active list; returns how many were added.
    local function addMissing(crafts)
      crafts = crafts or 1
      local idx = getSelection and getSelection()
      if not idx or idx <= 0 then return nil end
      local added = 0
      local banked = 0
      for i = 1, (getNumReagents(idx) or 0) do
        local _, _, reqCount, playerCount = getReagentInfo(idx, i)
        local link = getReagentLink(idx, i)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id and reqCount then
          local need = reqCount * crafts
          local owned = playerCount or Plan.BagCount(id)
          local missing = need - owned
          if missing > 0 then
            Plan.AddNeed(id, missing)
            added = added + 1
            if Plan.TotalCount(id) >= need then banked = banked + 1 end
          end
        end
      end
      return added, idx, banked
    end

    local function finish(added, listName, banked)
      if banked and banked > 0 then
        chat(string.format("%d of them are already in your bank - pick them up to complete those steps.", banked))
      end
      if added > 0 then
        chat(string.format("added %d missing reagent(s) to \"%s\". Planning it in the farm window.", added, listName))
        if FP.UI and FP.UI.ShowShoppingList then FP.UI.ShowShoppingList() end
      else
        chat("you already have all reagents for this recipe!")
      end
    end

    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(84, 22)
    btn:SetFrameStrata("HIGH")
    btn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -36, frameName == "ProfessionsFrame" and -8 or -42)
    btn:SetText("Farm Mats")
    btn:SetScript("OnClick", function()
      local idx = getSelection and getSelection()
      if not idx or idx <= 0 then return end
      askCrafts(getName and getName(idx), function(crafts)
        local added, _, banked = addMissing(crafts)
        if added then finish(added, Plan.ActiveList().name, banked) end
      end)
    end)
    parent._fpFarmBtn = btn
    Plan.craftButtons[frameName] = btn
    btn:SetFrameLevel(parent:GetFrameLevel() + 50)
    if FP.Widgets and FP.Widgets.Tip then
      FP.Widgets.Tip(btn, "Adds the reagents you are missing for the selected recipe to your active farm list and plans it.")
    end

    -- the same, into a new list named after the recipe
    local newBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    newBtn:SetSize(84, 22)
    newBtn:SetFrameStrata("HIGH")
    newBtn:SetPoint("RIGHT", btn, "LEFT", -4, 0)
    newBtn:SetText("New list")
    newBtn:SetScript("OnClick", function()
      local idx = getSelection and getSelection()
      if not idx or idx <= 0 then return end
      local name = getName and getName(idx)
      askCrafts(name, function(crafts)
        local previous = db().activeList
        local list = Plan.NewList(name and ("Craft " .. name) or "Crafting list")
        Plan.SetActive(list.id)
        local added, _, banked = addMissing(crafts)
        if added and added > 0 then
          finish(added, list.name, banked)
        else
          Plan.DeleteList(list.id)
          if previous then Plan.SetActive(previous) end
          chat("you already have all reagents for this recipe!")
        end
      end)
    end)
    if FP.Widgets and FP.Widgets.Tip then
      FP.Widgets.Tip(newBtn, "Creates a new farm list with the reagents you are missing for the selected recipe, and plans it.")
    end
    newBtn:SetFrameLevel(parent:GetFrameLevel() + 50)
    parent._fpNewListBtn = newBtn
  end

  -- The newer professions window (ProfessionsFrame): recipes come from C_TradeSkillUI schematics.
  local function recipeReagents(recipeId)
    local out = {}
    local T = _G.C_TradeSkillUI
    local schematic = T and T.GetRecipeSchematic and T.GetRecipeSchematic(recipeId, false)
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
      local first = slot.reagents and slot.reagents[1]
      if first and first.itemID and (slot.quantityRequired or 0) > 0 then
        out[#out + 1] = { id = first.itemID, n = slot.quantityRequired }
      end
    end
    return out
  end
  local function professionsSelection()
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
    return info and info.recipeID
  end
  local function attachProfessions()
    attachButtons("ProfessionsFrame", professionsSelection,
      function(id) return #recipeReagents(id) end,
      function(id, i)
        local r = recipeReagents(id)[i]
        return nil, nil, r and r.n
      end,
      function(id, i)
        local r = recipeReagents(id)[i]
        return r and ("item:" .. r.id)
      end,
      function(id)
        local info = _G.C_TradeSkillUI.GetRecipeInfo and _G.C_TradeSkillUI.GetRecipeInfo(id)
        return info and info.name
      end)
  end

  local f = CreateFrame("Frame")
  for _, ev in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "ADDON_LOADED", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    pcall(f.RegisterEvent, f, ev)
  end
  f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
      if type(name) == "string" and (name:find("Profession") or name:find("TradeSkill")) then
        attachProfessions()
        if _G.C_Timer then _G.C_Timer.After(0, attachProfessions) end
      end
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
      attachProfessions()
    elseif event == "TRADE_SKILL_SHOW" then
      attachButtons("TradeSkillFrame", _G.GetTradeSkillSelectionIndex, _G.GetTradeSkillNumReagents,
        _G.GetTradeSkillReagentInfo, _G.GetTradeSkillReagentItemLink, function(i) return _G.GetTradeSkillInfo and (_G.GetTradeSkillInfo(i)) end)
      attachProfessions()
      if _G.C_Timer then _G.C_Timer.After(0.2, attachProfessions) end
    elseif event == "CRAFT_SHOW" then
      attachButtons("CraftFrame", _G.GetCraftSelectionIndex, _G.GetCraftNumReagents,
        _G.GetCraftReagentInfo, _G.GetCraftReagentItemLink, function(i) return _G.GetCraftInfo and (_G.GetCraftInfo(i)) end)
    end
  end)
  Plan.ProfessionsReagents = function()
    local id = professionsSelection()
    return id and recipeReagents(id)
  end
  Plan.AttachProfessions = function()
    local ok, err = pcall(attachProfessions)
    Plan.attachError = not ok and err or nil
    return Plan.attachError
  end
  Plan.AttachProfessions()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_LOGIN")
  local ok, err = pcall(hookTooltips)
  if not ok then Plan.hookError = "tooltips: " .. tostring(err) end
  ok, err = pcall(hookCraftingFrames)
  if not ok then Plan.hookError = "crafting: " .. tostring(err) end
end)

-- ---------------------------------------------------------------------------
-- Slash commands handled here: /farm <item>, /farm go, /farm fav, /farm need, /farm list, /farm lists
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
  elseif cmd == "profdebug" then
    local G = _G
    chat(string.format("ProfessionsFrame=%s CraftingPage=%s TradeSkillFrame=%s CraftFrame=%s C_TradeSkillUI.GetRecipeSchematic=%s",
      tostring(G.ProfessionsFrame ~= nil), tostring(G.ProfessionsFrame and G.ProfessionsFrame.CraftingPage ~= nil),
      tostring(G.TradeSkillFrame ~= nil), tostring(G.CraftFrame ~= nil),
      tostring(G.C_TradeSkillUI and G.C_TradeSkillUI.GetRecipeSchematic ~= nil)))
    chat("hook error: " .. tostring(Plan.hookError or "none"))
    local sel = Plan.ProfessionsReagents and Plan.ProfessionsReagents()
    for _, r in ipairs(sel or {}) do chat(string.format("reagent %s x%s owned=%s", tostring(r.id), tostring(r.n), tostring(Plan.OwnedCount(r.id)))) end
    chat("attach: " .. (Plan.AttachProfessions and tostring(Plan.AttachProfessions() or "no error") or "hook never registered"))
    local b = Plan.craftButtons and Plan.craftButtons.ProfessionsFrame
    chat("button: " .. tostring(b ~= nil) .. (b and string.format(" shown=%s visible=%s w=%s", tostring(b:IsShown()), tostring(b:IsVisible()), tostring(b:GetWidth())) or ""))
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
      chat(string.format("added %dx %s to your farm list (have %d/%d).",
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
      chat(string.format("added the reagents for %d craft(s) of %s (%s) to your farm list. See /farm list.",
        crafts, recipe.name, recipe.profession))
    end)
  elseif cmd == "lists" then
    FP.UI.ShowLists()
  elseif cmd == "list" then
    local sub, arg = rest:match("^(%S+)%s*(.-)$")
    sub = sub and sub:lower()
    local function named(text)
      local l = text ~= "" and Plan.SearchLists(text)[1]
      if not l then chat("no farm list matches \"" .. text .. "\".") end
      return l
    end
    if sub == "clear" then
      Plan.ClearNeeds()
      chat("farm list \"" .. Plan.ActiveList().name .. "\" cleared.")
    elseif sub == "new" then
      local l = Plan.NewList(arg)
      Plan.SetActive(l.id)
      chat("created the farm list \"" .. l.name .. "\" and made it the active one.")
    elseif sub == "use" then
      local l = named(arg)
      if l then Plan.SetActive(l.id) chat("active farm list: " .. l.name .. ".") end
    elseif sub == "delete" then
      local l = named(arg)
      if l then Plan.DeleteList(l.id) chat("deleted the farm list \"" .. l.name .. "\".") end
    elseif sub == "rename" and arg ~= "" then
      chat("renamed to \"" .. Plan.RenameList(Plan.ActiveList().id, arg).name .. "\".")
    elseif sub == "fav" then
      local l = arg ~= "" and named(arg) or Plan.ActiveList()
      if l then chat(l.name .. (Plan.ToggleListFavorite(l.id) and " added to favourite lists." or " removed from favourite lists.")) end
    elseif sub == "remove" and arg ~= "" then
      withItem(arg, function(it)
        Plan.RemoveNeed(it.id)
        chat(it.name .. " removed from \"" .. Plan.ActiveList().name .. "\".")
      end)
    elseif rest == "" then
      local list = Plan.ActiveList()
      local needs = Plan.Needs(false)
      if #needs == 0 then
        chat("farm list \"" .. list.name .. "\" is empty. Use /farm need <count> <item> or click 'Farm Mats' in a profession window.")
      else
        chat("farm list \"" .. list.name .. "\":")
        for _, n in ipairs(needs) do
          chat(string.format("  %s: %d / %d", n.name, n.owned, n.target))
        end
      end
    else
      chat("/farm list [new <name> | use <name> | rename <name> | fav [name] | delete <name> | remove <item> | clear]; /farm lists opens the window.")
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