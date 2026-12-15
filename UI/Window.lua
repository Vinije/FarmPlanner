local ADDON, FP = ...

-- The main window ("Advisor"): the frame, the farm page and the Settings page, and the public functions other
-- files call (UI.Toggle, UI.ShowItem, UI.ShowSession, UI.ShowSettings, UI.ShowDiscovery, UI.ShowShoppingList).
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Jobs = FP.Data, FP.Planner, FP.Jobs
local state, S, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local function db() return FP.DB.Get() end

local function header(f, text, x)
  local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  h:SetPoint("TOPLEFT", x, L.HEADER_Y)
  h:SetText(text)
end

local farmWidgets, wasShown, farmShown = {}, {}, true

local function snapshot(f)
  local set = {}
  for _, c in ipairs({ f:GetChildren() }) do set[c] = true end
  for _, r in ipairs({ f:GetRegions() }) do set[r] = true end
  return set
end

local function collectFarm(f, build)
  local before = snapshot(f)
  build()
  for obj in pairs(snapshot(f)) do
    if not before[obj] then farmWidgets[#farmWidgets + 1] = obj end
  end
end

local function setFarmShown(show)
  if show == farmShown then return end
  farmShown = show
  if show then
    for _, o in ipairs(farmWidgets) do
      if wasShown[o] then o:Show() end
    end
    UI.RenderDetails()
  else
    for _, o in ipairs(farmWidgets) do
      wasShown[o] = o:IsShown()
      o:Hide()
    end
  end
end

function UI.KeepFarmHidden()
  if farmShown then return end
  for _, o in ipairs(farmWidgets) do o:Hide() end
end

local function buildBusyIndicator(f)
  f.busy = FP.Spinner.Create(f, 18)
  f.busy:SetPoint("TOPLEFT", L.BUSY_X, -(L.HEADER_H - 23))
  f.busy:SetFrameLevel(f:GetFrameLevel() + 90)
  f.busyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.busyText:SetPoint("LEFT", f.busy, "RIGHT", 6, 0)
  local poll = CreateFrame("Frame", nil, f)
  local shownLabel
  poll:SetScript("OnUpdate", function()
    if Jobs.Count() > 0 then
      local label = Jobs.Label() or "Working..."
      if not f.busy:IsShown() then f.busy:Show() end
      if label ~= shownLabel then f.busyText:SetText(label); shownLabel = label end
    elseif f.busy:IsShown() then
      f.busy:Hide()
      f.busyText:SetText("")
      shownLabel = nil
    end
  end)
end

local function buildPages(f)
  f.settings = FP.Settings.Create(f)
  f.selectTab = function(which)
    setFarmShown(which == "farm")
    f.settings:SetShown(which == "settings")
    UI.HideDropdown()
  end
end

local function buildCornerButtons(f)
  local size, gap = L.CORNER_BTN, L.CORNER_GAP
  local y = -(L.HEADER_H - size) / 2
  local level = f:GetFrameLevel() + 90

  local close = W.CloseButton(f, -L.CORNER_MARGIN, y, size)
  local gear = W.IconButton(f, "Settings", size, -(L.CORNER_MARGIN + size + gap), y, function()
    if f.settings:IsShown() then f.selectTab("farm") else f.selectTab("settings") end
  end, "Settings: route display on the minimap, map areas, navigation and general options.", "TOPRIGHT")
  local history = W.IconButton(f, "History", size, -(L.CORNER_MARGIN + 2 * (size + gap)), y, function() FP.History.Toggle() end,
    "Session history: your saved farming sessions with time, drops, xp and gold, and the rate per hour. Also /farm history.", "TOPRIGHT")

  -- Discovery & Shopping List quick-launch buttons in the top header bar
  local btnGold = W.NewButton(f)
  btnGold:SetSize(74, 20)
  btnGold:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(L.CORNER_MARGIN + 3 * (size + gap) + 8), y - 2)
  btnGold:SetText("Best Gold/h")
  btnGold:SetScript("OnClick", function() UI.ShowDiscovery("gold") end)

  local btnXP = W.NewButton(f)
  btnXP:SetSize(68, 20)
  btnXP:SetPoint("RIGHT", btnGold, "LEFT", -4, 0)
  btnXP:SetText("Best XP/h")
  btnXP:SetScript("OnClick", function() UI.ShowDiscovery("xp") end)

  local btnShop = W.NewButton(f)
  btnShop:SetSize(82, 20)
  btnShop:SetPoint("RIGHT", btnXP, "LEFT", -4, 0)
  btnShop:SetText("Shopping List")
  btnShop:SetScript("OnClick", function() UI.ShowShoppingList() end)

  f.goldDiscoverBtn, f.xpDiscoverBtn, f.shopDiscoverBtn = btnGold, btnXP, btnShop
  for _, b in ipairs({ close, gear, history, btnGold, btnXP, btnShop }) do b:SetFrameLevel(level) end
