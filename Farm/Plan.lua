local _, FP = ...

-- Everything around item search: favourites and recent items, farm lists, price comparison (farm vs. buy vs. craft),
-- item tooltips, crafting frame hooks, finding an item by name or link, and related slash commands.
local Plan = {}
FP.Plan = Plan

local Data = FP.Data
local Planner = FP.Planner

local MAX_RECENT_ITEMS = 15

local function getDb()
  return FP.DB.Get()
end

local function printChat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end
Plan.Say = printChat

local function getItemLabel(itemId)
  return Data.GetItemInfo(itemId, true) or (FP.Gather and FP.Gather.ItemName(itemId)) or ("item " .. itemId)
end

local function formatMoney(copper)
  return FP.Session.FormatMoney(copper)
end

-- ---------------------------------------------------------------------------
-- Favourites and recent items
-- ---------------------------------------------------------------------------
function Plan.IsFavorite(itemId)
  local favorites = getDb().favorites
  return favorites ~= nil and favorites[itemId] == true
end

function Plan.ToggleFavorite(itemId)
  local db = getDb()
  db.favorites = db.favorites or {}
  db.favorites[itemId] = (not db.favorites[itemId]) or nil
  return db.favorites[itemId] == true
end

function Plan.AddRecent(itemId)
  local db = getDb()
  db.recent = db.recent or {}
  for index = #db.recent, 1, -1 do
    if db.recent[index] == itemId then
      table.remove(db.recent, index)
    end
  end
  table.insert(db.recent, 1, itemId)
  while #db.recent > MAX_RECENT_ITEMS do
    table.remove(db.recent)
  end
end

function Plan.IsRecent(itemId)
  for _, recentId in ipairs(getDb().recent or {}) do
    if recentId == itemId then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Farm lists: named lists of items with a target count each.
-- Schema: db.farmLists = { { id=, name=, fav=, items = { [itemId] = targetCount } }, ... }, db.activeList = id
-- ---------------------------------------------------------------------------
function Plan.Lists()
  return getDb().farmLists
end

function Plan.GetList(listId)
  for _, list in ipairs(getDb().farmLists) do
    if list.id == listId then return list end
  end
  return nil
end

