local ADDON, FP = ...

-- The main window ("Advisor"): the frame, the Farm / Travel / Settings tabs and the public functions other
-- files call (UI.Toggle, UI.ShowItem, UI.ShowSession, UI.ShowTravel, UI.ShowSettings). The farm widgets live
-- in UI\Search, UI\Filters, UI\Results and UI\Preview; the shared state is in UI\State.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Jobs = FP.Data, FP.Planner, FP.Jobs
local state, S, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local function db() return FP.DB.Get() end

local function header(f, text, x)
  local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  h:SetPoint("TOPLEFT", x, L.HEADER_Y)
  h:SetText(text)
end

-- A spinner and what is being worked on, while any background job runs.
local function buildBusyIndicator(f)
  f.busy = FP.Spinner.Create(f, 18)
  f.busy:SetPoint("TOPLEFT", L.BUSY_X, -12)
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

-- The Farm / Travel switch (and the Settings page). The other pages are panels that cover the farm widgets.
local function buildTabs(f)
  f.travel = FP.TravelUI.Create(f, { destination = UI.SelectedDestination })
  f.settings = FP.Settings.Create(f)
  local function tab(text, x, which)
    local b = W.Button(f, text, x, -10, L.TAB_W, 22, function() f.selectTab(which) end)
    b:SetFrameLevel(f:GetFrameLevel() + 90)
    return b
  end
  f.farmTab = tab("Farm", L.TABS_X, "farm")
  f.travelTab = tab("Travel", L.TABS_X + L.TAB_STEP, "travel")
  f.selectTab = function(which)
    f.travel:SetShown(which == "travel")
    f.settings:SetShown(which == "settings")
    f.farmTab:SetEnabled(which ~= "farm")
    f.travelTab:SetEnabled(which ~= "travel")
    UI.HideDropdown()
  end
  f.farmTab:SetEnabled(false)
end

-- Session HUD, history and settings buttons in the top-right corner.
local function buildCornerButtons(f)
  -- right to left: settings (next to the close button), Session HUD, Session history
  local gear = CreateFrame("Button", nil, f)
  gear:SetPoint("TOPRIGHT", -36, -10)
  gear:SetSize(24, 24)
  gear:SetFrameLevel(f:GetFrameLevel() + 90)
  -- an icon that exists in every client (the old Blizzard options-button texture is missing in some)
  gear:SetNormalTexture("Interface\\Icons\\Trade_Engineering")
  gear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  local border = gear:CreateTexture(nil, "OVERLAY")
  border:SetPoint("TOPLEFT", -1, 1)
  border:SetPoint("BOTTOMRIGHT", 1, -1)
  border:SetColorTexture(0.8, 0.65, 0.2, 0.9)
  border:SetDrawLayer("BACKGROUND")
  gear:SetScript("OnClick", function()
    if f.settings:IsShown() then f.selectTab("farm") else f.selectTab("settings") end
  end)
  W.Tip(gear, "Settings: journey, route display on the minimap, map areas and general options.")

  local hud = W.Button(f, "Session HUD", -8, 0, 120, 22, function() FP.Session.ToggleHUD() end, nil, "RIGHT")
  hud:ClearAllPoints()
  hud:SetPoint("RIGHT", gear, "LEFT", -8, 0)
  W.Tip(hud, "Show or hide the farming session window (time, xp, gold, items). The timer starts automatically when you reach the area you navigated to.")
  local history = W.Button(f, "Session history", -6, 0, 110, 22, function() FP.History.Toggle() end,
    "Your saved farming sessions: time, drops, xp and gold, with the rate per hour. Also /farm history.", "RIGHT")
  history:ClearAllPoints()
  history:SetPoint("RIGHT", hud, "LEFT", -6, 0)
end

-- What happens when the window opens: refresh the caches now and then, restore the last zone and item.
local function onShow(f)
  f.itemSearch:ClearFocus()
  f.zoneSearch:ClearFocus()
  UI.HideDropdown()
  -- the caches stay valid for a couple of minutes; reopening is instant
  if not UI.lastReset or GetTime() - UI.lastReset > 120 then
    UI.lastReset = GetTime()
    Data.ResetCache()
    Planner.ResetSuggestions()
  end
  S.zones = Data.GetZones()
  table.insert(S.zones, 1, ANYWHERE)
  if #S.zones <= 1 then
    UI.Chat("no zones found. LootInsight must be installed and enabled (it provides the spawn data); run /farm debug for details.")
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
  -- anything the client delivers late (focus, text events) must not leave a drop-down open on a fresh window
  FP.Compat.After(0, function()
    if f:IsShown() and not f.itemSearch:HasFocus() and not f.zoneSearch:HasFocus() then UI.HideDropdown() end
  end)
end

local function build()
  local f = CreateFrame("Frame", "FarmPlannerFrame", UIParent, "BackdropTemplate")
  UI.frame = f
  f:SetSize(L.WIDTH, L.HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(200)
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  f:SetBackdropColor(0.08, 0.08, 0.08, 0.96)
  f:Hide()
  table.insert(UISpecialFrames, "FarmPlannerFrame")

  UI.BuildPreview(f)

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("Advisor")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  buildBusyIndicator(f)
  buildTabs(f)
  header(f, "Zone (optional)", 16)
  header(f, "Item or reagent: search, then see where to go", L.ITEM_X + 4)
  header(f, "Details", L.RIGHT)
  UI.BuildSearch(f)
  UI.BuildFilters(f)
  UI.BuildResults(f)
  buildCornerButtons(f)

  f:SetScript("OnHide", function()
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    UI.HideDropdown()
  end)
  f:SetScript("OnShow", function() onShow(f) end)

  -- restore the saved choices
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
    -- a half-built window would show up empty next time: throw it away and say why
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
    UI.Chat("LootInsight not found: drop areas are unavailable, only vendor search works. Install LootInsight for drops.")
  end
  if not ensureFrame() then return end
  if UI.frame:IsShown() then UI.frame:Hide() else UI.frame:Show() end
end

-- Shows a saved session in the main view: its zone and item, and the area where it happened (first button).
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

-- Shows the session and starts navigating to where it happened.
function UI.NavigateSession(s)
  if not s.area then return end
  UI.ShowSession(s)
  UI.StartJourney()
end

-- Opens the settings page.
function UI.ShowSettings()
  if not ensureFrame() then return end
  UI.frame:Show()
  UI.frame.selectTab("settings")
end

-- Opens the Travel tab, optionally with a destination { name, m, x, y }.
function UI.ShowTravel(dest)
  if not ensureFrame() then return end
  UI.frame:Show()
  UI.frame.selectTab("travel")
  if dest then UI.frame.travel:SetDestination(dest) end
end

-- Opens the window on one item, searching the whole world ("Anywhere").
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
