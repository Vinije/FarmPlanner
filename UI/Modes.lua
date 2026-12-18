local ADDON, FP = ...

-- The mode drop-down next to the item search: Items, Farm lists, Best gold / hour and Best XP / hour. The mode decides
-- what the search box searches (items, farm lists, nothing), whether the zone box is used, and what the results show.
local UI = FP.UI
local L, W = FP.Layout, FP.Widgets
local Planner, Jobs, Plan = FP.Planner, FP.Jobs, FP.Plan
local state, S, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local function icon(name)
  return "|TInterface\\Icons\\" .. name .. ":14:14:0:0:64:64:5:59:5:59|t "
end

-- The ranking modes ("gold" and "xp") still work in code but are not offered until their numbers can be trusted.
UI.MODES = {
  { key = "items", text = "Items", header = "Item or reagent:", tip = "Find where to get an item." },
  { key = "lists", text = "Farm Lists", header = "Farm list:", tip = "Plan and edit your lists of items to farm." },
  { key = "npcs", text = "NPCs", header = "NPC:", tip = "Find a vendor, trainer, quest giver or creature by name and go to it." },
}
local HIDDEN_MODES = {
  gold = { header = "Best gold per hour:" },
  xp = { header = "Best XP per hour:" },
}

local function modeIndex(key)
  for i, m in ipairs(UI.MODES) do
    if m.key == key then return i end
  end
  return nil
end

