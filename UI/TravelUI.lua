local ADDON, FP = ...

-- The Travel tab: pick a destination and see the fastest way to get there. It opens on the area selected on the
-- Farm tab (or says that nothing is selected), and always shows a map: the pin or the chosen area, or just the zone.
local TU = {}
FP.TravelUI = TU

local MAX_RESULTS = 12

-- hooks.destination() returns the selected farm area as a destination table (or nil); hooks.zone() the zone chosen
-- on the Farm tab (or nil).
function TU.Create(parent, hooks)
  local T = FP.Travel
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetPoint("TOPLEFT", 8, -(FP.Layout.HEADER_H + 2))
  p:SetPoint("BOTTOMRIGHT", -8, 8)
  p:SetFrameLevel(parent:GetFrameLevel() + 50)
  -- a fully opaque page: the tooltip texture is partly see-through, and the farm tab must not show behind this one
  local solid = p:CreateTexture(nil, "BACKGROUND")
  solid:SetAllPoints()
  solid:SetColorTexture(FP.Layout.PAGE_BG[1], FP.Layout.PAGE_BG[2], FP.Layout.PAGE_BG[3], 1)
  p:EnableMouse(true)
  p:Hide()

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -8)
  title:SetText("Travel planner - where do you want to go?")

  -- identifies the Farm tab's selection, to notice when it changed since the tab was last open
  local function keyOf(d)
    return d and string.format("%s:%.3f:%.3f", d.m, d.x, d.y) or "none"
  end

  local suppress = false
  local box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
  box:SetSize(310, 20)
  box:SetPoint("TOPLEFT", 18, -34)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Town, flight point or zone...")
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

  local buttons = {}
  local matches = {}
  local refreshHearth, refreshShortcuts, refreshMap

  -- source: "farm" (the Farm tab's selection), "search" (picked by name) or "pin" (dropped on the map)
  local function renderResult(dest, source)
    p.dest = dest
    p.destSource = dest and (source or p.destSource) or nil
    if not dest then
      p.result = nil
      p.text:SetText("|cffffd100Nothing is selected on the Farm tab.|r\n\nChoose where you want to go:\n"
        .. "  - search a town, flight point, dungeon or zone by name on the left, or\n"
        .. "  - click the map to drop a pin (search a zone first to show its map).")
      if p.refreshStop then p.refreshStop() end
      return
    end
    local res, why = T.Plan(dest)
    p.result = res
    if not res then
      p.text:SetText(string.format("|cffffd100%s|r\n\n|cffff8080No route: %s.|r", dest.name, why))
      if p.refreshStop then p.refreshStop() end
      return
    end
    local lines = { string.format("|cffffd100%s|r", dest.name), "" }
    for _, l in ipairs(T.Lines(res)) do lines[#lines + 1] = l end
    p.text:SetText(table.concat(lines, "\n"))
    p.ensureJourney(dest, res)
    -- Shortest Path Forever's own plan replaces this addon's estimate when it arrives
    T.External(res, dest, function()
      if p.result ~= res then return end
      local again = { string.format("|cffffd100%s|r", dest.name), "" }
      for _, l in ipairs(T.Lines(res)) do again[#again + 1] = l end
      p.text:SetText(table.concat(again, "\n"))
    end)
    -- terrain-aware ride times (Shortest Path Forever), shown when they arrive
    T.Refine(res, function()
      if p.result ~= res then return end
      local again = { string.format("|cffffd100%s|r", dest.name), "" }
      for _, l in ipairs(T.Lines(res)) do again[#again + 1] = l end
      p.text:SetText(table.concat(again, "\n"))
    end)
  end

  local function showMatches()
    matches = T.Search(box:GetText(), MAX_RESULTS)
    for i, b in ipairs(buttons) do
      local m = matches[i]
      if m then
        b:SetText(m.name)
        b.detail:SetText(m.detail or "")
        b:Show()
      else
        b:Hide()
      end
    end
  end

  -- only typing changes the list of matches, not text the addon puts in the box itself
  box:SetScript("OnTextChanged", function(self, userInput)
    hint:SetShown(self:GetText() == "")
    if userInput and not suppress then showMatches() end
  end)

  for i = 1, MAX_RESULTS do
    local b = FP.Widgets.NewButton(p)
    b:SetSize(310, 20)
    b:SetPoint("TOPLEFT", 18, -60 - (i - 1) * 22)
    b.detail = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.detail:SetPoint("RIGHT", -6, 0)
    b:SetScript("OnClick", function()
      local m = matches[i]
      if not m then return end
      if p.mode == "hearth" then
        if not m.node then
          p.text:SetText("Pick a town or flight point (not a whole zone) as the hearthstone location.")
          return
        end
        T.Settings().hearthAt = m.node
        p.mode = "dest"
        suppress = true
        box:SetText("")
        suppress = false
        showMatches()
        refreshHearth()
        renderResult(p.dest)
        return
      end
      suppress = true
      box:SetText(m.name)
      suppress = false
      renderResult(m, "search")
      refreshMap()
    end)
    b:Hide()
    buttons[i] = b
  end

  local function setting(x, y, text, key, tooltip)
    local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    local label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    label:SetText(text)
    cb:SetChecked(T.Settings()[key])
    cb:SetScript("OnClick", function(self)
      T.Settings()[key] = self:GetChecked() and true or false
      renderResult(p.dest)
    end)
    cb:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cb
  end

  p.farmButton = FP.Widgets.NewButton(p)
  p.farmButton:SetSize(250, 22)
  p.farmButton:SetPoint("TOPLEFT", 360, -33)
  p.farmButton:SetText("Use the selected farm area")
  p.farmButton:SetScript("OnClick", function()
    local d = hooks.destination()
    if d then
      p.syncedKey = keyOf(d)
      suppress = true
      box:SetText(d.name)
      suppress = false
      renderResult(d, "farm")
      refreshMap()
    else
      renderResult(nil)
    end
  end)

  -- the times follow whether you are mounted: when that changes, the route is planned again
  local wasMounted = IsMounted and IsMounted() or false
  local mountAcc = 0
  p:SetScript("OnUpdate", function(_, dt)
    mountAcc = mountAcc + dt
    if mountAcc < 1 then return end
    mountAcc = 0
    local now = IsMounted and IsMounted() or false
    if now ~= wasMounted then
      wasMounted = now
      if p:IsShown() and p.dest then renderResult(p.dest) end
    end
  end)

  setting(356, -90, "Use my hearthstone", "hearth", "Offers the hearthstone when you have one and it is not on a long cooldown.")
  setting(356, -114, "Use boats, zeppelins and the tram", "links", "Also considers the boats, zeppelins and the Deeprun Tram. Their times are averages including the wait.")

  -- hearthstone: the detected bind location, or a place you pick ("what if I rebind there")
  p.hearthText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.hearthText:SetPoint("TOPLEFT", 18, -334)
  p.hearthText:SetWidth(320)
  p.hearthText:SetJustifyH("LEFT")
  local function smallButton(text, x, y, w, onClick, tooltip)
    local b = FP.Widgets.NewButton(p)
    b:SetSize(w, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  smallButton("Set location...", 18, -352, 120, function()
    p.mode = "hearth"
    suppress = true
    box:SetText("")
    suppress = false
    box:SetFocus()
    hint:SetText("Type where your hearthstone is bound...")
    showMatches()
    refreshHearth()
  end, "Choose another place as your hearthstone location, to see what it would give you (for example after rebinding at an inn).")
  smallButton("Detect", 142, -352, 70, function()
    T.Settings().hearthAt = nil
    p.mode = "dest"
    refreshHearth()
    renderResult(p.dest)
  end, "Use the location your hearthstone is really bound to.")

  function refreshHearth()
    local s = T.Settings()
    hint:SetText(p.mode == "hearth" and "Type where your hearthstone is bound..." or "Town, flight point or zone...")
    if p.mode == "hearth" then
      p.hearthText:SetText("|cffffd100Pick the hearthstone location in the list above.|r")
    elseif s.hearthAt then
      p.hearthText:SetText("Hearthstone bound at: |cff40c0ff" .. s.hearthAt .. "|r (your choice)")
    else
      p.hearthText:SetText("Hearthstone bound at: |cff40ff40" .. (T.BindLocation() or "unknown") .. "|r (detected)")
    end
  end

  local shortcutTitle = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  shortcutTitle:SetPoint("TOPLEFT", 18, -384)
  shortcutTitle:SetText("Teleports you can use (ticked automatically when you know the spell):")
  shortcutTitle:SetWidth(320)
  shortcutTitle:SetJustifyH("LEFT")
  p.shortcutRows = {}

  function refreshShortcuts()
    local list = T.Teleports()
    for i, t in ipairs(list) do
      local row = p.shortcutRows[i]
      if not row then
        row = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        row:SetSize(22, 22)
        row:SetPoint("TOPLEFT", 14, -412 - (i - 1) * 22)
        row.label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.label:SetPoint("LEFT", row, "RIGHT", 2, 0)
        row:SetScript("OnClick", function(self)
          T.SetShortcut(self.key, self:GetChecked() and true or false)
          renderResult(p.dest)
        end)
        p.shortcutRows[i] = row
      end
      row.key = t.key
      row:SetChecked(t.enabled)
      row.label:SetText(t.label .. (t.known and "  |cff40ff40(known)|r" or "  |cff9d9d9d(not known)|r"))
      row:Show()
    end
    for i = #list + 1, #p.shortcutRows do
      p.shortcutRows[i]:Hide()
      p.shortcutRows[i].label:SetText("")
    end
  end

  -- pick a destination by clicking a zone map
  local MAP_W, MAP_H = 440, 330
  p.mapFrame = CreateFrame("Frame", nil, p, "BackdropTemplate")
  p.mapFrame:SetPoint("TOPLEFT", 358, -186)
  p.mapFrame:SetSize(MAP_W + 6, MAP_H + 6)
  p.mapFrame:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    tile = true, tileSize = 16,
  })
  p.mapFrame:SetBackdropColor(0, 0, 0, 0.8)
  FP.Widgets.GoldFrame(p.mapFrame, true)
  p.mapArt = FP.MapArt.Create(p.mapFrame, "fit")
  p.mapArt.clip:SetPoint("TOPLEFT", 3, -3)
  p.mapArt.clip:SetSize(MAP_W, MAP_H)
  p.mapHint = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.mapHint:SetPoint("TOPLEFT", 360, -150)
  p.mapHint:SetWidth(440)
  p.mapHint:SetJustifyH("LEFT")
  p.mapShown = true   -- the map is always there; kept as a field for the tests
  p.mapMsg = p.mapFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  p.mapMsg:SetPoint("CENTER")

  local function dot(r, g, b, size)
    local f = CreateFrame("Frame", nil, p.mapArt.map)
    f:SetSize(size, size)
    f:SetFrameLevel(p.mapArt.map:GetFrameLevel() + 5)
    f.tex = f:CreateTexture(nil, "OVERLAY")
    f.tex:SetAllPoints()
    f.tex:SetTexture("Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga")
    f.tex:SetVertexColor(r, g, b, 1)
    f:Hide()
    return f
  end
  -- the chosen farm area (a faint gold disc), the destination pin (red) and where the player stands (white)
  p.areaMark = dot(1, 0.8, 0.1, 20)
  p.areaMark.tex:SetAlpha(0.35)
  p.meDot = dot(1, 1, 1, 10)
  -- the destination pin: the map-pin icon, its tip on the destination
  p.destDot = CreateFrame("Frame", nil, p.mapArt.map)
  p.destDot:SetSize(22, 22)
  p.destDot:SetFrameLevel(p.mapArt.map:GetFrameLevel() + 6)
  p.destDot.tex = p.destDot:CreateTexture(nil, "OVERLAY")
  p.destDot.tex:SetAllPoints()
  p.destDot.tex:SetTexture(FP.Widgets.ICON_PATH .. "MapPinSmall.tga")
  p.destDot:Hide()

  local click = CreateFrame("Button", nil, p.mapArt.map)
  click:SetAllPoints(p.mapArt.map)
  click:SetFrameLevel(p.mapArt.map:GetFrameLevel() + 8)
  click:RegisterForClicks("LeftButtonUp")
  click:SetScript("OnClick", function(self)
    if not p.mapArt.mapId then return end
    local cx, cy = GetCursorPosition()
    local scale = self:GetEffectiveScale()
    local left, top = self:GetLeft(), self:GetTop()
    local w, h = self:GetWidth(), self:GetHeight()
    if not (left and top and w > 0 and h > 0) then return end
    local x = math.min(1, math.max(0, (cx / scale - left) / w))
    local y = math.min(1, math.max(0, (top - cy / scale) / h))
    local zone = FP.Data.ZoneName(p.mapArt.mapId) or "map"
    local dest = { name = string.format("%s (%.0f, %.0f)", zone, x * 100, y * 100), m = p.mapArt.mapId, x = x, y = y }
    suppress = true
    box:SetText(dest.name)
    suppress = false
    renderResult(dest, "pin")
    refreshMap()
  end)

  -- the route text sits beside the map
  local function layoutText()
    p.text:ClearAllPoints()
    p.text:SetPoint("TOPLEFT", 812, -150)
    p.text:SetSize(300, 360)
  end

  -- Which zone map to show: the destination's, else the zone chosen on the Farm tab, else where the player is.
  function refreshMap()
    local m = p.dest and p.dest.m
    if not m and hooks.zone then m = hooks.zone() end
    if not m then m = (FP.Vendors.PlayerPosition()) end
    p.mapZone = m
    local art = p.mapArt
    local ok = m and art:SetMap(m, MAP_W, MAP_H)
    -- the map keeps its proportions, so shrink the frame and the clip to it (like the Farm tab preview)
    local mw, mh = ok and art.w or MAP_W, ok and art.h or MAP_H
    p.mapFrame:SetSize(mw + 6, mh + 6)
    art.clip:SetSize(mw, mh)
    if ok then
      art.map:ClearAllPoints()
      art.map:SetPoint("TOPLEFT", art.clip, "TOPLEFT", 0, 0)
    end
    p.mapMsg:SetText(ok and "" or "No map art for this place. Search another zone on the left.")
    local zoneLabel = "|cffffd100" .. ((m and FP.Data.ZoneName(m)) or "?") .. "|r"
    if p.destSource == "farm" then
      p.mapHint:SetText("The area you selected on the Farm tab, in " .. zoneLabel .. ". Click the map to drop a pin elsewhere.")
    elseif p.dest then
      p.mapHint:SetText("Your destination in " .. zoneLabel .. ". Click the map to move the pin.")
    else
      p.mapHint:SetText(zoneLabel .. ": click the map to drop a pin, or search a place on the left.")
    end
    p.areaMark:Hide()
    p.destDot:Hide()
    p.meDot:Hide()
    if ok then
      if p.dest and p.dest.m == m then
        if p.dest.rx and p.dest.ax then
          p.areaMark:SetSize(math.max(2 * p.dest.rx * art.w, 14), math.max(2 * p.dest.ry * art.h, 14))
          p.areaMark:ClearAllPoints()
          p.areaMark:SetPoint("CENTER", art.map, "TOPLEFT", p.dest.ax * art.w, -p.dest.ay * art.h)
          p.areaMark:Show()
        end
        p.destDot:ClearAllPoints()
        p.destDot:SetPoint("BOTTOM", art.map, "TOPLEFT", p.dest.x * art.w, -p.dest.y * art.h)
        p.destDot:Show()
      end
      local pm, px, py = FP.Vendors.PlayerPosition()
      if pm == m then
        p.meDot:ClearAllPoints()
        p.meDot:SetPoint("CENTER", art.map, "TOPLEFT", px * art.w, -py * art.h)
        p.meDot:Show()
      end
    end
    -- the clip area sits inside the frame, centred
    p.mapArt:Show()
  end

  p.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  p.text:SetPoint("TOPLEFT", 360, -150)
  p.text:SetSize(740, 360)
  p.text:SetJustifyH("LEFT")
  p.text:SetJustifyV("TOP")
  p.text:SetSpacing(3)

  p.note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.note:SetPoint("BOTTOMLEFT", 360, 16)
  p.note:SetWidth(560)
  p.note:SetJustifyH("LEFT")
  p.note:SetText("Times are estimates. Flight points are approximate until you open a flight master's map: then yours are learned exactly. Teleport spells need their reagents; the planner does not check them.")

  -- The journey is always on while a destination is selected (a pin, a place or the farm area): it starts by itself
  -- and is stopped with the close button of the journey panel or with the button below the route.
  local J = FP.Journey
  function p.ensureJourney(dest, res)
    if #res.best.steps == 0 then if p.refreshStop then p.refreshStop() end return end
    local key = J.DestKey(dest.m, dest.x, dest.y)
    local j = J.Get()
    if p.stoppedKey ~= key and not (j and not j.done and j.destKey == key) then
      local area = p.destSource == "farm" and FP.UI.CurrentArea() or nil
      local item = FP.UI.state and FP.UI.state.item
      if area and item then J.StartFor(area, item) else J.StartTravel(dest, res) end
    end
    if p.refreshStop then p.refreshStop() end
  end

  -- the close icon sits centred under the route description (the text column is 300 wide, from x = 812)
  p.stopBtn = FP.Widgets.IconButton(p, "Close", 36, 812 + 150 - 18, -516, function() FP.UI.StopJourney() end,
    "Stop the journey")
  function p.refreshStop()
    local j = J.Get()
    p.stopBtn:SetShown(j ~= nil and not j.done)
  end
  J.OnChange(function() if p.refreshStop then p.refreshStop() end end)

  -- exposed for tests
  p.searchBox, p.matchButtons = box, buttons

  -- Shows a destination chosen from outside (source defaults to "search").
  function p:SetDestination(dest, source)
    p.syncedKey = keyOf(hooks.destination())
    suppress = true
    box:SetText(dest and dest.name or "")
    suppress = false
    renderResult(dest, source or "search")
    refreshMap()
  end

  -- When the tab opens: follow the Farm tab's selection if it changed since last time (so the tab always starts
  -- on what is selected there), otherwise keep the place the player chose here.
  p:SetScript("OnShow", function()
    p.mode = "dest"
    local d = hooks.destination()
    local key = keyOf(d)
    layoutText()
    refreshHearth()
    refreshShortcuts()
    if key ~= p.syncedKey then
      p.syncedKey = key
      if d then
        suppress = true
        box:SetText(d.name)
        suppress = false
        renderResult(d, "farm")
      elseif p.destSource == "farm" then
        suppress = true
        box:SetText("")
        suppress = false
        renderResult(nil)
      else
        renderResult(p.dest)
      end
    else
      renderResult(p.dest)
    end
    refreshMap()
  end)
  p.mode = "dest"
  refreshHearth()
  refreshShortcuts()
  renderResult(nil)
  refreshMap()
  return p
end
