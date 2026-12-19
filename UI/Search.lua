local ADDON, FP = ...

-- The two search drop-downs (zone and item) and what happens when one is picked: which items match, opening
-- and closing the lists, and restoring the choice. Everything here reads and writes UI.state / UI.search.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data = FP.Data
local state, S, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local QUESTION_MARK = 134400

local function db() return FP.DB.Get() end

-- Items the search can list for a zone (every known item for "Anywhere").
function UI.ZoneItems(zone)
  if zone.id == 0 then return Data.GetAllItems() end
  return Data.GetZoneItems(zone.id, state.filter)
end

-- With no zone chosen the search covers every item in the world; when the chosen zone has no match,
-- the search widens to the world; picking such an item switches the zone to Anywhere.
local function filteredItems()
  local catKey = Data.CATEGORIES[state.catIdx].key
  local function collect(list)
    local out = {}
    for _, it in ipairs(list) do
      if W.Matches(it.name, S.itemFilter) and Data.InCategory(it.id, catKey) then out[#out + 1] = it end
    end
    return out
  end
  local zone = state.zone or ANYWHERE
  local out = collect(UI.ZoneItems(zone))
  if #out == 0 and zone.id ~= 0 then
    out = collect(Data.GetAllItems())
    return out, #out > 0
  end
  return out, false
end

local function itemInZone(zone, itemId)
  if not zone or zone.id == 0 then return true end
  for _, it in ipairs(UI.ZoneItems(zone)) do
    if it.id == itemId then return true end
  end
  return false
end

-- The item list is only a drop-down under the search box: shown while typing or browsing a category.
-- In the farm lists mode the same drop-down lists the farm lists, with "New list" on top.
function UI.RefreshItems()
  local f = UI.frame
  if state.mode == "npcs" then
    f.itemList.selected = state.item and state.item.npc or nil
    if S.itemOpen and #(S.itemFilter or "") >= 2 then
      local data = FP.Data.SearchNpcs(S.itemFilter, 30)
      f.itemList:SetData(data)
      f.dropdownEmpty:SetText("No NPC matches.")
      f.dropdownEmpty:SetShown(#data == 0)
      f.dropdown:Show()
    else
      f.dropdown:Hide()
    end
    return
  end
  f.dropdownEmpty:SetText("No item matches.")
  if state.mode == "lists" then
    f.itemList.selected = FP.DB.Get().activeList
    if S.itemOpen then
      f.itemList:SetData(UI.ListEntries(S.itemFilter))
      f.dropdownEmpty:Hide()
      f.dropdown:Show()
    else
      f.dropdown:Hide()
    end
    return
  end
  f.itemList.selected = state.item and state.item.id or nil
  local show = S.itemOpen and (S.itemFilter ~= "" or state.catIdx ~= 1)
  if show then
    local data = filteredItems()
    f.itemList:SetData(data)
    f.dropdownEmpty:SetShown(#data == 0)
    f.dropdown:Show()
  else
    f.dropdown:Hide()
  end
end

-- The zone list is a drop-down too: it opens when the zone box is clicked or typed in.
function UI.RefreshZoneDrop()
  local f = UI.frame
  if S.zoneOpen then
    local out = {}
    for _, z in ipairs(S.zones) do
      if W.Matches(z.name, S.zoneFilter) then out[#out + 1] = z end
    end
    f.zoneList.selected = state.zone and state.zone.id or nil
    f.zoneList:SetData(out)
    f.zoneDrop:Show()
  else
    f.zoneDrop:Hide()
  end
end

-- Shows a zone's name in the zone box without that counting as typing.
function UI.SetZoneText(zone)
  S.suppress = true
  UI.frame.zoneSearch:SetText(zone and zone.name or "")
  S.suppress = false
end

-- Shows an item's name (or nothing) in the item box without that counting as typing.
function UI.SetItemText(text)
  S.suppress = true
  UI.frame.itemSearch:SetText(text or "")
  S.suppress = false
end

function UI.HideDropdown()
  S.itemOpen = false
  S.zoneOpen = false
  local f = UI.frame
  if f then
    f.dropdown:Hide()
    f.zoneDrop:Hide()
    if f.catDropdown then f.catDropdown:Close() end
    if f.filterPop then f.filterPop:Hide() end
  end
end

function UI.SelectItem(item)
  state.item = item
  -- picking an item never changes the zone: an item that is not found in the chosen zone simply has no results there
  if item and not state.zone then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    db().lastZone = ANYWHERE.id
  end
  S.itemFilter = ""
  UI.SetItemText(item and item.name or "")
  UI.HideDropdown()
  db().lastItem = item and item.id or nil
  if item then FP.Plan.AddRecent(item.id) end
  UI.Recompute()
end

function UI.SelectZone(zone)
  state.zone = zone
  S.zoneFilter = ""
  UI.SetZoneText(zone)
  UI.HideDropdown()
  db().lastZone = zone and zone.id or nil
  -- in the best gold / xp modes a zone narrows the ranking to that zone
  if state.mode == "gold" or state.mode == "xp" then
    UI.RunDiscovery()
    return
  end
  state.item = nil
  UI.SetItemText("")
  S.itemFilter = ""
  UI.RefreshItems()
  UI.Recompute()
end

-- Builds the zone box, item box, category button and the two drop-down panels on the window f.
function UI.BuildSearch(f)
  -- ----- zone ------------------------------------------------------------------------------------------
  f.zoneSearch = W.SearchBox(f, L.ZONE_X, L.SEARCH_Y, L.ZONE_W, function(text)
    if S.suppress then return end
    S.zoneFilter = text
    S.zoneOpen = true
    S.itemOpen = false
    f.dropdown:Hide()
    UI.RefreshZoneDrop()
  end)
  f.zoneSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    S.zoneFilter = ""
    S.zoneOpen = true
    f.dropdown:Hide()
    UI.RefreshZoneDrop()
  end)
  f.zoneSearch:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if not f.zoneDrop:IsMouseOver() and not f.zoneSearch:HasFocus() then
        S.zoneOpen = false
        f.zoneDrop:Hide()
        UI.SetZoneText(state.zone)
      end
    end)
  end)
  f.zoneSearch:HookScript("OnEscapePressed", function()
    S.zoneOpen = false
    f.zoneDrop:Hide()
    UI.SetZoneText(state.zone)
  end)
  f.zoneSearch:HookScript("OnEnterPressed", function()
    local first = f.zoneDrop:IsShown() and f.zoneList.data[1]
    if first then UI.SelectZone(first) end
  end)
  f.zoneDrop = W.Popup(f, L.ZONE_DROP_W, L.DROP_H, L.ZONE_DROP_X, L.DROPDOWN_Y)
  f.zoneList = W.List(f.zoneDrop, 4, -4, L.ZONE_DROP_W, L.DROP_H - 8, false, UI.SelectZone)
  f.zoneList.render = function(row, d)
    row.text:SetText(d.name)
    row.text:SetTextColor(1, 1, 1)
  end

  -- ----- item ------------------------------------------------------------------------------------------
  f.itemSearch = W.SearchBox(f, L.ITEM_X, L.SEARCH_Y, L.ITEM_W, function(text)
    if S.suppress then return end
    S.itemFilter = text
    S.itemOpen = true
    S.zoneOpen = false
    f.zoneDrop:Hide()
    UI.RefreshItems()
  end)
  f.itemSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    S.itemOpen = true
    S.zoneOpen = false
    f.zoneDrop:Hide()
    UI.RefreshItems()
  end)
  f.itemSearch:HookScript("OnEditFocusLost", function()
    FP.Compat.After(0.3, function()
      if not f.dropdown:IsMouseOver() and not f.itemSearch:HasFocus() then UI.HideDropdown() end
    end)
  end)
  f.itemSearch:HookScript("OnEscapePressed", UI.HideDropdown)
  f.itemSearch:HookScript("OnEnterPressed", function()
    -- Enter picks the first match (in the lists mode the first list, not "New list")
    if not f.dropdown:IsShown() then return end
    for _, d in ipairs(f.itemList.data) do
      if state.mode == "npcs" then UI.SelectNpc(d) return end
      if state.mode ~= "lists" then UI.SelectItem(d) return end
      if d.list then UI.PickList(d) return end
    end
  end)

  -- what kind of items to list: everything, herbs, ore, skinning, vendor-sold, favourites, recent
  f.catDropdown = W.Dropdown(f, L.CAT_X, L.CAT_Y, L.CAT_W, Data.CATEGORIES, function(i)
    local wasKey = Data.CATEGORIES[state.catIdx].key
    state.catIdx = i
    db().catIdx = i
    S.itemOpen = true
    S.zoneOpen = false
    f.zoneDrop:Hide()
    UI.RefreshItems()
    -- Gathering kinds change which areas come first, so a search on screen is run again
    if state.mode == "items" and state.item and wasKey ~= Data.CATEGORIES[i].key then UI.Recompute() end
  end, "Only list items of one kind: herbs, ore, skinning, vendor-sold, your favourites or recent items.\nFishing is not available (no data source).")
  f.catDropdown:SetSelected(state.catIdx)
  -- a colour square per kind (the same colours as the map areas), the star for favourites, nothing for recent
  for i, cat in ipairs(Data.CATEGORIES) do
    if cat.key == "fav" then
      f.catDropdown:SetMarker(i, nil, FP.Theme.TEX.ICON_PATH .. "FavouriteOn.tga")
    elseif cat.key == "recent" then
      f.catDropdown:SetMarker(i)
    else
      local c = FP.RouteView.TYPE_COLORS[cat.key or "drop"]
      f.catDropdown:SetMarker(i, c and c.fill)
    end
  end
  f.catDropdown.onOpen = function()
    S.itemOpen, S.zoneOpen = false, false
    f.dropdown:Hide()
    f.zoneDrop:Hide()
    if f.filterPop then f.filterPop:Hide() end
  end
  f.catButton = f.catDropdown.button

  -- the drop-down with the matches, drawn above everything else
  f.dropdown = W.Popup(f, L.ITEM_DROP_W, L.DROP_H, L.ITEM_DROP_X, L.DROPDOWN_Y)
  f.dropdownEmpty = f.dropdown:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.dropdownEmpty:SetPoint("TOP", 0, -12)
  f.dropdownEmpty:SetText("No item matches.")
  f.itemList = W.List(f.dropdown, 4, -4, L.ITEM_DROP_W, L.DROP_H - 8, true, function(d)
    if d.list or d.newList then UI.PickList(d) elseif state.mode == "npcs" then UI.SelectNpc(d) else UI.SelectItem(d) end
  end)
  f.itemList.render = function(row, d)
    if d.list or d.newList then return UI.RenderListRow(row, d) end
    if state.mode == "npcs" then
      local flags = d.role or ""
      local tex = flags:find("v", 1, true) and "Interface\\GossipFrame\\VendorGossipIcon"
        or flags:find("t", 1, true) and "Interface\\GossipFrame\\TrainerGossipIcon"
        or flags:find("q", 1, true) and "Interface\\GossipFrame\\AvailableQuestIcon"
        or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
      row.icon:SetTexture(tex)
      row.text:SetText(d.name)
      row.text:SetTextColor(d.role and 1 or 0.8, d.role and 0.82 or 0.8, d.role and 0 or 0.8)
      return
    end
    local _, quality, icon = Data.GetItemInfo(d.id)
    row.icon:SetTexture(icon or QUESTION_MARK)
    row.text:SetText(d.name)
    row.text:SetTextColor(Data.ItemColor(quality or d.quality))
  end

  -- click anywhere else closes the drop-downs (edit boxes keep focus on clicks elsewhere, so poll the mouse)
  local closer = CreateFrame("Frame", nil, f)
  closer:SetScript("OnUpdate", function()
    local pop = f.filterPop
    if not (f.dropdown:IsShown() or f.zoneDrop:IsShown() or f.catDropdown.popup:IsShown() or (pop and pop:IsShown())) then return end
    if not IsMouseButtonDown("LeftButton") then return end
    if f.dropdown:IsMouseOver() or f.zoneDrop:IsMouseOver() or f.itemSearch:IsMouseOver()
      or f.zoneSearch:IsMouseOver() or f.catDropdown:IsMouseOver() then return end
    if pop and (pop:IsMouseOver() or f.levelPill:IsMouseOver() or f.typeDropdown:IsMouseOver()
      or f.styleDropdown:IsMouseOver() or f.bandDropdown:IsMouseOver()) then return end
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    UI.HideDropdown()
    UI.SetZoneText(state.zone)
  end)
end