end

local function onShow(f)
  W.BelowWorldMap(f)
  f.itemSearch:ClearFocus()
  f.zoneSearch:ClearFocus()
  UI.HideDropdown()
  if not UI.lastReset or GetTime() - UI.lastReset > 120 then
    UI.lastReset = GetTime()
    Data.ResetCache()
    Planner.ResetSuggestions()
  end
  S.zones = Data.GetZones()
  table.insert(S.zones, 1, ANYWHERE)
  if #S.zones <= 1 then
    UI.Chat("no zones found. Ensure Data\\SpawnData.lua is populated; run /farm debug for details.")
  end
  local want = state.zone and state.zone.id or db().lastZone
  if want then
    for _, z in ipairs(S.zones) do
      if z.id == want then
        local keep = state.item
        UI.SelectZone(z)
        if keep or db().lastItem then
          local id = keep and keep.id or db().lastItem
          for _, it in ipairs(UI.ZoneItems(z)) do
            if it.id == id then UI.SelectItem(it) break end
          end
        end
        break
      end
    end
  end
  UI.SetZoneText(state.zone)
  UI.HideDropdown()
  UI.RenderDetails()
  FP.Compat.After(0, function()
    if f:IsShown() and not f.itemSearch:HasFocus() and not f.zoneSearch:HasFocus() then UI.HideDropdown() end
  end)
end

local function build()
  local f = CreateFrame("Frame", "FarmPlannerFrame", UIParent, "BackdropTemplate")
  UI.frame = f
  f:SetSize(L.WIDTH, L.HEIGHT)
  f:SetPoint("CENTER")
  W.BelowWorldMap(f)
  f:SetFrameLevel(200)
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  local solid = f:CreateTexture(nil, "BACKGROUND")
  solid:SetAllPoints()
  solid:SetColorTexture(L.PAGE_BG[1], L.PAGE_BG[2], L.PAGE_BG[3], 0.9)
  W.GoldFrame(f)
  f:Hide()
  table.insert(UISpecialFrames, "FarmPlannerFrame")

  collectFarm(f, function() UI.BuildPreview(f) end)
  UI.BuildHeader(f)
  collectFarm(f, function() UI.BuildSections(f) end)

  buildBusyIndicator(f)
  buildPages(f)
  collectFarm(f, function()
    header(f, "Zone (optional)", 16)
    header(f, "Item or reagent: search, then see where to go", L.ITEM_X + 4)
    header(f, "Details", L.RIGHT)
    UI.BuildSearch(f)
    UI.BuildFilters(f)
    UI.BuildResults(f)
  end)
  buildCornerButtons(f)

  f:SetScript("OnHide", function()
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    UI.HideDropdown()
  end)
  f:SetScript("OnShow", function() onShow(f) end)

  local d = db()
  state.radiusIdx = d.radiusIdx or 2
  state.filter = d.filter or {}
  state.catIdx = Data.CATEGORIES[d.catIdx or 1] and (d.catIdx or 1) or 1
  f.catDropdown:SetSelected(state.catIdx)
  UI.RefreshFilterWidgets()
  if not Planner.RADII[state.radiusIdx] then state.radiusIdx = 2 end
  f.radiusButton:SetText("Area size: " .. Planner.RADII[state.radiusIdx].key)
  UI.RenderDetails()
end

local function ensureFrame()
  if UI.frame then return true end
  local ok, err = pcall(build)
  if not ok then
    if UI.frame then UI.frame:Hide() end
    UI.frame = nil
    UI.Chat("the window could not be built: " .. tostring(err))
    return false
  end
  return true
end

