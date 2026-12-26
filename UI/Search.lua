local _, FP = ...

-- Zone and item/NPC/farm-list search dropdowns inside the farm window.
local UI, Layout, Widgets = FP.UI, FP.Layout, FP.Widgets
local Data = FP.Data
local state, searchState, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local FALLBACK_ICON = 134400

local function getDb()
  return FP.DB.Get()
end

function UI.ZoneItems(zone)
  if zone.id == 0 then return Data.GetAllItems() end
  return Data.GetZoneItems(zone.id, state.filter)
end

local function getFilteredItems()
  local categoryKey = Data.CATEGORIES[state.catIdx].key
  local function collect(sourceList)
    local matches = {}
    for _, item in ipairs(sourceList) do
      if Widgets.Matches(item.name, searchState.itemFilter) and Data.InCategory(item.id, categoryKey) then
        matches[#matches + 1] = item
      end
    end
    return matches
  end

  local zone = state.zone or ANYWHERE
  local matches = collect(UI.ZoneItems(zone))
  if #matches == 0 and zone.id ~= 0 then
    matches = collect(Data.GetAllItems())
    return matches, #matches > 0
  end
  return matches, false
end

function UI.RefreshItems()
  local frame = UI.frame
  if state.mode == "npcs" then
    frame.itemList.selected = state.item and state.item.npc or nil
    if searchState.itemOpen and #(searchState.itemFilter or "") >= 2 then
      local npcMatches = FP.Data.SearchNpcs(searchState.itemFilter, 30)
      frame.itemList:SetData(npcMatches)
      frame.dropdownEmpty:SetText("No NPC matches.")
      frame.dropdownEmpty:SetShown(#npcMatches == 0)
      frame.dropdown:Show()
    else
      frame.dropdown:Hide()
    end
    return
  end

  frame.dropdownEmpty:SetText("No item matches.")
  if state.mode == "lists" then
    frame.itemList.selected = getDb().activeList
    if searchState.itemOpen then
      frame.itemList:SetData(UI.ListEntries(searchState.itemFilter))
      frame.dropdownEmpty:Hide()
      frame.dropdown:Show()
    else
      frame.dropdown:Hide()
    end
    return
  end

  frame.itemList.selected = state.item and state.item.id or nil
  local shouldShow = searchState.itemOpen and (searchState.itemFilter ~= "" or state.catIdx ~= 1)
  if shouldShow then
    local itemMatches = getFilteredItems()
    frame.itemList:SetData(itemMatches)
    frame.dropdownEmpty:SetShown(#itemMatches == 0)
    frame.dropdown:Show()
  else
    frame.dropdown:Hide()
  end
end

function UI.RefreshZoneDrop()
  local frame = UI.frame
  if searchState.zoneOpen then
    local matches = {}
    for _, zone in ipairs(searchState.zones) do
      if Widgets.Matches(zone.name, searchState.zoneFilter) then
        matches[#matches + 1] = zone
      end
    end
    frame.zoneList.selected = state.zone and state.zone.id or nil
    frame.zoneList:SetData(matches)
    frame.zoneDrop:Show()
  else
    frame.zoneDrop:Hide()
  end
end

function UI.SetZoneText(zone)
  searchState.suppress = true
  UI.frame.zoneSearch:SetText(zone and zone.name or "")
  searchState.suppress = false
end

function UI.SetItemText(text)
  searchState.suppress = true
  UI.frame.itemSearch:SetText(text or "")
  searchState.suppress = false
end

function UI.HideDropdown()
  searchState.itemOpen = false
  searchState.zoneOpen = false
  local frame = UI.frame
  if frame then
    frame.dropdown:Hide()
    frame.zoneDrop:Hide()
    if frame.catDropdown then frame.catDropdown:Close() end
    if frame.filterPop then frame.filterPop:Hide() end
  end
end

function UI.SelectItem(item)
  state.item = item
  if item and not state.zone then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    getDb().lastZone = ANYWHERE.id
  end
  searchState.itemFilter = ""
  UI.SetItemText(item and item.name or "")
  UI.HideDropdown()
  getDb().lastItem = item and item.id or nil
  if item then FP.Plan.AddRecent(item.id) end
  UI.Recompute()
end

function UI.SelectZone(zone)
  state.zone = zone
  searchState.zoneFilter = ""
  UI.SetZoneText(zone)
  UI.HideDropdown()
  getDb().lastZone = zone and zone.id or nil

  if state.mode == "gold" or state.mode == "xp" then
    UI.RunDiscovery()
    return
  end
  state.item = nil
  UI.SetItemText("")
  searchState.itemFilter = ""
  UI.RefreshItems()
  UI.Recompute()
end

function UI.BuildSearch(frame)
  -- Zone search box
  frame.zoneSearch = Widgets.SearchBox(frame, Layout.ZONE_X, Layout.SEARCH_Y, Layout.ZONE_W, function(text)
    if searchState.suppress then return end
    searchState.zoneFilter = text
    searchState.zoneOpen = true
    searchState.itemOpen = false
    frame.dropdown:Hide()
    UI.RefreshZoneDrop()
  end)
  frame.zoneSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    searchState.zoneFilter = ""
    searchState.zoneOpen = true
    frame.dropdown:Hide()
    UI.RefreshZoneDrop()
  end)
  frame.zoneSearch:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if not frame.zoneDrop:IsMouseOver() and not frame.zoneSearch:HasFocus() then
        searchState.zoneOpen = false
        frame.zoneDrop:Hide()
        UI.SetZoneText(state.zone)
      end
    end)
  end)
  frame.zoneSearch:HookScript("OnEscapePressed", function()
    searchState.zoneOpen = false
    frame.zoneDrop:Hide()
    UI.SetZoneText(state.zone)
  end)
  frame.zoneSearch:HookScript("OnEnterPressed", function()
    local firstZone = frame.zoneDrop:IsShown() and frame.zoneList.data[1]
    if firstZone then UI.SelectZone(firstZone) end
  end)

  frame.zoneDrop = Widgets.Popup(frame, Layout.ZONE_DROP_W, Layout.DROP_H, Layout.ZONE_DROP_X, Layout.DROPDOWN_Y)
  frame.zoneList = Widgets.List(frame.zoneDrop, 4, -4, Layout.ZONE_DROP_W, Layout.DROP_H - 8, false, UI.SelectZone)
  frame.zoneList.render = function(row, zone)
    row.text:SetText(zone.name)
    row.text:SetTextColor(1, 1, 1)
  end

  -- Item / NPC / Farm list search box
  frame.itemSearch = Widgets.SearchBox(frame, Layout.ITEM_X, Layout.SEARCH_Y, Layout.ITEM_W, function(text)
    if searchState.suppress then return end
    searchState.itemFilter = text
    searchState.itemOpen = true
    searchState.zoneOpen = false
    frame.zoneDrop:Hide()
    UI.RefreshItems()
  end)
  frame.itemSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    searchState.itemOpen = true
    searchState.zoneOpen = false
    frame.zoneDrop:Hide()
    UI.RefreshItems()
  end)
  frame.itemSearch:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if not frame.dropdown:IsMouseOver() and not frame.itemSearch:HasFocus() then
        UI.HideDropdown()
      end
    end)
  end)
  frame.itemSearch:HookScript("OnEscapePressed", UI.HideDropdown)
  frame.itemSearch:HookScript("OnEnterPressed", function()
    if not frame.dropdown:IsShown() then return end
    for _, entry in ipairs(frame.itemList.data) do
      if state.mode == "npcs" then UI.SelectNpc(entry) return end
      if state.mode ~= "lists" then UI.SelectItem(entry) return end
      if entry.list then UI.PickList(entry) return end
    end
  end)

  -- Item category dropdown
  frame.catDropdown = Widgets.Dropdown(frame, Layout.CAT_X, Layout.CAT_Y, Layout.CAT_W, Data.CATEGORIES, function(index)
    local previousKey = Data.CATEGORIES[state.catIdx].key
    state.catIdx = index
    getDb().catIdx = index
    searchState.itemOpen = true
    searchState.zoneOpen = false
    frame.zoneDrop:Hide()
    UI.RefreshItems()
    if state.mode == "items" and state.item and previousKey ~= Data.CATEGORIES[index].key then
      UI.Recompute()
    end
  end, "Only list items of one kind: herbs, ore, skinning, vendor-sold, your favourites or recent items.\nFishing is not available (no data source).")
  frame.catDropdown:SetSelected(state.catIdx)

  for i, category in ipairs(Data.CATEGORIES) do
    if category.key == "fav" then
      frame.catDropdown:SetMarker(i, nil, FP.Theme.TEX.ICON_PATH .. "FavouriteOn.tga")
    elseif category.key == "recent" then
      frame.catDropdown:SetMarker(i)
    else
      local typeColor = FP.RouteView.TYPE_COLORS[category.key or "drop"]
      frame.catDropdown:SetMarker(i, typeColor and typeColor.fill)
    end
  end

  frame.catDropdown.onOpen = function()
    searchState.itemOpen, searchState.zoneOpen = false, false
    frame.dropdown:Hide()
    frame.zoneDrop:Hide()
    if frame.filterPop then frame.filterPop:Hide() end
  end
  frame.catButton = frame.catDropdown.button

  -- Results dropdown popup
  frame.dropdown = Widgets.Popup(frame, Layout.ITEM_DROP_W, Layout.DROP_H, Layout.ITEM_DROP_X, Layout.DROPDOWN_Y)
  frame.dropdownEmpty = frame.dropdown:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.dropdownEmpty:SetPoint("TOP", 0, -12)
  frame.dropdownEmpty:SetText("No item matches.")

  frame.itemList = Widgets.List(frame.dropdown, 4, -4, Layout.ITEM_DROP_W, Layout.DROP_H - 8, true, function(entry)
    if entry.list or entry.newList then
      UI.PickList(entry)
    elseif state.mode == "npcs" then
      UI.SelectNpc(entry)
    else
      UI.SelectItem(entry)
    end
  end)

  frame.itemList.render = function(row, entry)
    if not row._fpDelBtn then
      local delBtn = FP.Widgets.IconButton(row, "Trash", 20, -4, 0, function()
        local listId = row._fpDelBtn and row._fpDelBtn._listId
        if not listId then return end
        local listObj = FP.Plan.GetList(listId)
        local listName = (listObj and listObj.name) or "this TODO list"

        local function doDelete()
          FP.Plan.DeleteList(listId)
          if state.item and state.item.list == listId then
            state.item = nil
            state.result = nil
            state.editing = false
          end
          if UI.RenderDetails then UI.RenderDetails() end
          UI.RefreshItems()
        end

        if _G.StaticPopupDialogs and _G.StaticPopup_Show then
          _G.StaticPopupDialogs["FARMPLANNER_DELETE_LIST"] = {
            text = "Delete this TODO list?\n\n%s",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = doDelete,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
          }
          _G.StaticPopup_Show("FARMPLANNER_DELETE_LIST", listName)
        else
          doDelete()
        end
      end, "Delete this TODO list", "RIGHT")
      delBtn:SetFrameLevel(row:GetFrameLevel() + 5)
      delBtn:Hide()
      row._fpDelBtn = delBtn
    end

    if entry.list then
      row._fpDelBtn._listId = entry.id
      row._fpDelBtn:Show()
      return UI.RenderListRow(row, entry)
    end
    row._fpDelBtn._listId = nil
    row._fpDelBtn:Hide()
    if entry.newList then return UI.RenderListRow(row, entry) end
    if state.mode == "npcs" then
      local roleFlags = entry.role or ""
      local iconPath = roleFlags:find("v", 1, true) and "Interface\\GossipFrame\\VendorGossipIcon"
        or roleFlags:find("t", 1, true) and "Interface\\GossipFrame\\TrainerGossipIcon"
        or roleFlags:find("q", 1, true) and "Interface\\GossipFrame\\AvailableQuestIcon"
        or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
      row.icon:SetTexture(iconPath)
      row.text:SetText(entry.name)
      row.text:SetTextColor(entry.role and 1 or 0.8, entry.role and 0.82 or 0.8, entry.role and 0 or 0.8)
      return
    end
    local _, quality, icon = Data.GetItemInfo(entry.id)
    row.icon:SetTexture(icon or FALLBACK_ICON)
    row.text:SetText(entry.name)
    row.text:SetTextColor(Data.ItemColor(quality or entry.quality))
  end

  -- Close any open dropdown when clicking outside
  local clickAwayWatcher = CreateFrame("Frame", nil, frame)
  clickAwayWatcher:SetScript("OnUpdate", function()
    local filterPop = frame.filterPop
    local anyOpen = frame.dropdown:IsShown()
      or frame.zoneDrop:IsShown()
      or frame.catDropdown.popup:IsShown()
      or (filterPop and filterPop:IsShown())
    if not anyOpen or not IsMouseButtonDown("LeftButton") then return end

    if frame.dropdown:IsMouseOver()
      or frame.zoneDrop:IsMouseOver()
      or frame.itemSearch:IsMouseOver()
      or frame.zoneSearch:IsMouseOver()
      or frame.catDropdown:IsMouseOver()
    then
      return
    end

    if filterPop and (
      filterPop:IsMouseOver()
      or frame.levelPill:IsMouseOver()
      or frame.typeDropdown:IsMouseOver()
      or frame.styleDropdown:IsMouseOver()
      or frame.bandDropdown:IsMouseOver()
    ) then
      return
    end

    frame.itemSearch:ClearFocus()
    frame.zoneSearch:ClearFocus()
    UI.HideDropdown()
    UI.SetZoneText(state.zone)
  end)
end