-- The tabs in the middle of the header; the hidden ranking modes light none of them.
function UI.BuildModeTabs(f)
  local gap = 6
  local x = (L.WIDTH - (#UI.MODES * L.TAB_W + (#UI.MODES - 1) * gap)) / 2
  f.modeTabs = {}
  for i, m in ipairs(UI.MODES) do
    f.modeTabs[i] = W.Tab(f, m.text, x + (i - 1) * (L.TAB_W + gap), -(L.HEADER_H - L.TAB_H) / 2, L.TAB_W, L.TAB_H, function()
      if f.selectTab then f.selectTab("farm") end
      UI.SetMode(m.key)
    end, m.tip)
    f.modeTabs[i]:SetFrameLevel(f:GetFrameLevel() + 90)
  end
  f.modeTabs[1]:SetChecked(true)
end

local function enable(box, on)
  if box.SetEnabled then box:SetEnabled(on) end
  box:SetAlpha(on and 1 or 0.5)
  if not on then box:ClearFocus() end
end

-- Each mode remembers what was selected in it, so switching away and back finds the same item, NPC, list and area.
local function remember(key)
  state.memory = state.memory or {}
  state.memory[key] = { item = state.item, zone = state.zone, result = state.result, areaIdx = state.areaIdx }
end

-- Puts the remembered result back; false when there is nothing usable (then the mode starts fresh).
local function restoreResult(mem)
  if not (mem and mem.item and mem.result and not mem.result.pending) then return false end
  state.zone, state.item = mem.zone, mem.item
  if mem.zone then UI.SetZoneText(mem.zone) end
  UI.SetItemText(mem.item.name or "")
  state.result, state.areaIdx = mem.result, mem.areaIdx or 1
  if UI.RefreshResults then UI.RefreshResults() end
  UI.RenderDetails()
  UI.PushToMap()
  return true
end

-- Switches the mode and shows what that mode starts with.
function UI.SetMode(key)
  local f = UI.frame
  if not f then return end
  local mem = state.memory and state.memory[key]
  if state.mode and state.mode ~= key then remember(state.mode) end
  state.mode, state.editing, state.navigating = key, false, nil
  Jobs.Cancel(state.searchJob)
  Jobs.Cancel(state.suggestJob)
  state.searchJob, state.result, state.areaIdx = nil, nil, 1
  S.itemFilter = ""
  for i, tab in ipairs(f.modeTabs or {}) do tab:SetChecked(i == modeIndex(key)) end
  f.itemHeader:SetText((UI.MODES[modeIndex(key) or 0] or HIDDEN_MODES[key]).header)
  enable(f.itemSearch, key == "items" or key == "lists" or key == "npcs")
  enable(f.zoneSearch, key ~= "lists" and key ~= "npcs")
  f.catDropdown.button:SetEnabled(key == "items")
  UI.HideDropdown()

  if key == "npcs" then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    state.item = nil
    UI.SetItemText("")
    if mem and mem.item and mem.item.npc then
      UI.SelectNpc({ id = mem.item.npc })
      state.areaIdx = math.min(mem.areaIdx or 1, math.max(1, #(state.result.areas or {})))
      UI.RenderDetails()
      UI.PushToMap()
      return
    end
    UI.RenderDetails()
    UI.PushToMap()
  elseif key == "items" then
    if restoreResult(mem) then return end
    state.item = nil
    UI.SetItemText("")
    UI.Recompute()
  elseif key == "lists" then
    state.zone = ANYWHERE
    UI.SetZoneText(ANYWHERE)
    state.keepIdx = mem and mem.areaIdx
    UI.SelectList(mem and mem.item and mem.item.list and Plan.GetList(mem.item.list) and mem.item.list or Plan.ActiveList().id)
  else
    state.zone = state.zone or ANYWHERE
    UI.SetZoneText(state.zone)
    UI.RunDiscovery()
  end
end

-- Picks an NPC in the NPCs mode: one area per place it stands (a few spots), or the box around its spots on a map when
-- it stands in many (a roaming creature).
function UI.SelectNpc(d)
  local info = FP.Data.GetNpc(d.id)
  local areas = {}
  for mapId, pts in pairs(info.spots) do
    local zone = FP.Data.ZoneName(mapId)
    local function add(x, y, rx, ry)
      areas[#areas + 1] = {
        kind = "npc", mapId = mapId, x = x, y = y, tx = x, ty = y, rx = rx, ry = ry,
        npc = info, label = info.name, zoneName = zone, count = #pts,
      }
    end
    if #pts <= 3 then
      for _, p in ipairs(pts) do add(p.x, p.y, 0.015, 0.022) end
    else
      local x0, x1, y0, y1 = 1, 0, 1, 0
      for _, p in ipairs(pts) do
        x0, x1, y0, y1 = math.min(x0, p.x), math.max(x1, p.x), math.min(y0, p.y), math.max(y1, p.y)
      end
      add((x0 + x1) / 2, (y0 + y1) / 2, math.max(0.015, (x1 - x0) / 2), math.max(0.022, (y1 - y0) / 2))
    end
  end
  table.sort(areas, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.mapId < b.mapId
  end)
  for i = 5, #areas do areas[i] = nil end
  state.item = { id = 0, name = info.name, npc = d.id }
  state.result, state.areaIdx = { areas = areas }, 1
  S.itemFilter = ""
  UI.SetItemText(info.name)
  UI.HideDropdown()
  UI.RenderDetails()
  UI.PushToMap()
end

-- Ranks the places for gold or xp per hour; with a zone picked only that zone is looked at.
function UI.RunDiscovery()
  local mode = state.mode
  local label = mode == "xp" and "Best XP / Hour" or "Best Gold / Hour"
  state.item = { id = 0, name = label }
  UI.SetItemText(label)
  local zoneId = state.zone and state.zone.id ~= 0 and state.zone.id or nil
  Jobs.Cancel(state.searchJob)
  state.searchJob = Jobs.Run(function()
    local level = FP.Compat.PlayerLevel()
    local res = mode == "xp" and Planner.DiscoverXP(level, nil, state.filter, zoneId)
      or Planner.DiscoverGold(level, nil, state.filter, zoneId)
    if state.mode ~= mode then return end
    state.result, state.areaIdx = res, 1
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Scanning " .. label .. "...")
end

-- ---------------------------------------------------------------------------
-- Farm lists
-- ---------------------------------------------------------------------------

-- The rows of the search drop-down in the lists mode: "New list", then the matching lists, favourites first.
function UI.ListEntries(filter)
  local out = { { id = "new", newList = true } }
  for _, l in ipairs(Plan.SearchLists(filter)) do out[#out + 1] = { id = l.id, list = l } end
  return out
end

function UI.RenderListRow(row, d)
  if d.newList then
    row.icon:SetTexture(FP.Theme.TEX.NOTE_ICON)
    local typed = UI.frame.itemSearch:GetText() or ""
    row.text:SetText("|cff40ff40+ New list|r" .. (typed ~= "" and (" \"" .. typed .. "\"") or ""))
    return
  end
  local l = d.list
  row.icon:SetTexture(FP.Theme.TEX.LIST_ICON)
  row.text:SetText(string.format("%s%s |cff9d9d9d(%d)|r", l.fav and "|cffffd100*|r " or "", l.name, Plan.ListSize(l)))
end

-- Picks a row of the list drop-down: an existing list, or a new one that opens in the editor to be filled in.
function UI.PickList(d)
  if d.newList then
    local name = UI.frame.itemSearch:GetText() or ""
    local list = Plan.NewList(name)
    UI.SelectList(list.id)
    UI.EditList(true)
  else
    UI.SelectList(d.id)
  end
end

-- Makes a list the active one and plans it.
function UI.SelectList(id)
  Plan.SetActive(id)
  local list = Plan.ActiveList()
  state.editing = false
  state.result = nil
  state.item = { id = 0, name = list.name, list = list.id }
  S.itemFilter = ""
  UI.SetItemText(list.name)
  UI.HideDropdown()
  UI.PlanList()
end

-- Plans the active list: where to buy and farm everything in it, nearest stop first.
function UI.PlanList()
  Jobs.Cancel(state.searchJob)
  state.searchJob, state.areaIdx = nil, 1
  if #Plan.Needs(true) == 0 then
    state.result = nil
    UI.RenderDetails()
    UI.PushToMap()
    return
  end
  UI.RenderDetails()
  state.searchJob = Jobs.Run(function()
    local res = Planner.FindShoppingAreas(nil, state.filter)
    if state.mode ~= "lists" then return end
    state.result, state.areaIdx = res, math.min(state.keepIdx or 1, math.max(1, #(res.areas or {})))
    state.keepIdx = nil
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Planning the farm list...")
end

-- The pencil and check mark button: opens the editor over the details, or saves it and shows the plan again.
function UI.EditList(on)
  if state.mode ~= "lists" then return end
  if on then
    if state.navigating then UI.StopNavigation() end
    state.editing = true
    FP.Lists.Open(Plan.ActiveList().id)
    UI.RenderDetails()
  else
    FP.Lists.Commit()
    UI.SelectList(Plan.ActiveList().id)
  end
end

function UI.DeleteList(id)
  Plan.DeleteList(id)
  UI.SelectList(Plan.ActiveList().id)
end
