local ADDON, FP = ...

-- The results side of the farm window: the summary line, the result buttons, the details text and the action
-- buttons (navigate, show on map, start session, favourite). Also Recompute, which runs the search when the item,
-- zone, area size or a filter changes.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Map, Jobs = FP.Data, FP.Planner, FP.Map, FP.Jobs
local F, Details = FP.UIFormat, FP.Details
local state = UI.state

local EDIT_ICON = "Interface\\Icons\\INV_Feather_05"
local DONE_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local DETAILS_TEXT_W = L.DETAILS_W - 4
-- Selects result number i (from a button or a marker on the preview).
function UI.SelectArea(i)
  state.areaIdx = i
  UI.RenderDetails()
  Map.Select(i)
  UI.RefreshArt()
end

-- Re-renders the farm list progress after the bags change (called from the bag event).
function UI.RefreshProgress()
  local f = UI.frame
  if f and f:IsShown() and state.mode == "lists" and not state.editing and state.result then
    UI.RenderDetails()
  end
end

-- Updates every widget that depends on the selected item and result.
function UI.RenderDetails()
  local f = UI.frame
  local a = UI.CurrentArea()

  f.summary:SetText(Details.Summary(state))

  for i, b in ipairs(f.areaButtons) do
    local area = state.result and state.result.areas[i]
    if area then
      b.title:SetText((F.Card(i, area)))
      b.sub:SetText(select(2, F.Card(i, area)))
      b.num:SetText(i)
      b:SetAreaColor(FP.RouteView.AreaStyle(area, i == state.areaIdx, true))
      b:Show()
      b:SetSelected(i == state.areaIdx)
    else
      b:Hide()
    end
  end

  local hasArea = a ~= nil
  local lists = state.mode == "lists"
  local editing = lists and state.editing
  f.mapButton:SetEnabled(hasArea and not editing)
  f.goButton:SetEnabled(hasArea and not editing)
  local running = UI.SessionRunning()
  f.startButton:SetIcon(running and "Stop" or "Play")
  f.startButton:SetEnabled(running or (hasArea and state.item ~= nil and a.kind ~= "vendor" and a.kind ~= "npc" and not editing))
  -- the star favourites the item, or the farm list in the lists mode; the ranking modes have nothing to favourite
  local favOk = state.item ~= nil and (state.mode == "items" or (lists and state.item.list ~= nil))
  f.favButton:SetEnabled(favOk)
  if favOk then
    -- lit gold only for a favourite; otherwise a dim outline
    local fav
    if lists then
      local list = FP.Plan.GetList(state.item.list)
      fav = list and list.fav
    else
      fav = FP.Plan.IsFavorite(state.item.id)
    end
    f.favButton:SetIcon(fav and "FavouriteOn" or "Favourite")
    f.favButton.icon:SetDesaturated(not fav)
    f.favButton.icon:SetAlpha(fav and 1 or 0.6)
  end

  -- while navigating to the selected area the panel explains the navigation; the red cross goes back to the details
  local nav = state.navigating
  if nav and not (a and a == nav.area and (a.kind == "vendor" or a.kind == "npc" or FP.Session.State() == "pending")) then
    state.navigating = nil
    nav = nil
  end
  f.stopNav:SetShown(nav ~= nil)
  f.editButton:SetShown(lists and state.item ~= nil and state.item.list ~= nil and nav == nil)
  f.editButton:SetIcon(editing and DONE_ICON or EDIT_ICON)
  -- the mob filters mean nothing for a farm list, so the details move up into their place
  local compact = lists or state.mode == "npcs"
  UI.ShowFilters(not compact)
  local top = compact and L.DETAILS_Y_LISTS or L.DETAILS_Y
  local full = L.DETAILS_H + (L.DETAILS_Y - top)
  f.listEditor:ClearAllPoints()
  f.listEditor:SetPoint("TOPLEFT", L.RIGHT, top)
  f.listEditor:SetShown(editing == true)
  f.detailsScroll:SetShown(not editing)
  local showMobs = not editing and nav == nil and FP.Mobs.Update(f, state, a)
  local off = showMobs and (f.mobPanel.height + 6) or 0
  f.mobPanel:ClearAllPoints()
  f.mobPanel:SetPoint("TOPLEFT", L.RIGHT, top)
  f.detailsH = full - off
  f.detailsScroll:ClearAllPoints()
  f.detailsScroll:SetPoint("TOPLEFT", L.RIGHT, top - off)
  f.detailsScroll:SetSize(DETAILS_TEXT_W, f.detailsH)
  if not showMobs and f.mobPanel then f.mobPanel:Hide() end
  f.details:SetText(nav and Details.NavText(state, a) or Details.Text(state, a))
  UI.FitDetails(nav and "nav" or (a and tostring(state.areaIdx) or ""))
  if UI.KeepFarmHidden then UI.KeepFarmHidden() end
end

