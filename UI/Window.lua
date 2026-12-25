local _, FP = ...

-- Main window ("Farm & Travel Advisor"): frame assembly, tab switching, and public UI entry points.
local UI, Layout, Widgets = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Jobs = FP.Data, FP.Planner, FP.Jobs
local state, searchState, ANYWHERE = UI.state, UI.search, UI.ANYWHERE

local function getDb()
  return FP.DB.Get()
end

local function createHeaderLabel(frame, text, offsetX)
  local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("TOPLEFT", offsetX, Layout.HEADER_Y)
  label:SetText(text)
  return label
end

local farmWidgets, savedVisibility, isFarmShown = {}, {}, true

local function snapshotChildrenAndRegions(frame)
  local set = {}
  for _, child in ipairs({ frame:GetChildren() }) do set[child] = true end
  for _, region in ipairs({ frame:GetRegions() }) do set[region] = true end
  return set
end

local function collectFarmWidgets(frame, buildFn)
  local before = snapshotChildrenAndRegions(frame)
  buildFn()
  for obj in pairs(snapshotChildrenAndRegions(frame)) do
    if not before[obj] then
      farmWidgets[#farmWidgets + 1] = obj
    end
  end
end

local function setFarmPageVisible(show)
  if show == isFarmShown then return end
  isFarmShown = show
  if show then
    for _, widget in ipairs(farmWidgets) do
      if savedVisibility[widget] then widget:Show() end
    end
    UI.RenderDetails()
  else
    for _, widget in ipairs(farmWidgets) do
      savedVisibility[widget] = widget:IsShown()
      widget:Hide()
    end
  end
end

function UI.KeepFarmHidden()
  if isFarmShown then return end
  for _, widget in ipairs(farmWidgets) do widget:Hide() end
end

local function buildBusyIndicator(frame)
  local anchor = frame.preview or frame -- fallback to main frame if preview isn't exposed

  -- Idle world map background shown when there is nothing to display in the preview
  local idleFrame = CreateFrame("Frame", nil, anchor)
  idleFrame:SetAllPoints(anchor)
  idleFrame:SetFrameLevel(anchor:GetFrameLevel() + 10)
  idleFrame:EnableMouse(false)
  idleFrame:Hide()

  local idleBg = idleFrame:CreateTexture(nil, "BACKGROUND")
  idleBg:SetAllPoints()
  idleBg:SetTexture("Interface\\AddOns\\FarmPlanner\\media\\world.tga")

  local idleDim = idleFrame:CreateTexture(nil, "BORDER")
  idleDim:SetAllPoints()
  idleDim:SetColorTexture(0, 0, 0, 0.35)

  local idleText = idleFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  idleText:SetPoint("CENTER", idleFrame, "CENTER", 0, 0)
  idleText:SetWidth(math.max(180, (anchor:GetWidth() or 300) - 40))
  idleText:SetJustifyH("CENTER")
  idleText:SetText("")

  frame.previewIdleBg = idleFrame
  frame.previewIdleText = idleText

  local overlay = CreateFrame("Frame", nil, anchor)
  overlay:SetAllPoints(anchor)
  overlay:SetFrameLevel(anchor:GetFrameLevel() + 90)
  overlay:EnableMouse(false) -- set to true if you want to block clicks on the map while busy
  overlay:SetAlpha(0)
  overlay:Hide()

  -- Azeroth world map background for the boat animation
  local bg = overlay:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture("Interface\\AddOns\\FarmPlanner\\media\\world.tga")

  -- Subtle dark tint so the dotted route, boat icon, and status text stand out clearly
  local dim = overlay:CreateTexture(nil, "BORDER")
  dim:SetAllPoints()
  dim:SetColorTexture(0, 0, 0, 0.25)

  local anim = FP.BoatAnim and FP.BoatAnim.Create(overlay) or FP.Spinner.Create(overlay, 42)
  if not (FP.BoatAnim and anim) then
    anim:SetPoint("CENTER", overlay, "CENTER", 0, 10)
  end
  anim:Show()

  local text = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if FP.BoatAnim and anim then
    text:SetPoint("BOTTOM", overlay, "BOTTOM", 0, 12)
  else
    text:SetPoint("TOP", anim, "BOTTOM", 0, -8)
  end
  text:SetJustifyH("CENTER")

  frame.busy = overlay
  frame.busySpinner = anim
  frame.busyText = text

  local FADE_IN_SPEED = 5.0  -- ~0.20s to fully fade in
  local FADE_OUT_SPEED = 3.0 -- ~0.33s to fully fade out
  local currentAlpha = 0
  local shownLabel

  local function getIdleMessage()
    local hasAreas = state.result and state.result.areas and #state.result.areas > 0
    if state.mode == "lists" then
      if hasAreas then return nil end
      local hasList = state.item and state.item.list ~= nil
      if not hasList then
        return "Select a TODO list to preview its route."
      end
      return "Add an item or quest objective to this TODO list to preview it on the map."
    end
    if not hasAreas and state.item == nil then
      return "Select an item or zone to preview farming spots."
    end
    return nil
  end

  local shownIdleMsg
  local pollFrame = CreateFrame("Frame", nil, frame)
  pollFrame:SetScript("OnUpdate", function(_, elapsed)
    local isBusy = Jobs.Count() > 0
    local idleMsg = (not isBusy) and getIdleMessage() or nil

    -- Show the world map background when not busy and nothing is displayed in the preview
    if idleMsg then
      if not idleFrame:IsShown() then idleFrame:Show() end
      if idleMsg ~= shownIdleMsg then
        idleText:SetText(idleMsg)
        shownIdleMsg = idleMsg
      end
    elseif idleFrame:IsShown() then
      idleFrame:Hide()
      idleText:SetText("")
      shownIdleMsg = nil
    end

    if isBusy then
      local label = Jobs.Label() or "Working..."
      if not overlay:IsShown() then
        currentAlpha = 0
        overlay:SetAlpha(0)
        overlay:Show()
      end
      if label ~= shownLabel then
        text:SetText(label)
        shownLabel = label
      end
      if currentAlpha < 1 then
        currentAlpha = math.min(1, currentAlpha + elapsed * FADE_IN_SPEED)
        overlay:SetAlpha(currentAlpha)
      end
    elseif overlay:IsShown() then
      currentAlpha = math.max(0, currentAlpha - elapsed * FADE_OUT_SPEED)
      overlay:SetAlpha(currentAlpha)
      if currentAlpha <= 0 then
        overlay:Hide()
        text:SetText("")
        shownLabel = nil
      end
    end
  end)
end

local function buildPages(frame)
  frame.settings = FP.Settings.Create(frame)
  frame.selectTab = function(pageName)
    setFarmPageVisible(pageName == "farm")
    frame.settings:SetShown(pageName == "settings")
    UI.HideDropdown()
  end
end

local function addCornerCaption(parent, btn, text)
  local caption = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  caption:SetPoint("TOP", btn, "BOTTOM", 0, -2)
  caption:SetJustifyH("CENTER")
  caption:SetText(text)
  caption:SetTextColor(0.82, 0.82, 0.82)
  return caption
end

local function buildCornerButtons(frame)
  local size = Layout.CORNER_BTN
  local gap = math.max(Layout.CORNER_GAP or 6, 18) -- extra horizontal padding for captions
  local captionHeight = 12
  local offsetY = -math.max(4, (Layout.HEADER_H - (size + captionHeight)) / 2)
  local margin = (Layout.CORNER_MARGIN or 12) + 4
  local level = frame:GetFrameLevel() + 90

  local closeBtn = Widgets.CloseButton(frame, -margin, offsetY, size)
  local settingsBtn = Widgets.IconButton(
    frame, "Settings", size, -(margin + size + gap), offsetY,
    function()
      if frame.settings:IsShown() then frame.selectTab("farm") else frame.selectTab("settings") end
    end,
    "Settings: route display on the minimap, map areas, navigation and general options.",
    "TOPRIGHT"
  )
  local historyBtn = Widgets.IconButton(
    frame, "History", size, -(margin + 2 * (size + gap)), offsetY,
    function() FP.History.Toggle() end,
    "Session history: your saved farming sessions with time, drops, xp and gold, and the rate per hour. Also /farm history.",
    "TOPRIGHT"
  )

  addCornerCaption(frame, historyBtn, "History")
  addCornerCaption(frame, settingsBtn, "Settings")
  addCornerCaption(frame, closeBtn, "Close")

  for _, button in ipairs({ closeBtn, settingsBtn, historyBtn }) do
    button:SetFrameLevel(level)
  end
end

local function onWindowShow(frame)
  Widgets.BelowWorldMap(frame)
  frame.itemSearch:ClearFocus()
  frame.zoneSearch:ClearFocus()
  UI.HideDropdown()

  if not UI.lastReset or (GetTime() - UI.lastReset) > 120 then
    UI.lastReset = GetTime()
    Data.ResetCache()
    Planner.ResetSuggestions()
  end

  searchState.zones = Data.GetZones()
  table.insert(searchState.zones, 1, ANYWHERE)
  if #searchState.zones <= 1 then
    UI.Chat("no zones found. Ensure Data\\SpawnData.lua is populated; run /farm debug for details.")
  end

  local desiredZoneId = (state.zone and state.zone.id) or getDb().lastZone
  if desiredZoneId and state.mode == "items" then
    for _, zone in ipairs(searchState.zones) do
      if zone.id == desiredZoneId then
        local previousItem = state.item
        UI.SelectZone(zone)
        local desiredItemId = (previousItem and previousItem.id) or getDb().lastItem
        if desiredItemId then
          for _, item in ipairs(UI.ZoneItems(zone)) do
            if item.id == desiredItemId then
              UI.SelectItem(item)
              break
            end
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
    if frame:IsShown() and not frame.itemSearch:HasFocus() and not frame.zoneSearch:HasFocus() then
      UI.HideDropdown()
    end
  end)
