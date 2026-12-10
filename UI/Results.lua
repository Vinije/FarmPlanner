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
      b:SetText(F.ButtonLabel(i, area))
      b:Show()
      if i == state.areaIdx then b:LockHighlight() else b:UnlockHighlight() end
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
    f.favButton:SetText(FP.Plan.IsFavorite(state.item.id) and "Unfavourite" or "Favourite")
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
  return { name = label, m = a.mapId, x = a.tx, y = a.ty }
end

-- The "Navigate" button: plans the way (hearthstone, flights, boats, riding) and starts a journey. The journey
-- panel on screen guides step by step and the farming session starts on arrival.
function UI.StartJourney()
  local a = UI.CurrentArea()
  if not a or not state.item then return end
  UI.PushToMap()
  FP.Journey.StartFor(a, state.item)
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
  f.summary:SetSize(300, 34)
  f.summary:SetJustifyH("LEFT")
  f.summary:SetJustifyV("TOP")

  f.details = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.details:SetPoint("TOPLEFT", x, L.DETAILS_Y)
  f.details:SetSize(L.DETAILS_W, L.DETAILS_H)
  f.details:SetJustifyH("LEFT")
  f.details:SetJustifyV("TOP")
  f.details:SetSpacing(2)

  -- one button per result
  f.areaButtons = {}
  for i = 1, 9 do
    local col, row = (i - 1) % L.AREA_BTN_COLS, math.floor((i - 1) / L.AREA_BTN_COLS)
    local b = W.Button(f, "", L.AREA_BTN_X + col * L.AREA_BTN_COL, L.AREA_BTN_Y - row * L.AREA_BTN_ROW,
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

  -- big buttons at the bottom of the right column
  local function actionButton(text, bx, onClick)
    return W.Button(f, text, bx, L.BOTTOM_BTN_Y, 96, 26, onClick, nil, "BOTTOMLEFT")
  end
  f.mapButton = actionButton("Show on map", x, function()
    local a = UI.CurrentArea()
    if not a then return end
    UI.PushToMap()
    Map.OpenZone(a.mapId)
  end)
  f.goButton = actionButton("Navigate", x + 100, UI.StartJourney)
  actionButton("Clear", x + 200, function() Map.Clear() end)

  -- smaller buttons under the result buttons
  local y = L.ACTION_Y
  f.favButton = W.Button(f, "Favourite", 14, y, 96, 22, function()
    if not state.item then return end
    FP.Plan.ToggleFavorite(state.item.id)
    UI.RenderDetails()
    if Data.CATEGORIES[state.catIdx].key == "fav" then UI.FiltersChanged() end
  end, "Mark this item as a favourite. Use the Favourites category next to the search box to find it quickly.")
  f.startButton = W.Button(f, "Start session", 112, y, 110, 22, UI.StartSessionHere,
    "Start counting a farming session right now (time, drops, xp and gold) without travelling first. You can also stop and start it from the Session HUD.")
end