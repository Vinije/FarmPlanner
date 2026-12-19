local ADDON, FP = ...

-- The results side of the farm window: the summary line, the result buttons, the details text and the action
-- buttons (navigate, show on map, start session, favourite). Also Recompute, which runs the search when the item,
-- zone, area size or a filter changes.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Map, Jobs = FP.Data, FP.Planner, FP.Map, FP.Jobs
local F, Details = FP.UIFormat, FP.Details
local state = UI.state

local EDIT_ICON = FP.Theme.TEX.EDIT_ICON
local DONE_ICON = FP.Theme.TEX.DONE_ICON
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

-- Index of the first card shown, kept inside the results; the result and the selection pull it into view.
local function cardOffset(f)
  local count = state.result and #state.result.areas or 0
  local per = L.CARD_COUNT
  local off = f.cardOffset or 0
  if state.result ~= f.cardsFor then
    f.cardsFor, f.cardsIdx, off = state.result, nil, 0
  end
  if state.areaIdx ~= f.cardsIdx then
    f.cardsIdx = state.areaIdx
    if state.areaIdx < off + 1 then off = state.areaIdx - 1
    elseif state.areaIdx > off + per then off = state.areaIdx - per end
  end
  f.cardOffset = math.max(0, math.min(off, count - per))
  return f.cardOffset, count
end

-- Moves the row of cards by one page (dir -1 or 1).
function UI.PageCards(dir)
  local f = UI.frame
  f.cardOffset = (f.cardOffset or 0) + dir * L.CARD_COUNT
  UI.RenderDetails()
end

-- The rate line under the actions: what the player's own sessions here gave.
local function personalLine(a)
  if not (a and state.item and state.item.id and state.item.id > 0 and a.mapId) or a.kind == "vendor" or a.kind == "npc" then
    return ""
  end
  local rate, n = Planner.Measured(state.item.id, a.mapId)
  if not rate then return "|cff9d9d9dNo recorded sessions here yet|r" end
  return string.format("Your average: |cff40c0ff~%.0f/hr|r (%d recorded session%s)", rate, n, n == 1 and "" or "s")
end

