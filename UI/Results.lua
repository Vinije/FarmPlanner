local ADDON, FP = ...

-- The results side of the farm window: the summary line, the result buttons, the details text and the action
-- buttons (navigate, show on map, start session, favourite). Also Recompute, which runs the search when the item,
-- zone, area size or a filter changes.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner, Map, Jobs = FP.Data, FP.Planner, FP.Map, FP.Jobs
local F, Details = FP.UIFormat, FP.Details
local state = UI.state

-- Selects result number i (from a button or a marker on the preview).
function UI.SelectArea(i)
  state.areaIdx = i
  UI.RenderDetails()
  Map.Select(i)
  UI.RefreshArt()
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
      b:Show()
      b:SetSelected(i == state.areaIdx)
    else
      b:Hide()
    end
  end

  local hasArea = a ~= nil
  f.mapButton:SetEnabled(hasArea)
  f.goButton:SetEnabled(hasArea)
  f.startButton:SetEnabled(hasArea and state.item ~= nil and a.kind ~= "vendor")
  f.favButton:SetEnabled(state.item ~= nil)
  if state.item then
    -- lit gold only for a favourite; otherwise a dim outline
    local fav = FP.Plan.IsFavorite(state.item.id)
    f.favButton:SetIcon(fav and "FavouriteOn" or "Favourite")
    f.favButton.icon:SetDesaturated(not fav)
    f.favButton.icon:SetAlpha(fav and 1 or 0.6)
  end

  f.details:SetText(Details.Text(state, a))
end

-- Runs the search for the current zone and item and shows the result.
function UI.Recompute()
  if state.zone and state.item then
    local radius = Planner.RADII[state.radiusIdx].value
    Jobs.Cancel(state.searchJob)
    Jobs.Cancel(state.suggestJob)
    state.searchJob = nil
    state.areaIdx = 1
    if UI.IsAnywhere() then
      -- vendors show at once, the zone-by-zone search finishes over the next frames
      state.searchJob = Planner.FindAnywhereAsync(state.item.id, radius, state.filter, function(res)
        state.result = res
        if state.areaIdx > #res.areas then state.areaIdx = 1 end
        UI.RenderDetails()
        UI.PushToMap()
      end)
    else
      state.result = Planner.FindInZone(state.zone.id, state.item.id, radius, state.filter)
    end
    if Planner.SuggestCached(state.item.id, radius) == nil then
      state.suggestJob = Planner.SuggestAsync(state.item.id, radius, UI.RenderDetails)
    end
  else
    state.result = nil
  end
  UI.frame.radiusButton:SetText("Area size: " .. Planner.RADII[state.radiusIdx].key)
  UI.RenderDetails()
  UI.PushToMap()
end

-- The selected result as a destination for the travel planner.
function UI.SelectedDestination()
  local a = UI.CurrentArea()
  if not a then return nil end
  local label = a.kind == "vendor" and a.vendor.name
    or ((state.item and state.item.name or "Farm area") .. " - " .. (a.zoneName or F.ZoneName(a)))
  -- rx, ry, ax, ay: the farm area itself (centre and size), so the Travel tab can show it on its map
  return { name = label, m = a.mapId, x = a.tx, y = a.ty, rx = a.rx, ry = a.ry, ax = a.x, ay = a.y }
end

-- The "Navigate" button: plans the way (hearthstone, flights, boats, riding) and starts a journey. The journey
-- panel on screen guides step by step and the farming session starts on arrival.
function UI.StartJourney()
  local a = UI.CurrentArea()
  if not a or not state.item then return end
  UI.PushToMap()
  FP.Journey.StartFor(a, state.item)
  -- the Travel tab shows the route and the map for the selected area; the journey panel guides on screen
  UI.frame.selectTab("travel")
end

-- The "Start session" button: counts from now, without travelling first.
function UI.StartSessionHere()
  local a = UI.CurrentArea()
  if not a or a.kind == "vendor" or not state.item then
    UI.Chat("pick an item and a farming area in the window first, then start the session.")
    return
  end
  local j = FP.Journey.Get()
  if j and not j.done and j.area == a then
    FP.Journey.StartSessionNow()
  else
    FP.Session.StartNow(a, state.item.id, state.item.name)
    UI.Chat("session started for " .. state.item.name .. ". Stop it with the HUD or /farm stop.")
  end
end
function UI.BuildResults(f)
  local x = L.RIGHT

  f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.summary:SetPoint("TOPLEFT", x, L.SUMMARY_Y)
  f.summary:SetSize(260, 34)
  f.summary:SetJustifyH("LEFT")
  f.summary:SetJustifyV("TOP")

  f.details = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.details:SetPoint("TOPLEFT", x, L.DETAILS_Y)
  f.details:SetSize(L.DETAILS_W, L.DETAILS_H)
  f.details:SetJustifyH("LEFT")
  f.details:SetJustifyV("TOP")
  f.details:SetSpacing(2)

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
  local first = side.x + (side.w - (2 * L.MAIN_BTN + L.MAIN_BTN_GAP)) / 2
  f.mapButton = actionButton("MapPin", first, function()
    local a = UI.CurrentArea()
    if not a then return end
    UI.PushToMap()
    Map.OpenZone(a.mapId)
  end, "Show on the world map: opens the map at the selected area and marks it.")
  f.goButton = actionButton("Navigate", first + L.MAIN_BTN + L.MAIN_BTN_GAP, UI.StartJourney,
    "Navigate: plans the way (hearthstone, flights, boats, riding) and guides you step by step. The session starts when you arrive.")

  -- smaller buttons under the result buttons
  local y = L.ACTION_Y
  f.favButton = W.IconButton(f, "Favourite", L.FAV_SIZE, -18, -74, function()
    if not state.item then return end
    FP.Plan.ToggleFavorite(state.item.id)
    UI.RenderDetails()
    if Data.CATEGORIES[state.catIdx].key == "fav" then UI.FiltersChanged() end
  end, "Favourite this item. Click again to remove it. Use the Favourites category next to the search box to find it quickly.", "TOPRIGHT")
  f.startButton = W.Button(f, "Start session", 14, y, 110, 22, UI.StartSessionHere,
    "Start counting a farming session right now (time, drops, xp and gold) without travelling first. You can also stop and start it from the Session HUD.")
end