local function buildUniqueListName(rawName, excludeList)
  local trimmed = (rawName or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if trimmed == "" then trimmed = "Farm list" end

  local takenNames = {}
  for _, list in ipairs(getDb().farmLists) do
    if list ~= excludeList then
      takenNames[list.name:lower()] = true
    end
  end

  local suffix = 1
  local candidate = trimmed
  while takenNames[candidate:lower()] do
    suffix = suffix + 1
    candidate = string.format("%s %d", trimmed, suffix)
  end
  return candidate
end

-- Creates an empty list (appending a number if the name is already taken) and returns it.
function Plan.NewList(name)
  local db = getDb()
  local maxId = 0
  for _, list in ipairs(db.farmLists) do
    maxId = math.max(maxId, list.id)
  end

  local newList = { id = maxId + 1, name = buildUniqueListName(name), items = {} }
  db.farmLists[#db.farmLists + 1] = newList
  db.activeList = db.activeList or newList.id
  return newList
end

-- Returns the active list, creating a default one if none exists.
function Plan.ActiveList()
  local db = getDb()
  local list = db.activeList and Plan.GetList(db.activeList)
  if not list then
    list = db.farmLists[1] or Plan.NewList("Farm list")
    db.activeList = list.id
  end
  return list
end

function Plan.SetActive(listId)
  if Plan.GetList(listId) then
    getDb().activeList = listId
  end
end

function Plan.RenameList(listId, newName)
  local list = Plan.GetList(listId)
  if list then
    list.name = buildUniqueListName(newName, list)
  end
  return list
end

function Plan.ToggleListFavorite(listId)
  local list = Plan.GetList(listId)
  if not list then return false end
  list.fav = not list.fav or nil
  return list.fav == true
end

function Plan.DeleteList(listId)
  local db = getDb()
  for index, list in ipairs(db.farmLists) do
    if list.id == listId then
      table.remove(db.farmLists, index)
      break
    end
  end
  if db.activeList == listId then
    db.activeList = nil
  end
end

-- Lists whose name, or an item inside them, matches searchText; favourites first, then alphabetical.
function Plan.SearchLists(searchText)
  local query = (searchText or ""):lower()
  local matches = {}

  for _, list in ipairs(getDb().farmLists) do
    local isMatch = query == "" or list.name:lower():find(query, 1, true) ~= nil
    if not isMatch then
      for itemId in pairs(list.items) do
        if getItemLabel(itemId):lower():find(query, 1, true) then
          isMatch = true
          break
        end
      end
    end
    if isMatch then
      matches[#matches + 1] = list
    end
  end

  table.sort(matches, function(a, b)
    if (a.fav == true) ~= (b.fav == true) then return a.fav == true end
    local nameA, nameB = a.name:lower(), b.name:lower()
    if nameA ~= nameB then return nameA < nameB end
    return a.id < b.id
  end)
  return matches
end

function Plan.ListSize(list)
  local count = 0
  for _ in pairs(list.items) do
    count = count + 1
  end
  return count
end

function Plan.AddNeed(itemId, count)
  itemId = tonumber(itemId)
  local amount = math.max(1, math.floor(tonumber(count) or 1))
  if not itemId then return end
  local items = Plan.ActiveList().items
  items[itemId] = (items[itemId] or 0) + amount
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

-- Bags only: items in the bank do not count as owned until withdrawn.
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

-- Bags plus bank, used to hint that reagents are waiting in the bank.
function Plan.TotalCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then
    return _G.C_Item.GetItemCount(itemId, true) or 0
  end
  if _G.GetItemCount then
    return _G.GetItemCount(itemId, true) or 0
  end
  return 0
end

-- Returns { { id=, name=, target=, owned=, remaining=, banked= }, ... } sorted by name.
function Plan.Needs(onlyMissing, list)
  local targetList = list or Plan.ActiveList()
  local results = {}

  for itemId, targetCount in pairs(targetList.items) do
    local ownedCount = Plan.OwnedCount(itemId)
    local remainingCount = math.max(0, targetCount - ownedCount)
    if not onlyMissing or remainingCount > 0 then
      results[#results + 1] = {
        id = itemId,
        name = getItemLabel(itemId),
        target = targetCount,
        owned = ownedCount,
        remaining = remainingCount,
        banked = math.max(0, Plan.TotalCount(itemId) - ownedCount),
      }
    end
  end

  table.sort(results, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return results
end

-- ---------------------------------------------------------------------------
-- Finding an item by name, link, or id
-- ---------------------------------------------------------------------------
-- Returns the best match { id=, name= } and up to four alternative candidates.
function Plan.FindItem(text)
  local trimmed = (text or ""):match("^%s*(.-)%s*$")
  if trimmed == "" then return nil, {} end

  local directId = tonumber(trimmed:match("|Hitem:(%d+)"))
    or tonumber(trimmed:match("^item:(%d+)$"))
    or tonumber(trimmed:match("^%d+$"))
  if directId then
    return { id = directId, name = getItemLabel(directId) }, {}
  end

  local query = trimmed:lower()
  local exactMatch, prefixMatches, partialMatches = nil, {}, {}
  for _, item in ipairs(Data.GetAllItems()) do
    if item.key == query then
      exactMatch = exactMatch or item
    elseif item.key:sub(1, #query) == query then
      prefixMatches[#prefixMatches + 1] = item
    elseif #partialMatches < 5 and item.key:find(query, 1, true) then
      partialMatches[#partialMatches + 1] = item
    end
  end

  local pool = {}
  for _, item in ipairs(prefixMatches) do pool[#pool + 1] = item end
  for _, item in ipairs(partialMatches) do pool[#pool + 1] = item end

  local best = exactMatch or pool[1]
  local alternatives = {}
  for _, item in ipairs(pool) do
    if item ~= best and #alternatives < 4 then
      alternatives[#alternatives + 1] = item
    end
  end
  return best, alternatives
end

-- ---------------------------------------------------------------------------
-- Prices: Auctionator / TSM -> bundled AH snapshot -> vendor sell price
-- ---------------------------------------------------------------------------
local function getBundledAuctionPrice(itemId)
  local marketData = FP.MarketData
  if not marketData then return nil end

  local regionKey = (_G.GetCVar and tostring(_G.GetCVar("portal") or "") or ""):lower()
  local regionData = marketData[regionKey] or marketData.eu
  local price = regionData and regionData.p[itemId]
  if price and price > 0 then
    local labelRegion = (marketData[regionKey] and regionKey or "eu"):upper()
    return price, "auction house snapshot, " .. labelRegion
  end
  return nil
end

-- Returns copper value and source label, or nil when no price is known.
function Plan.Price(itemId)
  local auctionatorApi = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
  if auctionatorApi and auctionatorApi.GetAuctionPriceByItemID then
    local ok, price = pcall(auctionatorApi.GetAuctionPriceByItemID, "FarmPlanner", itemId)
    if ok and type(price) == "number" and price > 0 then
      return price, "auction house (Auctionator)"
    end
  end

  if _G.TSM_API and _G.TSM_API.GetCustomPriceValue then
    local ok, price = pcall(_G.TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemId)
    if ok and type(price) == "number" and price > 0 then
      return price, "auction house (TSM)"
    end
  end

  local vendorSellPrice = FP.Session.SellPrice(itemId)
  local ahPrice, ahLabel = getBundledAuctionPrice(itemId)
  -- Never value an item below what a vendor pays for it.
  if ahPrice and (not vendorSellPrice or ahPrice >= vendorSellPrice) then
    return ahPrice, ahLabel
  end
  if vendorSellPrice and vendorSellPrice > 0 then
    return vendorSellPrice, "vendor sell price"
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Recipes: crafting definitions and reagent costs
-- ---------------------------------------------------------------------------
function Plan.Recipes(itemId)
  local raw = FP.RecipeData and FP.RecipeData[itemId]
  local recipes = {}
  if not raw then return recipes end

  for row in raw:gmatch("[^;]+") do
    local spell, profession, name, skill, _, yieldCount, reagentStr =
      row:match("^(%d+)|([^|]*)|([^|]*)|(%d+)|(%d+)|(%d+)|(.*)$")
    if spell then
      local reagents = {}
      for reagentId, qty in reagentStr:gmatch("(%d+):(%d+)") do
        reagents[#reagents + 1] = { id = tonumber(reagentId), n = tonumber(qty) }
      end
      recipes[#recipes + 1] = {
        spell = tonumber(spell),
        profession = profession,
        name = name,
        skill = tonumber(skill),
        count = math.max(1, tonumber(yieldCount)),
        reagents = reagents,
      }
    end
  end
  return recipes
end

-- Returns cheapest known craft cost per item (copper) and recipe, or nil if any reagent lacks a price.
function Plan.CraftCost(itemId)
  local bestCost, bestRecipe
  for _, recipe in ipairs(Plan.Recipes(itemId)) do
    local totalCost = 0
    for _, reagent in ipairs(recipe.reagents) do
      local reagentPrice = Plan.Price(reagent.id)
      if not reagentPrice then
        totalCost = nil
        break
      end
      totalCost = totalCost + reagentPrice * reagent.n
    end
    if totalCost then
      local unitCost = totalCost / recipe.count
      if not bestCost or unitCost < bestCost then
        bestCost, bestRecipe = unitCost, recipe
      end
    end
  end
  return bestCost, bestRecipe
end

-- Adds reagents needed to craft `count` units of itemId to the active farm list.
function Plan.AddRecipeNeeds(itemId, count)
  local recipes = Plan.Recipes(itemId)
  if #recipes == 0 then return nil end

  local _, recipe = Plan.CraftCost(itemId)
  recipe = recipe or recipes[1]
  local craftCount = math.ceil(math.max(1, count or 1) / recipe.count)
  for _, reagent in ipairs(recipe.reagents) do
    Plan.AddNeed(reagent.id, reagent.n * craftCount)
  end
  return recipe, craftCount
end

-- Builds comparison lines weighing farming vs. buying vs. crafting for an item and area.
function Plan.CompareLines(itemId, area)
  local lines = {}
  if not area or not area.perHour then return lines end

  local price, sourceLabel = Plan.Price(itemId)
  local vendorCount = FP.Vendors and #FP.Vendors.Sellers(itemId) or 0
  lines[#lines + 1] = "|cffffd100Farm or buy?|r"

  if price then
    lines[#lines + 1] = string.format(
      "%s: %s each. Farming here (~%.0f/h) is worth about %s per hour.",
      sourceLabel:gsub("^%l", string.upper),
      formatMoney(price),
      area.perHour,
      formatMoney(price * area.perHour)
    )
  else
    lines[#lines + 1] = "No price known for this item."
  end

  local craftCost, recipe = Plan.CraftCost(itemId)
  if craftCost then
    lines[#lines + 1] = string.format(
      "Crafting (%s) costs about %s each from auction house reagents%s.",
      recipe.profession,
      formatMoney(math.floor(craftCost)),
      (price and craftCost < price) and ", cheaper than buying" or ""
    )
  end

  if vendorCount > 0 then
    lines[#lines + 1] = string.format(
      "%d vendor(s) sell it: buying is instant, farming only pays if the item is cheaper to farm.",
      vendorCount
    )
  end

  local recipes = Plan.Recipes(itemId)
  if #recipes > 0 then
    local recipe = recipes[1]
    local rNames = {}
    for _, rg in ipairs(recipe.reagents) do
      rNames[#rNames + 1] = string.format("%dx %s", rg.n, getItemLabel(rg.id))
    end
    lines[#lines + 1] = string.format(
      "|cffffd100Craftable (%s %d):|r %s. Use |cff00ff00/farm craft %d %s|r to farm the reagents.",
      recipe.profession, recipe.skill or 0, table.concat(rNames, ", "),
      math.max(1, recipe.count), getItemLabel(itemId)
    )
    -- Check if we know where to buy the recipe item ("Recipe: <name>", "Pattern: <name>", etc.)
    if FP.Vendors and FP.Vendors.Nearest then
      local itemName = getItemLabel(itemId)
      local recItem = Plan.FindItem("Recipe: " .. itemName)
        or Plan.FindItem("Pattern: " .. itemName)
        or Plan.FindItem("Plans: " .. itemName)
        or Plan.FindItem("Formula: " .. itemName)
        or Plan.FindItem("Schematic: " .. itemName)
      if recItem then
        local rows = FP.Vendors.Nearest(recItem.id, 3)
        if rows and #rows > 0 then
          local vNames = {}
          for _, r in ipairs(rows) do
            vNames[#vNames + 1] = r.npc.name
          end
          lines[#lines + 1] = string.format(
            "Buy |cffffffff%s|r from: %s.",
            recItem.name, table.concat(vNames, ", ")
          )
        end
      end
    end
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Item tooltips & Crafting window hooks
-- ---------------------------------------------------------------------------
local isTooltipSearching = false

local function addTooltipLine(tooltip, itemId)
  if not Data.IsAvailable() or getDb().noTooltip then return end
  local best = Planner.SuggestCached(itemId)
  if best then
    tooltip:AddLine(string.format(
      FP.PREFIX .. "%s, ~%.0f/h (%.0f%% per kill)",
      best.zone.name, best.area.perHour, best.area.chance * 100
    ))
    tooltip:Show()
  elseif best == nil and IsShiftKeyDown and IsShiftKeyDown() then
    if not isTooltipSearching then
      isTooltipSearching = true
      Planner.SuggestAsync(itemId, nil, function() isTooltipSearching = false end)
    end
    tooltip:AddLine(FP.PREFIX .. "searching... hover again in a moment.")
    tooltip:Show()
  end
end

local function hookTooltips()
  local processor, enum = _G.TooltipDataProcessor, _G.Enum
  if processor and processor.AddTooltipPostCall and enum and enum.TooltipDataType then
    processor.AddTooltipPostCall(enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip == GameTooltip and data and data.id then
        addTooltipLine(tooltip, data.id)
      end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
      local _, link = tooltip:GetItem()
      local itemId = link and tonumber(link:match("item:(%d+)"))
      if itemId then addTooltipLine(tooltip, itemId) end
    end)
  end
end

local pendingCraftsCallback
local function promptCraftCount(_, onDone)
  if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then
    return onDone(1)
  end
  pendingCraftsCallback = onDone

  local function acceptBox(box)
    local craftCount = math.floor(tonumber(box and box:GetText()) or 0)
    local callback = pendingCraftsCallback
    pendingCraftsCallback = nil
    if callback and craftCount >= 1 then
      callback(math.min(craftCount, 9999))
    end
  end

  local function getEditBox(self)
    return self.editBox or self.EditBox
  end

  _G.StaticPopupDialogs["FARMPLANNER_CRAFTS"] = {
    text = "How many crafts do you want to gather mats for?",
    button1 = _G.ACCEPT or "OK",
    button2 = _G.CANCEL or "Cancel",
    hasEditBox = true,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self)
      local box = getEditBox(self)
      if box then
        box:SetText("1")
        box:HighlightText()
        box:SetFocus()
      end
    end,
    OnAccept = function(self) acceptBox(getEditBox(self)) end,
    EditBoxOnEnterPressed = function(box)
      acceptBox(box)
      local parent = box:GetParent()
      if parent and parent.Hide then parent:Hide() end
    end,
    EditBoxOnEscapePressed = function(box)
      pendingCraftsCallback = nil
      local parent = box:GetParent()
      if parent and parent.Hide then parent:Hide() end
    end,
  }
  _G.StaticPopup_Show("FARMPLANNER_CRAFTS")
end

local function hookCraftingFrames()
  Plan.craftButtons = {}

  local function attachButtons(frameName, getSelection, getNumReagents, getReagentInfo, getReagentLink, getRecipeName)
    local parent = _G[frameName]
    if not parent or parent._fpFarmBtn then return end

    local function addMissingReagents(craftCount)
      craftCount = craftCount or 1
      local selectedIndex = getSelection and getSelection()
      if not selectedIndex or selectedIndex <= 0 then return nil end

      local addedCount, bankedCount = 0, 0
      for i = 1, (getNumReagents(selectedIndex) or 0) do
        local _, _, requiredCount, playerCount = getReagentInfo(selectedIndex, i)
        local link = getReagentLink(selectedIndex, i)
        local itemId = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if itemId and requiredCount then
          local needed = requiredCount * craftCount
          local owned = playerCount or Plan.BagCount(itemId)
          local missing = needed - owned
          if missing > 0 then
            Plan.AddNeed(itemId, missing)
            addedCount = addedCount + 1
            if Plan.TotalCount(itemId) >= needed then
              bankedCount = bankedCount + 1
            end
          end
        end
      end
      return addedCount, selectedIndex, bankedCount
    end

    local function reportAddedReagents(addedCount, listName, bankedCount)
      if bankedCount and bankedCount > 0 then
        printChat(string.format("%d of them are already in your bank - pick them up to complete those steps.", bankedCount))
      end
      if addedCount > 0 then
        printChat(string.format("added %d missing reagent(s) to \"%s\". Planning it in the farm window.", addedCount, listName))
        if FP.UI and FP.UI.ShowShoppingList then
          FP.UI.ShowShoppingList()
        end
      else
        printChat("you already have all reagents for this recipe!")
      end
    end

    local farmBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    farmBtn:SetSize(84, 22)
    farmBtn:SetFrameStrata("HIGH")
    farmBtn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -36, frameName == "ProfessionsFrame" and -8 or -42)
    farmBtn:SetText("Farm Mats")
    farmBtn:SetFrameLevel(parent:GetFrameLevel() + 50)
    farmBtn:SetScript("OnClick", function()
      local selectedIndex = getSelection and getSelection()
      if not selectedIndex or selectedIndex <= 0 then return end
      promptCraftCount(getRecipeName and getRecipeName(selectedIndex), function(craftCount)
        local addedCount, _, bankedCount = addMissingReagents(craftCount)
        if addedCount then
          reportAddedReagents(addedCount, Plan.ActiveList().name, bankedCount)
        end
      end)
    end)
    parent._fpFarmBtn = farmBtn
    Plan.craftButtons[frameName] = farmBtn
    if FP.Widgets and FP.Widgets.Tip then
      FP.Widgets.Tip(farmBtn, "Adds the reagents you are missing for the selected recipe to your active farm list and plans it.")
    end

    local newListBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    newListBtn:SetSize(84, 22)
    newListBtn:SetFrameStrata("HIGH")
    newListBtn:SetPoint("RIGHT", farmBtn, "LEFT", -4, 0)
    newListBtn:SetText("New list")
    newListBtn:SetFrameLevel(parent:GetFrameLevel() + 50)
    newListBtn:SetScript("OnClick", function()
      local selectedIndex = getSelection and getSelection()
      if not selectedIndex or selectedIndex <= 0 then return end
      local recipeName = getRecipeName and getRecipeName(selectedIndex)
      promptCraftCount(recipeName, function(craftCount)
        local previousListId = getDb().activeList
        local newList = Plan.NewList(recipeName and ("Craft " .. recipeName) or "Crafting list")
        Plan.SetActive(newList.id)
        local addedCount, _, bankedCount = addMissingReagents(craftCount)
        if addedCount and addedCount > 0 then
          reportAddedReagents(addedCount, newList.name, bankedCount)
        else
          Plan.DeleteList(newList.id)
          if previousListId then Plan.SetActive(previousListId) end
          printChat("you already have all reagents for this recipe!")
        end
      end)
    end)
    parent._fpNewListBtn = newListBtn
    if FP.Widgets and FP.Widgets.Tip then
      FP.Widgets.Tip(newListBtn, "Creates a new farm list with the reagents you are missing for the selected recipe, and plans it.")
    end
  end

  local function getProfessionReagents(recipeId)
    local reagents = {}
    local tradeSkillApi = _G.C_TradeSkillUI
    local schematic = tradeSkillApi and tradeSkillApi.GetRecipeSchematic and tradeSkillApi.GetRecipeSchematic(recipeId, false)
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
      local first = slot.reagents and slot.reagents[1]
      if first and first.itemID and (slot.quantityRequired or 0) > 0 then
        reagents[#reagents + 1] = { id = first.itemID, n = slot.quantityRequired }
      end
    end
    return reagents
  end

  local function getProfessionsSelection()
    local craftingPage = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local schematicForm = craftingPage and craftingPage.SchematicForm
    local recipeInfo = schematicForm and schematicForm.GetRecipeInfo and schematicForm:GetRecipeInfo()
    return recipeInfo and recipeInfo.recipeID
  end

  local function attachProfessions()
    attachButtons(
      "ProfessionsFrame",
      getProfessionsSelection,
      function(id) return #getProfessionReagents(id) end,
      function(id, i)
        local reagent = getProfessionReagents(id)[i]
        return nil, nil, reagent and reagent.n
      end,
      function(id, i)
        local reagent = getProfessionReagents(id)[i]
        return reagent and ("item:" .. reagent.id)
      end,
      function(id)
        local info = _G.C_TradeSkillUI.GetRecipeInfo and _G.C_TradeSkillUI.GetRecipeInfo(id)
        return info and info.name
      end
    )
  end

  local eventFrame = CreateFrame("Frame")
  for _, eventName in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "ADDON_LOADED", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    pcall(eventFrame.RegisterEvent, eventFrame, eventName)
  end
  eventFrame:SetScript("OnEvent", function(_, event, addonName)
    if event == "ADDON_LOADED" then
      if type(addonName) == "string" and (addonName:find("Profession") or addonName:find("TradeSkill")) then
        attachProfessions()
        FP.Compat.After(0, attachProfessions)
      end
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
      attachProfessions()
    elseif event == "TRADE_SKILL_SHOW" then
      attachButtons(
        "TradeSkillFrame",
        _G.GetTradeSkillSelectionIndex,
        _G.GetTradeSkillNumReagents,
        _G.GetTradeSkillReagentInfo,
        _G.GetTradeSkillReagentItemLink,
        function(i) return _G.GetTradeSkillInfo and (_G.GetTradeSkillInfo(i)) end
      )
      attachProfessions()
      FP.Compat.After(0.2, attachProfessions)
    elseif event == "CRAFT_SHOW" then
      attachButtons(
        "CraftFrame",
        _G.GetCraftSelectionIndex,
        _G.GetCraftNumReagents,
        _G.GetCraftReagentInfo,
        _G.GetCraftReagentItemLink,
        function(i) return _G.GetCraftInfo and (_G.GetCraftInfo(i)) end
      )
    end
  end)

  Plan.ProfessionsReagents = function()
    local recipeId = getProfessionsSelection()
    return recipeId and getProfessionReagents(recipeId)
  end
  Plan.AttachProfessions = function()
    local ok, err = pcall(attachProfessions)
    Plan.attachError = not ok and err or nil
    return Plan.attachError
  end
  Plan.AttachProfessions()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_LOGIN")
  local ok, err = pcall(hookTooltips)
  if not ok then Plan.hookError = "tooltips: " .. tostring(err) end
  ok, err = pcall(hookCraftingFrames)
  if not ok then Plan.hookError = "crafting: " .. tostring(err) end
end)

-- ---------------------------------------------------------------------------
-- Slash commands handled here: /farm <item>, go, fav, need, craft, list, lists
-- ---------------------------------------------------------------------------
local function withResolvedItem(text, callback)
  local item, alternatives = Plan.FindItem(text)
  if not item then
    printChat("no item matches \"" .. text .. "\".")
    return
  end
  if #alternatives > 0 then
    local names = {}
    for _, alt in ipairs(alternatives) do names[#names + 1] = alt.name end
    printChat("using " .. item.name .. "; also matches: " .. table.concat(names, ", "))
  end
  callback(item)
end

local function handleListSubcommand(rest)
  local subcmd, arg = rest:match("^(%S+)%s*(.-)$")
  subcmd = subcmd and subcmd:lower()

  local function findNamedList(text)
    local list = text ~= "" and Plan.SearchLists(text)[1]
    if not list then printChat("no farm list matches \"" .. text .. "\".") end
    return list
  end

  if subcmd == "clear" then
    Plan.ClearNeeds()
    printChat("farm list \"" .. Plan.ActiveList().name .. "\" cleared.")
  elseif subcmd == "new" then
    local list = Plan.NewList(arg)
    Plan.SetActive(list.id)
    printChat("created the farm list \"" .. list.name .. "\" and made it the active one.")
  elseif subcmd == "use" then
    local list = findNamedList(arg)
    if list then
      Plan.SetActive(list.id)
      printChat("active farm list: " .. list.name .. ".")
    end
  elseif subcmd == "delete" then
    local list = findNamedList(arg)
    if list then
      Plan.DeleteList(list.id)
      printChat("deleted the farm list \"" .. list.name .. "\".")
    end
  elseif subcmd == "rename" and arg ~= "" then
    printChat("renamed to \"" .. Plan.RenameList(Plan.ActiveList().id, arg).name .. "\".")
  elseif subcmd == "fav" then
    local list = arg ~= "" and findNamedList(arg) or Plan.ActiveList()
    if list then
      printChat(list.name .. (Plan.ToggleListFavorite(list.id) and " added to favourite lists." or " removed from favourite lists."))
    end
  elseif subcmd == "remove" and arg ~= "" then
    withResolvedItem(arg, function(item)
      Plan.RemoveNeed(item.id)
      printChat(item.name .. " removed from \"" .. Plan.ActiveList().name .. "\".")
    end)
  elseif rest == "" then
    local list = Plan.ActiveList()
    local needs = Plan.Needs(false)
    if #needs == 0 then
      printChat("farm list \"" .. list.name .. "\" is empty. Use /farm need <count> <item> or click 'Farm Mats' in a profession window.")
    else
      printChat("farm list \"" .. list.name .. "\":")
      for _, need in ipairs(needs) do
        printChat(string.format("  %s: %d / %d", need.name, need.owned, need.target))
      end
    end
  else
    printChat("/farm list [new <name> | use <name> | rename <name> | fav [name] | delete <name> | remove <item> | clear]; /farm lists opens the window.")
  end
end

-- Returns true when the command was handled.
function Plan.Slash(msg)
  local cmd, rest = msg:match("^(%S+)%s*(.-)$")
  cmd = cmd and cmd:lower()

  if cmd == "go" and rest ~= "" then
    Plan.Go(rest)
  elseif cmd == "profdebug" then
    local G = _G
    printChat(string.format(
      "ProfessionsFrame=%s CraftingPage=%s TradeSkillFrame=%s CraftFrame=%s C_TradeSkillUI.GetRecipeSchematic=%s",
      tostring(G.ProfessionsFrame ~= nil),
      tostring(G.ProfessionsFrame and G.ProfessionsFrame.CraftingPage ~= nil),
      tostring(G.TradeSkillFrame ~= nil),
      tostring(G.CraftFrame ~= nil),
      tostring(G.C_TradeSkillUI and G.C_TradeSkillUI.GetRecipeSchematic ~= nil)
    ))
    printChat("hook error: " .. tostring(Plan.hookError or "none"))
    local reagents = Plan.ProfessionsReagents and Plan.ProfessionsReagents()
    for _, reagent in ipairs(reagents or {}) do
      printChat(string.format("reagent %s x%s owned=%s", tostring(reagent.id), tostring(reagent.n), tostring(Plan.OwnedCount(reagent.id))))
    end
    printChat("attach: " .. (Plan.AttachProfessions and tostring(Plan.AttachProfessions() or "no error") or "hook never registered"))
    local button = Plan.craftButtons and Plan.craftButtons.ProfessionsFrame
    printChat("button: " .. tostring(button ~= nil) .. (button and string.format(" shown=%s visible=%s w=%s", tostring(button:IsShown()), tostring(button:IsVisible()), tostring(button:GetWidth())) or ""))
  elseif cmd == "minimap" or cmd == "routeview" then
    FP.RouteView.Toggle()
  elseif cmd == "start" then
    FP.UI.StartSessionHere()
  elseif cmd == "tooltip" then
    getDb().noTooltip = not getDb().noTooltip or nil
    printChat("item tooltip line " .. (getDb().noTooltip and "off." or "on."))
  elseif cmd == "fav" or cmd == "favorites" then
    if rest ~= "" then
      withResolvedItem(rest, function(item)
        printChat(item.name .. (Plan.ToggleFavorite(item.id) and " added to favourites." or " removed from favourites."))
      end)
    else
      local names = {}
      for itemId in pairs(getDb().favorites or {}) do names[#names + 1] = getItemLabel(itemId) end
      table.sort(names)
      printChat(#names > 0 and ("favourites: " .. table.concat(names, ", ")) or "no favourites yet; use /farm fav <item>.")
    end
  elseif cmd == "recent" then
    local names = {}
    for _, itemId in ipairs(getDb().recent or {}) do names[#names + 1] = getItemLabel(itemId) end
    printChat(#names > 0 and ("recent: " .. table.concat(names, ", ")) or "no recent items yet.")
  elseif cmd == "need" and rest ~= "" then
    local qty, itemText = rest:match("^(%d+)%s+(.+)$")
    if not qty then qty, itemText = 1, rest end
    withResolvedItem(itemText, function(item)
      Plan.AddNeed(item.id, tonumber(qty))
      printChat(string.format("added %dx %s to your farm list (have %d/%d).",
        tonumber(qty), item.name, Plan.OwnedCount(item.id), Plan.NeedTarget(item.id)))
    end)
  elseif cmd == "craft" and rest ~= "" then
    local qty, itemText = rest:match("^(%d+)%s+(.+)$")
    if not qty then qty, itemText = 1, rest end
    withResolvedItem(itemText, function(item)
      local recipe, craftCount = Plan.AddRecipeNeeds(item.id, tonumber(qty))
      if not recipe then
        printChat("no known recipe makes " .. item.name .. ".")
        return
      end
      printChat(string.format("added the reagents for %d craft(s) of %s (%s) to your farm list. See /farm list.",
        craftCount, recipe.name, recipe.profession))
    end)
  elseif cmd == "lists" then
    FP.UI.ShowLists()
  elseif cmd == "list" then
    handleListSubcommand(rest)
  else
    return false
  end
  return true
end

-- /farm go <item>: finds the best spot without opening the window and starts navigation.
function Plan.Go(text)
  withResolvedItem(text, function(item)
    printChat("looking for the best place for " .. item.name .. "...")
    FP.Jobs.Run(function()
      local result = Planner.FindAnywhere(item.id, nil, getDb().filter or {})
      local bestArea
      for _, area in ipairs(result.areas) do
        if area.kind ~= "vendor" and (not bestArea or area.perHour > bestArea.perHour) then
          bestArea = area
        end
      end
      bestArea = bestArea or result.areas[1]
      if not bestArea then
        printChat("no known source for " .. item.name .. ".")
        return
      end
      Plan.AddRecent(item.id)
      if bestArea.kind ~= "vendor" then
        printChat(string.format("%s: ~%.0f/h, %.0f%% per kill. The session starts when you arrive.",
          bestArea.zoneName or "best area", bestArea.perHour or 0, (bestArea.chance or 0) * 100))
      end
      FP.Nav.Start(bestArea, item)
    end, "Looking for the best place...")
  end)
end

-- /farm <item name or link>: opens the window on that item across the whole world.
function Plan.Search(text)
  if type(text) == "string" and (text:find("|Hquest:") or text:find("|Hspell:") or text:find("|Henchant:")) then
    local list = Plan.FromLink(text)
    if list and FP.UI and FP.UI.ShowLists then
      FP.UI.ShowLists()
      return
    end
  end
  withResolvedItem(text, function(item)
    FP.UI.ShowItem(item)
  end)
end


-- ---------------------------------------------------------------------------
-- Shift-click link support: /farm [quest or recipe link] and UI input
-- ---------------------------------------------------------------------------
local function findRecipeBySpellId(spellId)
  if not (FP.RecipeData and spellId) then return nil end
  for outItemId, raw in pairs(FP.RecipeData) do
    for row in raw:gmatch("[^;]+") do
      local spell, profession, name, skill, _, yieldCount, reagentStr =
        row:match("^(%d+)|([^|]*)|([^|]*)|(%d+)|(%d+)|(%d+)|(.*)$")
      if tonumber(spell) == spellId then
        local reagents = {}
        for reagentId, qty in reagentStr:gmatch("(%d+):(%d+)") do
          reagents[#reagents + 1] = { id = tonumber(reagentId), n = tonumber(qty) }
        end
        return {
          outItemId = outItemId,
          spell = spellId,
          profession = profession,
          name = name,
          skill = tonumber(skill),
          count = math.max(1, tonumber(yieldCount)),
          reagents = reagents,
        }
      end
    end
  end
  return nil
end

local function readQuestObjectives(questId)
  local objectives = {}
  if _G.C_QuestLog and _G.C_QuestLog.GetQuestObjectives then
    local ok, list = pcall(_G.C_QuestLog.GetQuestObjectives, questId)
    if ok and type(list) == "table" and #list > 0 then
      for _, obj in ipairs(list) do
        objectives[#objectives + 1] = {
          text = obj.text or "",
          type = obj.type or "event",
          numFulfilled = obj.numFulfilled or 0,
          numRequired = obj.numRequired or 1,
          finished = obj.finished and true or false,
        }
      end
      return objectives
    end
  end
  -- Fallback to Classic quest log APIs when C_QuestLog.GetQuestObjectives is missing or empty.
  if _G.GetNumQuestLogEntries and _G.GetQuestLogTitle and _G.GetQuestLogLeaderBoard then
    local numEntries = _G.GetNumQuestLogEntries() or 0
    for i = 1, numEntries do
      local _, _, _, isHeader, _, _, _, qid = _G.GetQuestLogTitle(i)
      if not isHeader and qid == questId then
        local numObj = (_G.GetNumQuestLeaderBoards and _G.GetNumQuestLeaderBoards(i)) or 0
        for j = 1, numObj do
          local desc, objType, done = _G.GetQuestLogLeaderBoard(j, i)
          if desc then
            local cur, req = desc:match("(%d+)%s*/%s*(%d+)")
            objectives[#objectives + 1] = {
              text = desc,
              type = objType or "event",
              numFulfilled = tonumber(cur) or (done and 1 or 0),
              numRequired = tonumber(req) or 1,
              finished = done and true or false,
            }
          end
        end
        break
      end
    end
  end
  return objectives
end

-- Creates or populates a TODO list from a Shift-clicked quest, recipe/spell, or item link.
function Plan.FromLink(link, targetListId)
  if type(link) ~= "string" then return nil end

  -- Quest link: |Hquest:questId:level|h[Quest Name]|h (also handle stripped/plain |Hquest:questId)
  local questIdStr, questName = link:match("|Hquest:(%d+)[^|]*|h%[(.-)%]|h")
  if not questIdStr then
    questIdStr = link:match("|Hquest:(%d+)")
    questName = link:match("%[(.-)%]") or ""
  end
  if questIdStr then
    local questId = tonumber(questIdStr)
    local list = (targetListId and Plan.GetList(targetListId)) or Plan.NewList(questName ~= "" and questName or ("Quest " .. questId))
    Plan.SetActive(list.id)
    if targetListId and questName ~= "" then Plan.RenameList(list.id, questName) end

    local objs = readQuestObjectives(questId)
    list.questId = questId
    list.objectives = {}
    local addedItems = 0
    for _, obj in ipairs(objs) do
      local matchedItem = false
      if obj.type == "item" or obj.type == "object" then
        local rawText = obj.text or ""
        local nameOnly = rawText:match("^(.-):%s*%d+/%d+")
          or rawText:match("^%d+/%d+%s+(.+)$")
          or rawText
        nameOnly = nameOnly:match("^%s*(.-)%s*$")
        local item = nameOnly ~= "" and Plan.FindItem(nameOnly)
        if item then
          matchedItem = true
          local missing = math.max(0, (obj.numRequired or 1) - (obj.numFulfilled or 0))
          if missing > 0 then
            Plan.SetNeed(item.id, math.max(Plan.OwnedCount(item.id) + missing, obj.numRequired or 1))
            addedItems = addedItems + 1
          end
        end
      end
      -- Keep non-item objectives AND any item/object objective that couldn't be resolved to an item ID.
      if not matchedItem then
        list.objectives[#list.objectives + 1] = {
          text = obj.text,
          kind = obj.type,
          cur = obj.numFulfilled or 0,
          req = obj.numRequired or 1,
          finished = obj.finished,
        }
      end
    end
    if FP.Session and FP.Session.SetObjectives then
      FP.Session.SetObjectives(list.objectives)
    end
    printChat(string.format("TODO list \"%s\" ready (%d item(s), %d objective(s)).", list.name, addedItems, #list.objectives))
    -- Notify the user about any craftable items on the list so they can farm reagents easily.
    for itemId, targetQty in pairs(list.items) do
      local recipes = Plan.Recipes(itemId)
      if #recipes > 0 then
        local itemName = getItemLabel(itemId)
        printChat(string.format(
          "%s is craftable (%s). Run |cff00ff00/farm craft %d %s|r to add its reagents.",
          itemName, recipes[1].profession, targetQty, itemName
        ))
        if FP.Vendors and FP.Vendors.Nearest then
          local recItem = Plan.FindItem("Recipe: " .. itemName)
            or Plan.FindItem("Pattern: " .. itemName)
            or Plan.FindItem("Plans: " .. itemName)
            or Plan.FindItem("Formula: " .. itemName)
            or Plan.FindItem("Schematic: " .. itemName)
          if recItem then
            local rows = FP.Vendors.Nearest(recItem.id, 2)
            if rows and #rows > 0 then
              printChat(string.format("Buy %s from: %s.", recItem.name, rows[1].npc.name))
            end
          end
        end
      end
    end
    return list
  end

  -- Recipe / spell link: |Hspell:id|h[Name]|h or |Henchant:id|h[Name]|h
  local spellIdStr, spellName = link:match("|Hspell:(%d+)[^|]*|h%[(.-)%]|h")
  if not spellIdStr then
    spellIdStr, spellName = link:match("|Henchant:(%d+)[^|]*|h%[(.-)%]|h")
  end
  if spellIdStr then
    local spellId = tonumber(spellIdStr)
    local recipe = findRecipeBySpellId(spellId)
    local listName = (recipe and recipe.name ~= "" and recipe.name) or (spellName ~= "" and spellName) or ("Recipe " .. spellId)
    local list = (targetListId and Plan.GetList(targetListId)) or Plan.NewList(listName)
    Plan.SetActive(list.id)
    if targetListId then Plan.RenameList(list.id, listName) end
    if recipe then
      for _, r in ipairs(recipe.reagents) do
        Plan.AddNeed(r.id, r.n)
      end
      printChat(string.format("TODO list \"%s\" created with %d reagent(s).", list.name, #recipe.reagents))
    else
      printChat(string.format("TODO list \"%s\" created (no reagent recipe found for spell %d).", list.name, spellId))
    end
    return list
  end

  printChat("FromLink: unrecognized link format.")
  return nil
end