-- Updates every widget that depends on the selected item and result.
function UI.RenderDetails()
  local f = UI.frame
  local a = UI.CurrentArea()

  f.summary:SetText(Details.Summary(state))
  f.personal:SetText(personalLine(a))

  local off, count = cardOffset(f)
  for i, b in ipairs(f.areaButtons) do
    local idx = off + i
    local area = state.result and state.result.areas[idx]
    if area then
      local title, place, stat, travel = F.CardLines(idx, area)
      b.title:SetText(title)
      b.place:SetText(place)
      b.stat:SetText(stat)
      b.travel:SetText(travel)
      b.num:SetText(idx)
      b.index = idx
      b:SetAreaColor(FP.RouteView.AreaStyle(area, idx == state.areaIdx, true))
      b:Show()
      b:SetSelected(idx == state.areaIdx)
    else
      b.index = nil
      b:Hide()
    end
  end
  local paged = count > L.CARD_COUNT
  f.prevCards:SetShown(paged)
  f.nextCards:SetShown(paged)
  f.prevCards:SetEnabled(off > 0)
  f.nextCards:SetEnabled(off + L.CARD_COUNT < count)

  local hasArea = a ~= nil
  local lists = state.mode == "lists"
  local editing = lists and state.editing
  f.mapButton:SetEnabled(hasArea and not editing)
  f.goButton:SetEnabled(hasArea and not editing)
  local running = UI.SessionRunning()
  f.startButton:SetText(running and "Stop Session" or "Start Session")
  f.startButton:SetButtonIcon(running and FP.Theme.TEX.STOP_ICON or FP.Theme.TEX.START_ICON)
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
  -- the mob filters mean nothing for a farm list or an NPC
  UI.ShowFilters(not (lists or state.mode == "npcs"))
  local top = L.DETAILS_Y
  f.listEditor:ClearAllPoints()
  f.listEditor:SetPoint("TOPLEFT", L.RIGHT, top)
  f.listEditor:SetShown(editing == true)
  f.detailsScroll:SetShown(not editing)
  local showMobs = not editing and nav == nil and FP.Mobs.Update(f, state, a)
  local mobsH = showMobs and (f.mobPanel.height + 6) or 0
  f.mobPanel:ClearAllPoints()
  f.mobPanel:SetPoint("TOPLEFT", L.RIGHT, top)
  f.detailsH = L.DETAILS_H - mobsH
  f.detailsScroll:ClearAllPoints()
  f.detailsScroll:SetPoint("TOPLEFT", L.RIGHT, top - mobsH)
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
-- Stretches the row of cards and its two arrows over the map preview, which starts at x and is width wide (the map
-- keeps its proportions, so the preview changes size from zone to zone).
function UI.LayoutCards(f, x, width)
  if not f.prevCards then return end
  local gap = L.CARD_GAP
  local cardW = math.max(100, math.floor((width - 2 * (L.ARROW_W + gap) - (L.CARD_COUNT - 1) * gap) / L.CARD_COUNT))
  f.prevCards:ClearAllPoints()
  f.prevCards:SetPoint("TOPLEFT", x, L.CARD_Y)
  f.nextCards:ClearAllPoints()
  f.nextCards:SetPoint("TOPLEFT", x + width - L.ARROW_W, L.CARD_Y)
  local start = x + L.ARROW_W + gap + (width - 2 * (L.ARROW_W + gap) - L.CARD_COUNT * cardW - (L.CARD_COUNT - 1) * gap) / 2
  for i, b in ipairs(f.areaButtons) do
    b:SetWidth(cardW)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", start + (i - 1) * (cardW + gap), L.CARD_Y)
  end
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

  -- one card per result, four at a time; the arrows at the sides page through the rest
  f.areaButtons = {}
  for i = 1, L.CARD_COUNT do
    local b = W.Card(f, L.CARD_X + (i - 1) * (L.CARD_W + L.CARD_GAP), L.CARD_Y, L.CARD_W, L.CARD_H, function(self)
      if self.index then UI.SelectArea(self.index) end
    end)
    b:SetScript("OnEnter", function(self)
      local a = state.result and state.result.areas[self.index or 0]
      if not a then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(F.AreaTooltip(a))
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.areaButtons[i] = b
  end
  f.prevCards = W.ArrowButton(f, "prev", L.ARROW_LEFT_X, L.CARD_Y, L.ARROW_W, L.CARD_H, function() UI.PageCards(-1) end,
    "Previous destinations")
  f.nextCards = W.ArrowButton(f, "next", L.ARROW_RIGHT_X, L.CARD_Y, L.ARROW_W, L.CARD_H, function() UI.PageCards(1) end,
    "More destinations")
  UI.LayoutCards(f, L.LEFT + L.LEGEND_W, L.MAP_W + 6)

  -- the personal rate and the three actions at the bottom of the right column (the tooltip says what they do)
  f.personal = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.personal:SetPoint("BOTTOMLEFT", x, L.PERSONAL_Y)
  f.personal:SetWidth(L.DETAILS_W)
  f.personal:SetJustifyH("LEFT")
  local function actionButton(slot, text, onClick, tip, primary, icon)
    return W.ActionButton(f, text, x + slot * (L.ACTION_W + L.ACTION_GAP), L.ACTION_Y, L.ACTION_W, L.ACTION_H, onClick, tip,
      "BOTTOMLEFT", primary, icon)
  end
  f.mapButton = actionButton(0, "Mark on Map", function()
    local a = UI.CurrentArea()
    if not a then return end
    UI.PushToMap()
    Map.OpenZone(a.mapId)
  end, "Show on the world map: opens the map at the selected area and marks it.", nil, FP.Theme.TEX.MARK_ICON)
  f.goButton = actionButton(1, "Navigate", UI.StartNavigation, function()
    if state.mode == "lists" then
      return "Plan farm list: go to the selected stop of the plan. When it is done the next stop is planned from where you are and navigation starts by itself. Uses your navigation addon (Shortest Path Forever, TomTom or the map pin)."
    end
    return "Navigate: sends the selected place to your navigation addon (Shortest Path Forever, TomTom or the map pin, see Settings > General). The session starts when you arrive."
  end, nil, FP.Theme.TEX.NAVIGATE_ICON)
  -- starts when no session runs, stops the running one
  f.startButton = actionButton(2, "Start Session", function()
    if UI.SessionRunning() then FP.Session.Stop() else UI.StartSessionHere() end
  end, function()
    if UI.SessionRunning() then return "Stop the running farming session and save it to the history." end
    return "Start session: start counting a farming session right now (time, drops, xp and gold) without travelling first. You can also stop and start it from the Session HUD."
  end, true, FP.Theme.TEX.START_ICON)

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