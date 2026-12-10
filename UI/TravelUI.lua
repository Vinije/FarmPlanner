local ADDON, FP = ...

-- The Travel tab: pick a destination and see the fastest way to get there.
local TU = {}
FP.TravelUI = TU

local MAX_RESULTS = 12

-- hooks.destination() returns the selected farm area as a destination table (or nil).
function TU.Create(parent, hooks)
  local T = FP.Travel
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetPoint("TOPLEFT", 8, -40)
  p:SetPoint("BOTTOMRIGHT", -8, 8)
  p:SetFrameLevel(parent:GetFrameLevel() + 50)
  p:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background" })
  p:SetBackdropColor(0.08, 0.08, 0.08, 1)
  p:EnableMouse(true)
  p:Hide()

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -8)
  title:SetText("Travel planner - where do you want to go?")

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

  local function renderResult(dest)
    p.dest = dest
    if not dest then
      p.result = nil
      p.text:SetText("Search a town, flight point or zone on the left, or use the selected farm area.")
      p.start:SetEnabled(false)
      return
    end
    local res, why = T.Plan(dest)
    p.result = res
    if not res then
      p.text:SetText(string.format("|cffffd100%s|r\n\n|cffff8080No route: %s.|r", dest.name, why))
      p.start:SetEnabled(false)
      return
    end
    local lines = { string.format("|cffffd100%s|r", dest.name), "" }
    for _, l in ipairs(T.Lines(res)) do lines[#lines + 1] = l end
    p.text:SetText(table.concat(lines, "\n"))
    p.start:SetEnabled(#res.best.steps > 0)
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
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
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
      renderResult(m)
      -- with the pin map open, show the map of the place that was picked (its pin is the destination)
      if p.mapShown then
        p.mapZone = m.m
        refreshMap()
      end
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

  p.farmButton = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.farmButton:SetSize(250, 22)
  p.farmButton:SetPoint("TOPLEFT", 360, -33)
  p.farmButton:SetText("Use the selected farm area")
  p.farmButton:SetScript("OnClick", function()
    local d = hooks.destination()
    if d then
      suppress = true
      box:SetText(d.name)
      suppress = false
      renderResult(d)
    else
      p.text:SetText("Pick an item and a result on the Farm tab first.")
    end
  end)

  p.speedButton = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.speedButton:SetSize(250, 22)
  p.speedButton:SetPoint("TOPLEFT", 360, -62)
  local function speedText()
    p.speedButton:SetText("Riding speed: " .. (T.SPEEDS[T.Settings().speed] or T.SPEEDS[2]).text)
  end
  p.speedButton:SetScript("OnClick", function()
    local s = T.Settings()
    s.speed = s.speed % #T.SPEEDS + 1
    speedText()
    renderResult(p.dest)
  end)
  speedText()

  setting(356, -90, "Use my hearthstone", "hearth", "Offers the hearthstone when you have one and it is not on a long cooldown.")
  setting(356, -114, "Use boats, zeppelins and the tram", "links", "Also considers the boats, zeppelins and the Deeprun Tram. Their times are averages including the wait.")

  -- hearthstone: the detected bind location, or a place you pick ("what if I rebind there")
  p.hearthText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.hearthText:SetPoint("TOPLEFT", 18, -334)
  p.hearthText:SetWidth(320)
  p.hearthText:SetJustifyH("LEFT")
  local function smallButton(text, x, y, w, onClick, tooltip)
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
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
  p.mapFrame:SetSize(MAP_W + 4, MAP_H + 4)
  p.mapFrame:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  p.mapFrame:SetBackdropColor(0, 0, 0, 0.8)
  p.mapFrame:Hide()
  p.mapArt = FP.MapArt.Create(p.mapFrame, "fit")
  p.mapArt.clip:SetPoint("TOPLEFT", 2, -2)
  p.mapArt.clip:SetSize(MAP_W, MAP_H)
  p.mapHint = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.mapHint:SetPoint("TOPLEFT", 360, -150)
  p.mapHint:SetWidth(440)
  p.mapHint:SetJustifyH("LEFT")
  p.mapHint:Hide()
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
  p.destDot, p.meDot = dot(1, 0.2, 0.2, 14), dot(1, 1, 1, 10)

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
    renderResult(dest)
    refreshMap()
  end)

  -- the route text sits beside the map while the pin map is open
  local function layoutText()
    p.text:ClearAllPoints()
    if p.mapShown then
      p.text:SetPoint("TOPLEFT", 812, -150)
      p.text:SetSize(300, 360)
    else
      p.text:SetPoint("TOPLEFT", 360, -150)
      p.text:SetSize(740, 360)
    end
  end

  function refreshMap()
    local m = p.mapZone
    if not m then
      local pm = FP.Vendors.PlayerPosition()
      m = (p.dest and p.dest.m) or pm
      p.mapZone = m
    end
    local art = p.mapArt
    local ok = m and art:SetMap(m, MAP_W, MAP_H)
    -- the map keeps its proportions, so shrink the frame and the clip to it (like the Farm tab preview)
    local mw, mh = ok and art.w or MAP_W, ok and art.h or MAP_H
    p.mapFrame:SetSize(mw + 4, mh + 4)
    art.clip:SetSize(mw, mh)
    if ok then
      art.map:ClearAllPoints()
      art.map:SetPoint("TOPLEFT", art.clip, "TOPLEFT", 0, 0)
    end
    p.mapMsg:SetText(ok and "" or "No map art for this place. Search another zone on the left.")
    p.mapHint:SetText(string.format("Click the map to drop the pin in |cffffd100%s|r (click again to move it). Search a zone on the left for another map.",
      (m and FP.Data.ZoneName(m)) or "?"))
    p.destDot:Hide()
    p.meDot:Hide()
    if ok then
      if p.dest and p.dest.m == m then
        p.destDot:ClearAllPoints()
        p.destDot:SetPoint("CENTER", art.map, "TOPLEFT", p.dest.x * art.w, -p.dest.y * art.h)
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

  -- the pin button: opens a zone map where you drop a pin as the destination
  p.mapButton = CreateFrame("Button", nil, p)
  p.mapButton:SetSize(26, 26)
  p.mapButton:SetPoint("TOPLEFT", 620, -31)
  p.mapButton:SetNormalTexture("Interface\\Icons\\INV_Misc_Map_01")
  p.mapButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  p.mapButton:SetScript("OnClick", function()
    p.mapShown = not p.mapShown
    p.mapFrame:SetShown(p.mapShown)
    p.mapHint:SetShown(p.mapShown)
    layoutText()
    if p.mapShown then refreshMap() end
  end)
  p.mapButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Drop a pin on a map: opens a zone map beside the route; click it to set the destination. Click again to hide the map.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  p.mapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local pinLabel = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pinLabel:SetPoint("LEFT", p.mapButton, "RIGHT", 6, 0)
  pinLabel:SetText("Pin on map")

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

  p.start = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.start:SetSize(120, 24)
  p.start:SetPoint("BOTTOMRIGHT", -140, 14)
  p.start:SetText("Start journey")
  p.start:SetScript("OnClick", function()
    if not (p.result and p.dest) then return end
    FP.Journey.StartTravel(p.dest, p.result)
  end)
  p.start:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Guides you through the steps one at a time on screen, with a waypoint for each (see Settings > Journey).", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  p.start:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local clear = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  clear:SetSize(100, 24)
  clear:SetPoint("BOTTOMRIGHT", -30, 14)
  clear:SetText("Stop journey")
  clear:SetScript("OnClick", function()
    FP.Journey.Stop()
    FP.Map.Clear()
  end)

  -- exposed for tests
  p.searchBox, p.matchButtons = box, buttons

  function p:SetDestination(dest)
    suppress = true
    box:SetText(dest and dest.name or "")
    suppress = false
    renderResult(dest)
  end

  p:SetScript("OnShow", function()
    p.mode = "dest"
    layoutText()
    if p.mapShown then refreshMap() end
    refreshHearth()
    refreshShortcuts()
    renderResult(p.dest)
  end)
  p.mode = "dest"
  refreshHearth()
  refreshShortcuts()
  renderResult(nil)
  return p
end