end

local function buildWindow()
  local frame = CreateFrame("Frame", "FarmPlannerFrame", UIParent, "BackdropTemplate")
  UI.frame = frame
  frame:SetSize(Layout.WIDTH, Layout.HEIGHT)
  frame:SetPoint("CENTER")
  Widgets.BelowWorldMap(frame)
  frame:SetFrameLevel(200)
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

  local backdropTex = frame:CreateTexture(nil, "BACKGROUND")
  backdropTex:SetPoint("TOPLEFT", 4, -4)
  backdropTex:SetPoint("BOTTOMRIGHT", -4, 4)
  backdropTex:SetColorTexture(Layout.PAGE_BG[1], Layout.PAGE_BG[2], Layout.PAGE_BG[3], FP.Theme.WINDOW_ALPHA)

  local borderFrame = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  borderFrame:SetAllPoints()
  borderFrame:SetFrameLevel(frame:GetFrameLevel() + 50)
  borderFrame:EnableMouse(false)
  borderFrame:SetBackdrop({ edgeFile = FP.Theme.TEX.ROUND_EDGE, edgeSize = 16 })
  frame.border = borderFrame

  frame:Hide()
  table.insert(UISpecialFrames, "FarmPlannerFrame")

  collectFarmWidgets(frame, function() UI.BuildPreview(frame) end)
  UI.BuildHeader(frame)
  collectFarmWidgets(frame, function() UI.BuildSections(frame) end)

  buildBusyIndicator(frame)
  buildPages(frame)
  collectFarmWidgets(frame, function()
    createHeaderLabel(frame, "Zone (optional)", 16)
    frame.itemHeader = createHeaderLabel(frame, UI.MODES[1].header, Layout.ITEM_X + 4)
    UI.BuildSearch(frame)
    UI.BuildFilters(frame)
    UI.BuildResults(frame)
    FP.Lists.Build(frame)
  end)
  UI.BuildModeTabs(frame)
  buildCornerButtons(frame)

  frame:SetScript("OnHide", function()
    frame.itemSearch:ClearFocus()
    frame.zoneSearch:ClearFocus()
    UI.HideDropdown()
  end)
  frame:SetScript("OnShow", function() onWindowShow(frame) end)

  -- Always keep the dim zone map behind the window enabled
  if FP.RouteView and FP.RouteView.Settings then
    FP.RouteView.Settings().backdrop = true
  end

  local db = getDb()
  state.filter = db.filter or {}
  state.catIdx = Data.CATEGORIES[db.catIdx or 1] and (db.catIdx or 1) or 1
  frame.catDropdown:SetSelected(state.catIdx)
  UI.RefreshFilterWidgets()
  UI.RenderDetails()
