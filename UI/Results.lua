local _, FP = ...

-- Results panel of the farm window: summary line, paged destination cards, details panel,
-- action buttons (Mark on Map, Navigate, Start/Stop Session, Favourite), and UI.Recompute.
local UI, Layout, Widgets = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Map, Jobs = FP.Data, FP.Planner, FP.Map, FP.Jobs
local Format, Details = FP.UIFormat, FP.Details
local state = UI.state

local EDIT_ICON = FP.Theme.TEX.EDIT_ICON
local DONE_ICON = FP.Theme.TEX.DONE_ICON
local DETAILS_TEXT_W = Layout.DETAILS_W - 4
local DETAILS_SCROLLBAR_W = 20

function UI.SelectArea(index)
  state.areaIdx = index
  UI.RenderDetails()
  Map.Select(index)
  UI.RefreshArt()
end

function UI.RefreshProgress()
  local frame = UI.frame
  if frame and frame:IsShown() and state.mode == "lists" and not state.editing and state.result then
    UI.RenderDetails()
  end
end

local function reagentsAlreadyOnList(infos)
  if not (infos and #infos > 0 and FP.Plan and FP.Plan.Recipes and FP.Plan.NeedTarget) then
    return false
  end
  local needed = {}
  local hasAny = false
  for _, info in ipairs(infos) do
    local recipe = info.recipe or (info.itemId and FP.Plan.Recipes(info.itemId)[1])
    if recipe and recipe.reagents and #recipe.reagents > 0 then
      local craftCount = math.ceil(math.max(1, info.qty or 1) / math.max(1, recipe.count or 1))
      for _, rg in ipairs(recipe.reagents) do
        needed[rg.id] = (needed[rg.id] or 0) + (rg.n * craftCount)
        hasAny = true
      end
    end
  end
  if not hasAny then return false end
  for rgId, reqQty in pairs(needed) do
    if (FP.Plan.NeedTarget(rgId) or 0) < reqQty then
      return false
    end
  end
  return true
end

local function computeCardOffset(frame)
  local totalCount = state.result and #state.result.areas or 0
  local perPage = Layout.CARD_COUNT
  local offset = frame.cardOffset or 0

  if state.result ~= frame.cardsFor then
    frame.cardsFor = state.result
    frame.cardsIdx = nil
    offset = 0
  end

  if state.areaIdx ~= frame.cardsIdx then
    frame.cardsIdx = state.areaIdx
    if state.areaIdx < offset + 1 then
      offset = state.areaIdx - 1
    elseif state.areaIdx > offset + perPage then
      offset = state.areaIdx - perPage
    end
  end

  frame.cardOffset = math.max(0, math.min(offset, totalCount - perPage))
  return frame.cardOffset, totalCount
end

function UI.PageCards(direction)
  local frame = UI.frame
  frame.cardOffset = (frame.cardOffset or 0) + direction * Layout.CARD_COUNT
  UI.RenderDetails()
end

local function buildPersonalRateLine(area)
  if not (area and state.item and state.item.id and state.item.id > 0 and area.mapId)
    or area.kind == "vendor"
    or area.kind == "npc"
  then
    return ""
  end

  local measuredRate, sessionCount = Planner.Measured(state.item.id, area.mapId)
  if not measuredRate then
    return "|cff9d9d9dNo recorded sessions here yet|r"
  end
  return string.format(
    "Your average: |cff40c0ff~%.0f/hr|r (%d recorded session%s)",
    measuredRate, sessionCount, sessionCount == 1 and "" or "s"
  )
end

function UI.RenderDetails()
  local frame = UI.frame
  local area = UI.CurrentArea()

  frame.summary:SetText(Details.Summary(state))
  frame.personal:SetText(buildPersonalRateLine(area))

  local offset, totalCount = computeCardOffset(frame)
  for i, button in ipairs(frame.areaButtons) do
    local resultIndex = offset + i
    local resultArea = state.result and state.result.areas[resultIndex]
    if resultArea then
      local title, place, stat, travel = Format.CardLines(resultIndex, resultArea)
      button.title:SetText(title)
      button.place:SetText(place)
      button.stat:SetText(stat)
      button.travel:SetText(travel)
      button.num:SetText(resultIndex)
      button.index = resultIndex
      button:SetAreaColor(FP.RouteView.AreaStyle(resultArea, resultIndex == state.areaIdx, true))
      button:Show()
      button:SetSelected(resultIndex == state.areaIdx)
    else
      button.index = nil
      button:Hide()
    end
  end

  local isPaged = totalCount > Layout.CARD_COUNT
  frame.prevCards:SetShown(isPaged)
  frame.nextCards:SetShown(isPaged)
  frame.prevCards:SetEnabled(offset > 0)
  frame.nextCards:SetEnabled(offset + Layout.CARD_COUNT < totalCount)

  local hasArea = area ~= nil
  local isListsMode = state.mode == "lists"
  local isEditing = isListsMode and state.editing

  frame.mapButton:SetEnabled(hasArea and not isEditing)
  frame.mapButton:SetText("Mark on Map")
  frame.goButton:SetEnabled(hasArea and not isEditing)
  frame.goButton:SetText("Go to Area")

  local isRunning = UI.SessionRunning()
  frame.startButton:SetText(isRunning and "Stop Session" or "Start Session")
  frame.startButton:SetButtonIcon(isRunning and FP.Theme.TEX.STOP_ICON or FP.Theme.TEX.START_ICON)
  frame.startButton:SetEnabled(
    isRunning or (hasArea and state.item ~= nil and area.kind ~= "vendor" and area.kind ~= "npc" and not isEditing)
  )

  local canFavourite = state.item ~= nil and (state.mode == "items" or (isListsMode and state.item.list ~= nil))
  frame.favButton:SetEnabled(canFavourite)
  if canFavourite then
    local isFav
    if isListsMode then
      local list = FP.Plan.GetList(state.item.list)
      isFav = list and list.fav
    else
      isFav = FP.Plan.IsFavorite(state.item.id)
    end
    frame.favButton:SetIcon(isFav and "FavouriteOn" or "Favourite")
    frame.favButton.icon:SetDesaturated(not isFav)
    frame.favButton.icon:SetAlpha(isFav and 1 or 0.6)
  end

  local navState = state.navigating
  if navState and not (area and area == navState.area and (area.kind == "vendor" or area.kind == "npc" or FP.Session.State() == "pending")) then
    state.navigating = nil
    navState = nil
  end
  frame.stopNav:SetShown(navState ~= nil)
  frame.editButton:SetShown(isListsMode and state.item ~= nil and state.item.list ~= nil and navState == nil)
  frame.editButton:SetIcon(isEditing and DONE_ICON or EDIT_ICON)

  UI.ShowFilters(not (isListsMode or state.mode == "npcs"))

  local topY = Layout.DETAILS_Y
  frame.listEditor:ClearAllPoints()
  frame.listEditor:SetPoint("TOPLEFT", Layout.RIGHT, topY)
  frame.listEditor:SetShown(isEditing == true)
  frame.detailsScroll:SetShown(not isEditing)

  local showMobs = not isEditing and navState == nil and FP.Mobs.Update(frame, state, area)
  local mobsHeight = showMobs and (frame.mobPanel.height + 6) or 0
  frame.mobPanel:ClearAllPoints()
  frame.mobPanel:SetPoint("TOPLEFT", Layout.RIGHT, topY)
  local craftInfos = {}
  if not isEditing and navState == nil then
    if Details.CraftInfos then
      craftInfos = Details.CraftInfos(state, area) or {}
    elseif Details.CraftInfo then
      local single = Details.CraftInfo(state, area)
      if single then craftInfos = { single } end
    end
  end
  local vendorInfo
  for _, info in ipairs(craftInfos) do
    if info.vendor and info.recipeItem then
      vendorInfo = info
      break
    end
  end

  local craftBarH = 0
  if frame.craftShortcutBtn then
    if #craftInfos > 0 then
      frame.craftShortcutBtn._craftInfos = craftInfos
      local onList = reagentsAlreadyOnList(craftInfos)
      frame.craftShortcutBtn._onList = onList
      frame.craftShortcutBtn:SetEnabled(not onList)
      if onList then
        frame.craftShortcutBtn:SetText("Already on list")
      elseif #craftInfos == 1 then
        frame.craftShortcutBtn:SetText(string.format("Farm Mats (%dx)", craftInfos[1].qty))
      else
        frame.craftShortcutBtn:SetText(string.format("Farm Mats (%d items)", #craftInfos))
      end
      frame.craftShortcutBtn:Show()
      craftBarH = 28
    else
      frame.craftShortcutBtn._craftInfos = nil
      frame.craftShortcutBtn._onList = false
      frame.craftShortcutBtn:Hide()
    end
  end
  if frame.recipeVendorBtn then
    if vendorInfo then
      frame.recipeVendorBtn._craftInfo = vendorInfo
      frame.recipeVendorBtn:SetText("Go to Vendor")
      frame.recipeVendorBtn:Show()
      craftBarH = 28
    else
      frame.recipeVendorBtn._craftInfo = nil
      frame.recipeVendorBtn:Hide()
    end
  end

  frame.detailsH = Layout.DETAILS_H - mobsHeight - craftBarH
  frame.detailsScroll:ClearAllPoints()
  frame.detailsScroll:SetPoint("TOPLEFT", Layout.RIGHT, topY - mobsHeight)
  frame.detailsScroll:SetSize(DETAILS_TEXT_W, frame.detailsH)
  if craftBarH > 0 then
    local btnY = topY - mobsHeight - frame.detailsH - 4
    local halfW = math.floor((DETAILS_TEXT_W - 6) / 2)
    if frame.craftShortcutBtn then
      frame.craftShortcutBtn:ClearAllPoints()
      frame.craftShortcutBtn:SetPoint("TOPLEFT", Layout.RIGHT, btnY)
      frame.craftShortcutBtn:SetWidth(vendorInfo and halfW or DETAILS_TEXT_W)
    end
    if frame.recipeVendorBtn and vendorInfo then
      frame.recipeVendorBtn:ClearAllPoints()
      frame.recipeVendorBtn:SetPoint("TOPLEFT", Layout.RIGHT + halfW + 6, btnY)
      frame.recipeVendorBtn:SetWidth(halfW)
    end
  end
  if not showMobs and frame.mobPanel then frame.mobPanel:Hide() end

  frame.details:SetText(navState and Details.NavText(state, area) or Details.Text(state, area))
  UI.FitDetails(navState and "nav" or (area and tostring(state.areaIdx) or ""))
  if UI.KeepFarmHidden then UI.KeepFarmHidden() end
end

local function arrangeResultsByCategory(result)
  if not result then return result end
  local categoryKey = Data.CATEGORIES[state.catIdx].key

  if categoryKey ~= "skin" and categoryKey ~= "herb" and categoryKey ~= "ore" then
    local kept = {}
    for _, area in ipairs(result.areas) do
      if not (area.kind == "vendor" and area.status == "out") then
        kept[#kept + 1] = area
      end
    end
    local vendorCount = 0
    for _, area in ipairs(kept) do
      if area.kind == "vendor" then vendorCount = vendorCount + 1 end
    end
    if vendorCount > 0 or (result.vendors or 0) == 0 then
      result.areas, result.vendors = kept, vendorCount
    end

    local originalOrder = {}
    for i, area in ipairs(result.areas) do originalOrder[area] = i end

    local function getSortScore(area)
      if area.kind == "vendor" then
        return area.status == "confirmed" and 1 or 0.999
      end
      return area.chance or 0
    end

    table.sort(result.areas, function(a, b)
      local scoreA, scoreB = getSortScore(a), getSortScore(b)
      if scoreA ~= scoreB then return scoreA > scoreB end
      return originalOrder[a] < originalOrder[b]
    end)
    return result
  end

  local matching, others = {}, {}
  for _, area in ipairs(result.areas) do
    local isSkin = area.kind == "gather" and area.npcs and area.npcs[1] and area.npcs[1].label == "skin"
    if area.kind == "gather" and (categoryKey ~= "skin" or isSkin) then
      matching[#matching + 1] = area
    else
      others[#others + 1] = area
    end
  end

  if #matching == 0 then return result end
  if categoryKey == "skin" then
    result.areas, result.vendors, result.drops, result.gathers = matching, 0, 0, #matching
    return result
  end
  for _, area in ipairs(others) do matching[#matching + 1] = area end
  result.areas = matching
  return result
end

function UI.Recompute()
  if state.mode ~= "items" then
    if state.mode == "npcs" then
      UI.RenderDetails()
      UI.PushToMap()
    elseif state.mode == "lists" then
      UI.PlanList()
    else
      UI.RunDiscovery()
    end
    return
  end

  if state.zone and state.item then
    Jobs.Cancel(state.searchJob)
    Jobs.Cancel(state.suggestJob)
    state.searchJob = nil
    state.areaIdx = 1

    if UI.IsAnywhere() then
      state.searchJob = Planner.FindAnywhereAsync(state.item.id, nil, state.filter, function(result)
        state.result = arrangeResultsByCategory(result)
        if state.areaIdx > #state.result.areas then state.areaIdx = 1 end
        UI.RenderDetails()
        UI.PushToMap()
      end)
    else
      state.result = arrangeResultsByCategory(Planner.FindInZone(state.zone.id, state.item.id, nil, state.filter))
    end
  else
    state.result = nil
  end

  UI.RenderDetails()
  UI.PushToMap()
end

function UI.StartNavigation()
  local area = UI.CurrentArea()
  if not area or not state.item then return end
  UI.PushToMap()
  FP.Nav.Start(area, state.item)
  if area.shopping then FP.Follow.Start(area) else FP.Follow.Stop() end
  state.navigating = { area = area }
  UI.RenderDetails()
end

function UI.StopNavigation()
  FP.Follow.Stop()
  if FP.Session.State() == "pending" then
    FP.Session.Stop(true)
  else
    FP.Nav.Cancel()
    FP.Map.ClearWaypoint()
  end
  state.navigating = nil
  UI.RenderDetails()
end

local lastDetailsKey
function UI.FitDetails(key)
  local frame = UI.frame
  local viewH = frame.detailsH or Layout.DETAILS_H
  local height = frame.details:GetStringHeight() or 0
  local needsScroll = type(height) == "number" and (height + 8) > viewH

  local textW = needsScroll and (DETAILS_TEXT_W - DETAILS_SCROLLBAR_W) or DETAILS_TEXT_W
  frame.details:SetWidth(textW)
  frame.detailsContent:SetWidth(textW)
  -- Re-measure height after width change in case lines wrapped differently.
  height = frame.details:GetStringHeight() or height
  needsScroll = type(height) == "number" and (height + 8) > viewH

  frame.detailsContent:SetHeight(math.max(height + 8, viewH))
  local scrollBar = frame.detailsScroll.ScrollBar
  if type(scrollBar) == "table" and scrollBar.SetShown then
    scrollBar:SetShown(needsScroll)
  end
  if key ~= lastDetailsKey then
    lastDetailsKey = key
    frame.detailsScroll:SetVerticalScroll(0)
  end
end

function UI.SessionRunning()
  local sessionState = FP.Session.State()
  return sessionState == "running" or sessionState == "paused"
end

function UI.StartSessionHere()
  local area = UI.CurrentArea()
  if not area or area.kind == "vendor" or area.kind == "npc" or not state.item then
    UI.Chat("pick an item and a farming area in the window first, then start the session.")
    return
  end
  if area.shopping and FP.Session.State() ~= "pending" then
    local firstItem = (area.stopItems or area.items)[1]
    FP.Session.StartNow(area, firstItem.id, firstItem.name)
    UI.Chat("session started for " .. firstItem.name .. ". Stop it with the HUD or /farm stop.")
    return
  end
  if FP.Session.State() == "pending" then
    FP.Session.Start()
  else
    FP.Session.StartNow(area, state.item.id, state.item.name)
  end
  UI.Chat("session started for " .. state.item.name .. ". Stop it with the HUD or /farm stop.")
end

function UI.LayoutCards(frame, startX, width)
  if not frame.prevCards then return end
  local gap = Layout.CARD_GAP
  local cardWidth = math.max(
    100,
    math.floor((width - 2 * (Layout.ARROW_W + gap) - (Layout.CARD_COUNT - 1) * gap) / Layout.CARD_COUNT)
  )
  frame.prevCards:ClearAllPoints()
  frame.prevCards:SetPoint("TOPLEFT", startX, Layout.CARD_Y)
  frame.nextCards:ClearAllPoints()
  frame.nextCards:SetPoint("TOPLEFT", startX + width - Layout.ARROW_W, Layout.CARD_Y)

  local cardsStartX = startX + Layout.ARROW_W + gap
    + (width - 2 * (Layout.ARROW_W + gap) - Layout.CARD_COUNT * cardWidth - (Layout.CARD_COUNT - 1) * gap) / 2
  for i, button in ipairs(frame.areaButtons) do
    button:SetWidth(cardWidth)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", cardsStartX + (i - 1) * (cardWidth + gap), Layout.CARD_Y)
  end
end

function UI.BuildResults(frame)
  local rightX = Layout.RIGHT

  frame.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.summary:SetPoint("TOPLEFT", rightX, Layout.SUMMARY_Y)
  frame.summary:SetSize(212, 42)
  frame.summary:SetSpacing(2)
  frame.summary:SetJustifyH("LEFT")
  frame.summary:SetJustifyV("TOP")

  frame.detailsScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  local scrollBar = frame.detailsScroll.ScrollBar
  if type(scrollBar) == "table" and scrollBar.ClearAllPoints then
    scrollBar:ClearAllPoints()
    scrollBar:SetPoint("TOPRIGHT", frame.detailsScroll, "TOPRIGHT", -2, -16)
    scrollBar:SetPoint("BOTTOMRIGHT", frame.detailsScroll, "BOTTOMRIGHT", -2, 16)
    if scrollBar.Hide then scrollBar:Hide() end
  end
  frame.detailsScroll:EnableMouseWheel(true)
  frame.detailsScroll:SetPoint("TOPLEFT", rightX, Layout.DETAILS_Y)
  frame.detailsScroll:SetSize(DETAILS_TEXT_W, Layout.DETAILS_H)

  frame.detailsContent = CreateFrame("Frame", nil, frame.detailsScroll)
  frame.detailsContent:SetSize(DETAILS_TEXT_W, Layout.DETAILS_H)
  frame.detailsScroll:SetScrollChild(frame.detailsContent)

  frame.details = frame.detailsContent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.details:SetPoint("TOPLEFT", 0, 0)
  frame.details:SetWidth(DETAILS_TEXT_W)
  frame.details:SetJustifyH("LEFT")
  frame.details:SetJustifyV("TOP")
  frame.details:SetSpacing(2)
  FP.Mobs.Build(frame)

  frame.craftShortcutBtn = Widgets.Button(frame, "Farm Mats", rightX, Layout.DETAILS_Y, DETAILS_TEXT_W, 24, function(self)
    local btn = self or frame.craftShortcutBtn
    local infos = btn._craftInfos
    if not infos or #infos == 0 or btn._onList or reagentsAlreadyOnList(infos) then return end
    local addedCount = 0
    for _, info in ipairs(infos) do
      if not reagentsAlreadyOnList({ info }) then
        local recipe, craftCount = FP.Plan.AddRecipeNeeds(info.itemId, info.qty)
        if recipe then
          addedCount = addedCount + 1
          UI.Chat(string.format(
            "added the reagents for %d craft(s) of %s (%s) to your farm list.",
            craftCount, recipe.name, recipe.profession
          ))
        end
      end
    end
    if addedCount > 0 then
      btn._onList = true
      btn:SetEnabled(false)
      btn:SetText("Already on list")
      if UI.ShowShoppingList then
        UI.ShowShoppingList()
      elseif UI.ShowLists then
        UI.ShowLists()
      end
    end
  end, function()
    if frame.craftShortcutBtn and frame.craftShortcutBtn._onList then
      return "Already on list: all reagents for the craftable item(s) are already on your active farm list."
    end
    return "Adds the reagents for all craftable item(s) to your active farm list and opens the TODO list."
  end)
  frame.craftShortcutBtn:Hide()

  frame.recipeVendorBtn = Widgets.Button(frame, "Go to Vendor", rightX, Layout.DETAILS_Y, 140, 24, function(self)
    local info = self._craftInfo
    if not (info and info.vendor and info.vendor.npc) then return end
    local npcName = info.vendor.npc.name
    if not npcName or npcName == "" then return end

    -- Switch to NPCs view and populate the vendor search so the user can inspect and navigate separately.
    if UI.SetMode then
      UI.SetMode("npcs")
    else
      state.mode = "npcs"
    end
    if frame.itemSearch then
      frame.itemSearch:SetText(npcName)
      if UI.search then
        UI.search.itemFilter = npcName
      end
      local onTextChanged = frame.itemSearch:GetScript("OnTextChanged")
      if onTextChanged then
        pcall(onTextChanged, frame.itemSearch, true)
      end
      local onEnter = frame.itemSearch:GetScript("OnEnterPressed")
      if onEnter then
        pcall(onEnter, frame.itemSearch)
      end
      frame.itemSearch:ClearFocus()
    elseif UI.SetItemText then
      UI.SetItemText(npcName)
    end
    if UI.Recompute then
      UI.Recompute()
    end
    UI.Chat(string.format("switched to NPCs view for %s.", npcName))
  end, "Open the NPCs view showing the vendor who sells this recipe.")
  frame.recipeVendorBtn:Hide()

  frame.areaButtons = {}
  for i = 1, Layout.CARD_COUNT do
    local card = Widgets.Card(
      frame,
      Layout.CARD_X + (i - 1) * (Layout.CARD_W + Layout.CARD_GAP),
      Layout.CARD_Y,
      Layout.CARD_W,
      Layout.CARD_H,
      function(self)
        if self.index then UI.SelectArea(self.index) end
      end
    )
    card:SetScript("OnEnter", function(self)
      local area = state.result and state.result.areas[self.index or 0]
      if not area then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(Format.AreaTooltip(area))
      GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.areaButtons[i] = card
  end

  frame.prevCards = Widgets.ArrowButton(
    frame, "prev", Layout.ARROW_LEFT_X, Layout.CARD_Y, Layout.ARROW_W, Layout.CARD_H,
    function() UI.PageCards(-1) end, "Previous destinations"
  )
  frame.nextCards = Widgets.ArrowButton(
    frame, "next", Layout.ARROW_RIGHT_X, Layout.CARD_Y, Layout.ARROW_W, Layout.CARD_H,
    function() UI.PageCards(1) end, "More destinations"
  )
  UI.LayoutCards(frame, Layout.LEFT + Layout.LEGEND_W, Layout.MAP_W + 6)

  frame.personal = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.personal:SetPoint("BOTTOMLEFT", rightX, Layout.PERSONAL_Y)
  frame.personal:SetWidth(Layout.DETAILS_W)
  frame.personal:SetJustifyH("LEFT")

  local function createActionButton(slot, text, onClick, tip, isPrimary, icon)
    return Widgets.ActionButton(
      frame,
      text,
      rightX + slot * (Layout.ACTION_W + Layout.ACTION_GAP),
      Layout.ACTION_Y,
      Layout.ACTION_W,
      Layout.ACTION_H,
      onClick,
      tip,
      "BOTTOMLEFT",
      isPrimary,
      icon
    )
  end

  frame.mapButton = createActionButton(0, "Mark on Map", function()
    local area = UI.CurrentArea()
    if not area then return end
    UI.PushToMap()
    Map.OpenZone(area.mapId)
  end, "Show on the world map: opens the map at the selected area and marks it.", true, FP.Theme.TEX.MARK_ICON)

  frame.goButton = createActionButton(1, "Navigate", UI.StartNavigation, function()
    if state.mode == "lists" then
      return "Plan farm list: go to the selected stop of the plan. When it is done the next stop is planned from where you are and navigation starts by itself. Uses your navigation addon (Shortest Path Forever, TomTom or the map pin)."
    end
    return "Navigate: sends the selected place to your navigation addon (Shortest Path Forever, TomTom or the map pin, see Settings > General). The session starts when you arrive."
  end, true, FP.Theme.TEX.NAVIGATE_ICON)

  frame.startButton = createActionButton(2, "Start Session", function()
    if UI.SessionRunning() then FP.Session.Stop() else UI.StartSessionHere() end
  end, function()
    if UI.SessionRunning() then return "Stop the running farming session and save it to the history." end
    return "Start session: start counting a farming session right now (time, drops, xp and gold) without travelling first. You can also stop and start it from the Session HUD."
  end, true, FP.Theme.TEX.START_ICON)

  local function addButtonCaption(parent, btn, text)
    local caption = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("TOP", btn, "BOTTOM", 0, -2)
    caption:SetJustifyH("CENTER")
    caption:SetText(text)
    caption:SetTextColor(0.82, 0.82, 0.82)
    return caption
  end

  local favSize = Layout.FAV_SIZE
  local favRightX = -20
  local favGap = 18 -- extra horizontal padding so captions do not overlap
  local favLeftX = favRightX - favSize - favGap
  local favY = -72

  frame.stopNav = Widgets.CloseButton(frame, favLeftX, favY, favSize, function() UI.StopNavigation() end, "Stop navigating and go back to the details")
  frame.stopNavCaption = addButtonCaption(frame, frame.stopNav, "Stop")
  frame.stopNav:HookScript("OnShow", function() frame.stopNavCaption:Show() end)
  frame.stopNav:HookScript("OnHide", function() frame.stopNavCaption:Hide() end)
  frame.stopNavCaption:Hide()
  frame.stopNav:Hide()

  frame.editButton = Widgets.IconButton(frame, EDIT_ICON, favSize, favLeftX, favY, function()
    UI.EditList(not state.editing)
  end, function()
    return state.editing and "Done: save this farm list and plan it again."
      or "Edit this farm list: rename it, add and remove items, favourite or delete it."
  end, "TOPRIGHT")
  frame.editButtonCaption = addButtonCaption(frame, frame.editButton, "Edit")
  frame.editButton:HookScript("OnShow", function() frame.editButtonCaption:Show() end)
  frame.editButton:HookScript("OnHide", function() frame.editButtonCaption:Hide() end)
  frame.editButtonCaption:Hide()
  frame.editButton:Hide()

  frame.favButton = Widgets.IconButton(frame, "Favourite", favSize, favRightX, favY, function()
    if state.mode == "lists" and state.item and state.item.list then
      FP.Plan.ToggleListFavorite(state.item.list)
      UI.RenderDetails()
      return
    end
    if not state.item then return end
    FP.Plan.ToggleFavorite(state.item.id)
    UI.RenderDetails()
    if Data.CATEGORIES[state.catIdx].key == "fav" then UI.FiltersChanged() end
  end, "Favourite this item. Click again to remove it. Use the Favourites category next to the search box to find it quickly.", "TOPRIGHT")
  frame.favButtonCaption = addButtonCaption(frame, frame.favButton, "Favourite")
end