-- Orders one search result by the kind of item picked.
-- Herbs, ore, skinning: the gathering areas come first, then drops and vendors; Skinning leaves those out, as the
-- normal drop rate of a skinnable item is not what skinning gives.
-- Every source: vendors that are out of stock go (unless no vendor is left), then the best chance comes first.
local function arrange(res)
  if not res then return res end
  local key = Data.CATEGORIES[state.catIdx].key
  if key ~= "skin" and key ~= "herb" and key ~= "ore" then
    local kept = {}
    for _, a in ipairs(res.areas) do
      if not (a.kind == "vendor" and a.status == "out") then kept[#kept + 1] = a end
    end
    local vendors = 0
    for _, a in ipairs(kept) do if a.kind == "vendor" then vendors = vendors + 1 end end
    if vendors > 0 or (res.vendors or 0) == 0 then res.areas, res.vendors = kept, vendors end
    local order = {}
    for i, a in ipairs(res.areas) do order[a] = i end
    local function score(a)
      if a.kind == "vendor" then return a.status == "confirmed" and 1 or 0.999 end
      return a.chance or 0
    end
    table.sort(res.areas, function(a, b)
      local sa, sb = score(a), score(b)
      if sa ~= sb then return sa > sb end
      return order[a] < order[b]
    end)
    return res
  end
  local first, rest = {}, {}
  for _, a in ipairs(res.areas) do
    local skin = a.kind == "gather" and a.npcs and a.npcs[1] and a.npcs[1].label == "skin"
    if a.kind == "gather" and (key ~= "skin" or skin) then first[#first + 1] = a else rest[#rest + 1] = a end
  end
  if #first == 0 then return res end
  if key == "skin" then
    res.areas, res.vendors, res.drops, res.gathers = first, 0, 0, #first
    return res
  end
  for _, a in ipairs(rest) do first[#first + 1] = a end
  res.areas = first
  return res
end
-- Runs the search for the current zone and item and shows the result.
function UI.Recompute()
  if state.mode ~= "items" then
    if state.mode == "npcs" then
      UI.RenderDetails()
      UI.PushToMap()
    elseif state.mode == "lists" then UI.PlanList() else UI.RunDiscovery() end
    return
  end
  if state.zone and state.item then
    local radius = nil
    Jobs.Cancel(state.searchJob)
    Jobs.Cancel(state.suggestJob)
    state.searchJob = nil
    state.areaIdx = 1
    if UI.IsAnywhere() then
      -- vendors show at once, the zone-by-zone search finishes over the next frames
      state.searchJob = Planner.FindAnywhereAsync(state.item.id, radius, state.filter, function(res)
        state.result = arrange(res)
        if state.areaIdx > #state.result.areas then state.areaIdx = 1 end
        UI.RenderDetails()
        UI.PushToMap()
      end)
    else
      state.result = arrange(Planner.FindInZone(state.zone.id, state.item.id, radius, state.filter))
    end
  else
    state.result = nil
  end
  UI.RenderDetails()
  UI.PushToMap()
end

-- The "Navigate" button: hands the selected area or vendor to the navigation addon (Shortest Path Forever, TomTom or the
-- map pin). The farming session starts when you arrive.
function UI.StartNavigation()
  local a = UI.CurrentArea()
  if not a or not state.item then return end
  UI.PushToMap()
  FP.Nav.Start(a, state.item)
  if a.shopping then FP.Follow.Start(a) else FP.Follow.Stop() end
  state.navigating = { area = a }
  UI.RenderDetails()
end

-- The red cross in the details while navigating: takes the destination back and shows the details again.
function UI.StopNavigation()
  FP.Follow.Stop()
  if FP.Session.State() == "pending" then
    FP.Session.Stop(true)   -- cancels the navigation with it
  else
    FP.Nav.Cancel()
    FP.Map.ClearWaypoint()
  end
  state.navigating = nil
  UI.RenderDetails()
end

-- Sizes the scrolled details to their text; a new selection starts at the top.
local shownKey
function UI.FitDetails(key)
  local f = UI.frame
  local h = f.details:GetStringHeight()
  if type(h) == "number" then f.detailsContent:SetHeight(math.max(h + 8, f.detailsH or L.DETAILS_H)) end
  if key ~= shownKey then
    shownKey = key
    f.detailsScroll:SetVerticalScroll(0)
  end
end

-- Whether a farming session is counting (or paused), as opposed to none or one still waiting for you to arrive.
function UI.SessionRunning()
  local s = FP.Session.State()
  return s == "running" or s == "paused"
end

-- The "Start session" button: counts from now, without travelling first.
function UI.StartSessionHere()
  local a = UI.CurrentArea()
  if not a or a.kind == "vendor" or a.kind == "npc" or not state.item then
    UI.Chat("pick an item and a farming area in the window first, then start the session.")
    return
  end
  if a.shopping and FP.Session.State() ~= "pending" then
    local first = (a.stopItems or a.items)[1]
    FP.Session.StartNow(a, first.id, first.name)
    UI.Chat("session started for " .. first.name .. ". Stop it with the HUD or /farm stop.")
    return
  end
  if FP.Session.State() == "pending" then
    FP.Session.Start()
  else
    FP.Session.StartNow(a, state.item.id, state.item.name)
  end
  UI.Chat("session started for " .. state.item.name .. ". Stop it with the HUD or /farm stop.")
end
function UI.BuildResults(f)
  local x = L.RIGHT

  f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.summary:SetPoint("TOPLEFT", x, L.SUMMARY_Y)
  f.summary:SetSize(212, 42)
  f.summary:SetSpacing(2)
  f.summary:SetJustifyH("LEFT")
  f.summary:SetJustifyV("TOP")

  -- the details scroll with the mouse wheel; the scroll bar is hidden to leave the room to the text
  f.detailsScroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  local bar = f.detailsScroll.ScrollBar
  if type(bar) == "table" and bar.Hide then
    bar:Hide()
    bar.Show = function() end
  end
  f.detailsScroll:EnableMouseWheel(true)
  f.detailsScroll:SetPoint("TOPLEFT", x, L.DETAILS_Y)
  f.detailsScroll:SetSize(DETAILS_TEXT_W, L.DETAILS_H)
  f.detailsContent = CreateFrame("Frame", nil, f.detailsScroll)
  f.detailsContent:SetSize(DETAILS_TEXT_W, L.DETAILS_H)
  f.detailsScroll:SetScrollChild(f.detailsContent)
  f.details = f.detailsContent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.details:SetPoint("TOPLEFT", 0, 0)
  f.details:SetWidth(DETAILS_TEXT_W)
  f.details:SetJustifyH("LEFT")
  f.details:SetJustifyV("TOP")
  f.details:SetSpacing(2)
  FP.Mobs.Build(f)

  -- one card per result: the destination icon, the place or vendor and what it yields
  f.areaButtons = {}
  for i = 1, L.AREA_BTN_COUNT do
    local col, row = (i - 1) % L.AREA_BTN_COLS, math.floor((i - 1) / L.AREA_BTN_COLS)
    local b = W.Card(f, L.AREA_BTN_X + col * L.AREA_BTN_COL, L.AREA_BTN_Y - row * L.AREA_BTN_ROW,
      L.AREA_BTN_W, L.AREA_BTN_H, function() UI.SelectArea(i) end)
    b:SetScript("OnEnter", function(self)
      local a = state.result and state.result.areas[i]
      if not a then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(F.AreaTooltip(a))
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.areaButtons[i] = b
  end

  -- icon buttons at the bottom of the right column (the tooltip says what they do)
  local function actionButton(icon, bx, onClick, tip)
    return W.IconButton(f, icon, L.MAIN_BTN, bx, L.BOTTOM_BTN_Y, onClick, tip, "BOTTOMLEFT")
  end
  local side = L.SECTION_SIDE
  local first = side.x + (side.w - (3 * L.MAIN_BTN + 2 * L.MAIN_BTN_GAP)) / 2
  f.mapButton = actionButton("MapPin", first, function()
    local a = UI.CurrentArea()
    if not a then return end
    UI.PushToMap()
    Map.OpenZone(a.mapId)
  end, "Show on the world map: opens the map at the selected area and marks it.")
  f.goButton = actionButton("Navigate", first + L.MAIN_BTN + L.MAIN_BTN_GAP, UI.StartNavigation, function()
    if state.mode == "lists" then
      return "Plan farm list: go to the selected stop of the plan. When it is done the next stop is planned from where you are and navigation starts by itself. Uses your navigation addon (Shortest Path Forever, TomTom or the map pin)."
    end
    return "Navigate: sends the selected place to your navigation addon (Shortest Path Forever, TomTom or the map pin, see Settings > General). The session starts when you arrive."
  end)
  -- plays when no session runs, stops the running one
  f.startButton = actionButton("Play", first + 2 * (L.MAIN_BTN + L.MAIN_BTN_GAP), function()
    if UI.SessionRunning() then FP.Session.Stop() else UI.StartSessionHere() end
  end, function()
    if UI.SessionRunning() then return "Stop the running farming session and save it to the history." end
    return "Start session: start counting a farming session right now (time, drops, xp and gold) without travelling first. You can also stop and start it from the Session HUD."
  end)

  -- the farm list editor and favourite buttons sit in the right column's corner
  f.stopNav = W.CloseButton(f, -54, -74, L.FAV_SIZE, function() UI.StopNavigation() end, "Stop navigating and go back to the details")
  f.stopNav:Hide()
  f.editButton = W.IconButton(f, EDIT_ICON, L.FAV_SIZE, -54, -74, function() UI.EditList(not state.editing) end,
    function()
      return state.editing and "Done: save this farm list and plan it again."
        or "Edit this farm list: rename it, add and remove items, favourite or delete it."
    end, "TOPRIGHT")
  f.editButton:Hide()
  f.favButton = W.IconButton(f, "Favourite", L.FAV_SIZE, -18, -74, function()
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
end