end

local function ensureWindow()
  if UI.frame then return true end
  local ok, err = pcall(buildWindow)
  if not ok then
    if UI.frame then UI.frame:Hide() end
    UI.frame = nil
    UI.Chat("the window could not be built: " .. tostring(err))
    return false
  end
  return true
end

function UI.Toggle()
  if not Data.IsAvailable() then
    UI.Chat("No spawn database found: drop areas are unavailable, only vendor search works.")
  end
  if not ensureWindow() then return end
  if UI.frame:IsShown() then UI.frame:Hide() else UI.frame:Show() end
end

function UI.ShowSession(session)
  if not ensureWindow() then return end
  local frame = UI.frame
  if not frame:IsShown() then frame:Show() end
  frame.selectTab("farm")
  if state.mode ~= "items" then UI.SetMode("items") end

  local matchedZone
  for _, zone in ipairs(searchState.zones) do
    if zone.id == session.mapId then matchedZone = zone end
  end
  state.zone = matchedZone or ANYWHERE
  UI.SetZoneText(state.zone)
  getDb().lastZone = state.zone.id
  state.item = session.itemId and { id = session.itemId, name = session.itemName or "?" } or nil
  UI.SetItemText(state.item and state.item.name or "")
  searchState.itemFilter = ""
  UI.HideDropdown()
  getDb().lastItem = state.item and state.item.id or nil
  UI.Recompute()

  if session.area then
    local sessionArea = {}
    for key, value in pairs(session.area) do sessionArea[key] = value end
    sessionArea.kind = "session"
    sessionArea.session = session
    sessionArea.zoneName = Data.ZoneName(sessionArea.mapId)
    sessionArea.btn = "Session: " .. (session.at and session.at > 0 and date("%Y-%m-%d %H:%M", session.at) or "?")
    sessionArea.label = sessionArea.btn
    state.result = state.result or { areas = {} }
    table.insert(state.result.areas, 1, sessionArea)
    state.areaIdx = 1
    UI.RenderDetails()
    UI.PushToMap()
  end