-- ---------------------------------------------------------------------------
-- Public functions
-- ---------------------------------------------------------------------------
function UI.Toggle()
  if not Data.IsAvailable() then
    UI.Chat("No spawn database found: drop areas are unavailable, only vendor search works.")
  end
  if not ensureFrame() then return end
  if UI.frame:IsShown() then UI.frame:Hide() else UI.frame:Show() end
end

function UI.ShowSession(s)
  if not ensureFrame() then return end
  local f = UI.frame
  if not f:IsShown() then f:Show() end
  f.selectTab("farm")
  local zone
  for _, z in ipairs(S.zones) do
    if z.id == s.mapId then zone = z end
  end
  state.zone = zone or ANYWHERE
  UI.SetZoneText(state.zone)
  db().lastZone = state.zone.id
  state.item = s.itemId and { id = s.itemId, name = s.itemName or "?" } or nil
  UI.SetItemText(state.item and state.item.name or "")
  S.itemFilter = ""
  UI.HideDropdown()
  db().lastItem = state.item and state.item.id or nil
  UI.Recompute()

  if s.area then
    local a = {}
    for k, v in pairs(s.area) do a[k] = v end
    a.kind, a.session = "session", s
    a.zoneName = Data.ZoneName(a.mapId)
    a.btn = "Session: " .. (s.at and s.at > 0 and date("%Y-%m-%d %H:%M", s.at) or "?")
    a.label = a.btn
    state.result = state.result or { areas = {} }
    table.insert(state.result.areas, 1, a)
    state.areaIdx = 1
    UI.RenderDetails()
    UI.PushToMap()
  end
end

function UI.NavigateSession(s)
  if not s.area then return end
  UI.ShowSession(s)
  UI.StartNavigation()
end

function UI.ShowSettings()
  if not ensureFrame() then return end
  UI.frame:Show()
  UI.frame.selectTab("settings")
end

function UI.ShowItem(item)
  if not ensureFrame() then return end
  local f = UI.frame
  state.zone, state.item = nil, nil
  state.catIdx = 1
  local d = db()
  d.catIdx, d.lastZone, d.lastItem = 1, ANYWHERE.id, item.id
  f.catDropdown:SetSelected(1)
  UI.SetItemText("")
  if f:IsShown() then
    f:GetScript("OnShow")(f)
  else
    f:Show()
  end
  if not state.item or state.item.id ~= item.id then UI.SelectItem(item) end
end

-- Step 4: Discovery Mode ("Best Gold/Hour" or "Best XP/Hour")
function UI.ShowDiscovery(mode)
  if not ensureFrame() then return end
  local f = UI.frame
  if not f:IsShown() then f:Show() end
  f.selectTab("farm")
  state.zone = ANYWHERE
  UI.SetZoneText(ANYWHERE)
  local label = mode == "xp" and "Best XP / Hour" or "Best Gold / Hour"
  state.item = { id = 0, name = label }
  UI.SetItemText(label)
  UI.HideDropdown()

  local radius = Planner.RADII[state.radiusIdx].value
  Jobs.Run(function()
    local res = mode == "xp"
      and Planner.DiscoverXP(FP.Compat.PlayerLevel(), radius, state.filter)
      or Planner.DiscoverGold(FP.Compat.PlayerLevel(), radius, state.filter)
    state.result = res
    state.areaIdx = 1
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Scanning " .. label .. "...")
end

-- Step 3/4: Multi-item Shopping List overlapping areas
function UI.ShowShoppingList()
  if not ensureFrame() then return end
  local needs = FP.Plan and FP.Plan.Needs(true) or {}
  if #needs == 0 then
    UI.Chat("Your shopping list is empty. Use /farm need <count> <item> or click 'Farm Mats' in a profession window.")
    return
  end
  local f = UI.frame
  if not f:IsShown() then f:Show() end
  f.selectTab("farm")
  state.zone = ANYWHERE
  UI.SetZoneText(ANYWHERE)
  state.item = { id = 0, name = string.format("Shopping List (%d items)", #needs) }
  UI.SetItemText(state.item.name)
  UI.HideDropdown()

  local radius = Planner.RADII[state.radiusIdx].value
  Jobs.Run(function()
    local res = Planner.FindShoppingAreas(radius, state.filter)
    state.result = res
    state.areaIdx = 1
    if UI.RefreshResults then UI.RefreshResults() end
    UI.RenderDetails()
    UI.PushToMap()
  end, "Finding overlapping shopping list areas...")
end