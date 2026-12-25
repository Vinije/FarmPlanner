local _, FP = ...

-- Header mode tabs (Items, Farm Lists, NPCs) and per-mode state memory.
local UI = FP.UI
local Layout, Widgets = FP.Layout, FP.Widgets
local Planner, Jobs, Plan = FP.Planner, FP.Jobs, FP.Plan
local state, searchState, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

UI.MODES = {
  { key = "items", text = "Items", header = "Item or reagent:", tip = "Find where to get an item." },
  { key = "lists", text = "TODO Lists", header = "TODO list:", tip = "Plan and edit your TODO lists (items, recipes, or quests)." },
  { key = "npcs", text = "NPCs", header = "NPC:", tip = "Find a vendor, trainer, quest giver or creature by name and go to it." },
}

local HIDDEN_MODES = {
  gold = { header = "Best gold per hour:" },
  xp = { header = "Best XP per hour:" },
}

local function findModeIndex(modeKey)
  for i, mode in ipairs(UI.MODES) do
    if mode.key == modeKey then return i end
  end
  return nil
end

function UI.BuildModeTabs(frame)
  local gap = 6
  local startX = (Layout.WIDTH - (#UI.MODES * Layout.TAB_W + (#UI.MODES - 1) * gap)) / 2
  frame.modeTabs = {}

  for i, mode in ipairs(UI.MODES) do
    local tab = Widgets.Tab(
      frame,
      mode.text,
      startX + (i - 1) * (Layout.TAB_W + gap),
      -(Layout.HEADER_H - Layout.TAB_H) / 2,
      Layout.TAB_W,
      Layout.TAB_H,
      function()
        if frame.selectTab then frame.selectTab("farm") end
        UI.SetMode(mode.key)
      end,
      mode.tip
    )
    tab:SetFrameLevel(frame:GetFrameLevel() + 90)
    frame.modeTabs[i] = tab
  end
  frame.modeTabs[1]:SetChecked(true)
end

local function setControlEnabled(editBox, enabled)
  if editBox.SetEnabled then editBox:SetEnabled(enabled) end
  editBox:SetAlpha(enabled and 1 or 0.5)
  if not enabled then editBox:ClearFocus() end
end

local function saveModeState(modeKey)
  state.memory = state.memory or {}
  state.memory[modeKey] = {
    item = state.item,
    zone = state.zone,
    result = state.result,
    areaIdx = state.areaIdx,
  }
end

local function restoreModeResult(saved)
  if not (saved and saved.item and saved.result and not saved.result.pending) then
    return false
  end
  state.zone, state.item = saved.zone, saved.item
  if saved.zone then UI.SetZoneText(saved.zone) end
  UI.SetItemText(saved.item.name or "")
  state.result, state.areaIdx = saved.result, saved.areaIdx or 1
  if UI.RefreshResults then UI.RefreshResults() end
  UI.RenderDetails()
  UI.PushToMap()
  return true
end

function UI.SetMode(modeKey)
  local frame = UI.frame
  if not frame then return end

  local saved = state.memory and state.memory[modeKey]
  if state.mode and state.mode ~= modeKey then saveModeState(state.mode) end

  state.mode, state.editing, state.navigating = modeKey, false, nil
  Jobs.Cancel(state.searchJob)
  Jobs.Cancel(state.suggestJob)
  state.searchJob, state.result, state.areaIdx = nil, nil, 1
  searchState.itemFilter = ""

  local activeIndex = findModeIndex(modeKey)
  for i, tab in ipairs(frame.modeTabs or {}) do tab:SetChecked(i == activeIndex) end
  frame.itemHeader:SetText((UI.MODES[activeIndex or 0] or HIDDEN_MODES[modeKey]).header)

  setControlEnabled(frame.itemSearch, modeKey == "items" or modeKey == "lists" or modeKey == "npcs")
  setControlEnabled(frame.zoneSearch, modeKey ~= "lists" and modeKey ~= "npcs")
  frame.catDropdown.button:SetEnabled(modeKey == "items")
  UI.HideDropdown()

  if modeKey == "npcs" then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    state.item = nil
    UI.SetItemText("")
    if saved and saved.item and saved.item.npc then
      UI.SelectNpc({ id = saved.item.npc })
      state.areaIdx = math.min(saved.areaIdx or 1, math.max(1, #(state.result.areas or {})))
      UI.RenderDetails()
      UI.PushToMap()
      return
    end
    UI.RenderDetails()
    UI.PushToMap()
  elseif modeKey == "items" then
    if restoreModeResult(saved) then return end
    state.item = nil
    UI.SetItemText("")
    UI.Recompute()
  elseif modeKey == "lists" then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    state.keepIdx = saved and saved.areaIdx
    local lists = Plan.Lists and Plan.Lists() or {}
    local savedId = saved and saved.item and saved.item.list and Plan.GetList(saved.item.list) and saved.item.list
    local activeId = FP.DB.Get().activeList and Plan.GetList(FP.DB.Get().activeList) and FP.DB.Get().activeList
    local targetListId = savedId or activeId or (lists[1] and lists[1].id)
    if targetListId then
      UI.SelectList(targetListId)
    else
      state.item = nil
      state.result = nil
      UI.SetItemText("")
      UI.RenderDetails()
      UI.PushToMap()
    end
  else
    state.zone = state.zone or ANYWHERE
    UI.SetZoneText(state.zone)
    UI.RunDiscovery()
  end
end

function UI.SelectNpc(entry)
  local info = FP.Data.GetNpc(entry.id)
  local areas = {}

  for mapId, spots in pairs(info.spots) do
    local zoneName = FP.Data.ZoneName(mapId)
    local function addArea(x, y, rx, ry)
      areas[#areas + 1] = {
        kind = "npc",
        mapId = mapId,
        x = x,
        y = y,
        tx = x,
        ty = y,
        rx = rx,
        ry = ry,
        npc = info,
        label = info.name,
        zoneName = zoneName,
        count = #spots,
      }
    end

    if #spots <= 3 then
      for _, spot in ipairs(spots) do addArea(spot.x, spot.y, 0.015, 0.022) end
    else
      local minX, maxX, minY, maxY = 1, 0, 1, 0
      for _, spot in ipairs(spots) do
        minX, maxX = math.min(minX, spot.x), math.max(maxX, spot.x)
        minY, maxY = math.min(minY, spot.y), math.max(maxY, spot.y)
      end
      local centerX, centerY = (minX + maxX) / 2, (minY + maxY) / 2
      local closestSpot, bestDistSq = spots[1], math.huge
      for _, spot in ipairs(spots) do
        local distSq = (spot.x - centerX) ^ 2 + (spot.y - centerY) ^ 2
        if distSq < bestDistSq then closestSpot, bestDistSq = spot, distSq end
      end
      addArea(centerX, centerY, math.max(0.015, (maxX - minX) / 2), math.max(0.022, (maxY - minY) / 2))
      areas[#areas].tx, areas[#areas].ty = closestSpot.x, closestSpot.y
    end
  end

  table.sort(areas, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.mapId < b.mapId
  end)
  for i = 5, #areas do areas[i] = nil end

  state.item = { id = 0, name = info.name, npc = entry.id }
  state.result, state.areaIdx = { areas = areas }, 1
  searchState.itemFilter = ""
  UI.SetItemText(info.name)
  UI.HideDropdown()
  UI.RenderDetails()
  UI.PushToMap()
end

function UI.RunDiscovery()
  local mode = state.mode
  local label = mode == "xp" and "Best XP / Hour" or "Best Gold / Hour"
  state.item = { id = 0, name = label }
  UI.SetItemText(label)

  local zoneId = (state.zone and state.zone.id ~= 0) and state.zone.id or nil
  Jobs.Cancel(state.searchJob)
  state.searchJob = Jobs.Run(function()
    local playerLevel = FP.Compat.GetPlayerLevel()
    local result = mode == "xp"
      and Planner.DiscoverXP(playerLevel, nil, state.filter, zoneId)
      or Planner.DiscoverGold(playerLevel, nil, state.filter, zoneId)
    if state.mode ~= mode then return end
    state.result, state.areaIdx = result, 1
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Scanning " .. label .. "...")
end

-- ---------------------------------------------------------------------------
-- TODO list dropdown helpers
-- ---------------------------------------------------------------------------
function UI.ListEntries(filterText)
  local entries = { { id = "new", newList = true } }
  for _, list in ipairs(Plan.SearchLists(filterText)) do
    entries[#entries + 1] = { id = list.id, list = list }
  end
  return entries
end

function UI.RenderListRow(row, data)
  if data.newList then
    row.icon:SetTexture(FP.Theme.TEX.NOTE_ICON)
    local typed = UI.frame.itemSearch:GetText() or ""
    row.text:SetText("|cff40ff40+ New list|r" .. (typed ~= "" and (" \"" .. typed .. "\"") or ""))
    return
  end
  local list = data.list
  row.icon:SetTexture(FP.Theme.TEX.LIST_ICON)
  row.text:SetText(string.format("%s%s |cff9d9d9d(%d)|r", list.fav and "|cffffd100*|r " or "", list.name, Plan.ListSize(list)))
end

function UI.PickList(data)
  if data.newList then
    local name = UI.frame.itemSearch:GetText() or ""
    local list = Plan.NewList(name)
    UI.SelectList(list.id)
    UI.EditList(true)
  else
    UI.SelectList(data.id)
  end
end

function UI.SelectList(listId)
  Plan.SetActive(listId)
  local list = Plan.ActiveList()
  state.editing = false
  state.result = nil
  state.item = { id = 0, name = list.name, list = list.id }
  searchState.itemFilter = ""
  UI.SetItemText(list.name)
  UI.HideDropdown()
  UI.PlanList()
end

function UI.PlanList()
  Jobs.Cancel(state.searchJob)
  state.searchJob, state.areaIdx = nil, 1
  local list = Plan.ActiveList()
  local hasNeeds = #Plan.Needs(true) > 0
  local hasObjectives = list and list.objectives and #list.objectives > 0
  if not hasNeeds and not hasObjectives then
    state.result = nil
    UI.RenderDetails()
    UI.PushToMap()
    return
  end

  UI.RenderDetails()
  state.searchJob = Jobs.Run(function()
    local result = Planner.FindShoppingAreas(nil, state.filter)
    if state.mode ~= "lists" then return end
    state.result = result
    state.areaIdx = math.min(state.keepIdx or 1, math.max(1, #(result.areas or {})))
    state.keepIdx = nil
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Planning the TODO list...")
end

function UI.EditList(enableEdit)
  if state.mode ~= "lists" then return end
  if enableEdit then
    if state.navigating then UI.StopNavigation() end
    state.editing = true
    FP.Lists.Open(Plan.ActiveList().id)
    UI.RenderDetails()
  else
    FP.Lists.Commit()
    UI.SelectList(Plan.ActiveList().id)
  end
end

function UI.DeleteList(listId)
  Plan.DeleteList(listId)
  local lists = Plan.Lists and Plan.Lists() or {}
  if lists[1] then
    UI.SelectList(lists[1].id)
  else
    FP.DB.Get().activeList = nil
    state.editing = false
    state.item = nil
    state.result = nil
    UI.SetItemText("")
    UI.RenderDetails()
    UI.PushToMap()
  end
end