end

function UI.NavigateSession(session)
  if not session.area then return end
  UI.ShowSession(session)
  UI.StartNavigation()
end

function UI.ShowSettings()
  if not ensureWindow() then return end
  UI.frame:Show()
  UI.frame.selectTab("settings")
end

function UI.ShowItem(item)
  if not ensureWindow() then return end
  local frame = UI.frame
  if state.mode ~= "items" then UI.SetMode("items") end
  state.zone, state.item = nil, nil
  state.catIdx = 1

  local db = getDb()
  db.catIdx, db.lastZone, db.lastItem = 1, ANYWHERE.id, item.id
  frame.catDropdown:SetSelected(1)
  UI.SetItemText("")

  if frame:IsShown() then
    frame:GetScript("OnShow")(frame)
  else
    frame:Show()
  end
  if not state.item or state.item.id ~= item.id then
    UI.SelectItem(item)
  end
end

function UI.ShowDiscovery(mode)
  if not ensureWindow() then return end
  local frame = UI.frame
  if not frame:IsShown() then frame:Show() end
  frame.selectTab("farm")
  UI.SetMode(mode == "xp" and "xp" or "gold")
end

function UI.ShowShoppingList()
  if not ensureWindow() then return end
  local frame = UI.frame
  if not frame:IsShown() then frame:Show() end
  frame.selectTab("farm")
  UI.SetMode("lists")
end
UI.ShowLists = UI.ShowShoppingList
