local ADDON, FP = ...

-- The map preview in the farm window: the zone's map with every result area drawn on it (clickable), the
-- route of the selected area when enabled, and a white dot where the player stands. Also pushes the results
-- to the real world map.
local UI, L, Map, F = FP.UI, FP.Layout, FP.Map, FP.UIFormat

local BLOB = FP.Theme.TEX.BLOB

local function marker(i)
  local art = UI.frame.previewArt
  local m = art.markers[i]
  if m then return m end
  m = CreateFrame("Button", nil, art.map)
  m:SetFrameLevel(art.map:GetFrameLevel() + 2)
  m.edge = m:CreateTexture(nil, "ARTWORK")
  m.edge:SetTexture(BLOB)
  m.edge:SetAllPoints()
  m.fill = m:CreateTexture(nil, "ARTWORK", nil, 1)
  m.fill:SetTexture(BLOB)
  m.fill:SetPoint("TOPLEFT", 2, -2)
  m.fill:SetPoint("BOTTOMRIGHT", -2, 2)
  m.num = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  m.num:SetPoint("CENTER")
  -- the drop rate is white and larger so it stands out from the area colour
  m.pct = m:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  m.pct:SetPoint("CENTER")
  m.pct:SetTextColor(1, 1, 1)
  m:SetScript("OnClick", function(self)
    if self.index then UI.SelectArea(self.index) end
  end)
  m:SetScript("OnEnter", function(self)
    local a = UI.state.result and UI.state.result.areas[self.index or 0]
    if not a then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(F.ButtonLabel(self.index, a))
    GameTooltip:Show()
  end)
  m:SetScript("OnLeave", function() GameTooltip:Hide() end)
  art.markers[i] = m
  return m
end

local function updatePlayerDot()
  local art = UI.frame and UI.frame.previewArt
  if not art or not art.me then return end
  local m, x, y = FP.Vendors.PlayerPosition()
  if art.mapId and m == art.mapId and art.w then
    art.me:ClearAllPoints()
    art.me:SetPoint("CENTER", art.map, "TOPLEFT", x * art.w, -y * art.h)
    art.me:Show()
  else
    art.me:Hide()
  end
end

-- Redraws the preview (and the dimmed background map) for the current state.
function UI.RefreshArt()
  local f, state = UI.frame, UI.state
  if not f then return end
  local sel = state.result and state.result.areas[state.areaIdx]
  local mapId = state.zone and state.zone.id ~= 0 and state.zone.id or (sel and sel.mapId) or nil

  if not mapId then
    f.bgArt:Hide()
    f.previewArt:Hide()
    f.previewLegend:Hide()
    Map.DrawRoute(f.previewArt.map, nil, 0, 0, false)
    f.previewHint:SetText(UI.state.mode == "npcs" and "Search an NPC above to see where it is on the map."
      or "Search an item above, or pick a zone, to see it on the map.")
    f.previewHint:Show()
    return
  end
  f.previewArt:Show()
  f.previewLegend:Show()
  local okBg = f.bgArt:SetMap(mapId, f:GetWidth() - 8, f:GetHeight() - 8)
  if okBg and FP.RouteView.Settings().backdrop then f.bgArt:Show() else f.bgArt:Hide() end
  local ok = f.previewArt:SetMap(mapId, L.MAP_W, L.MAP_H)
  -- the map keeps its proportions, so shrink the border and the clip to it and centre the result
  local art = f.previewArt
  local w, h = ok and art.w or L.MAP_W, ok and art.h or L.MAP_H
  f.preview:SetSize(w + 6, h + 6)
  -- the legend and the map are centred together in the section
  local start = L.LEFT + (L.MAP_W + 6 - (w + 6)) / 2
  f.preview:ClearAllPoints()
  f.preview:SetPoint("TOPLEFT", start + L.LEGEND_W, L.MAP_Y)
  f.previewLegend:ClearAllPoints()
  f.previewLegend:SetPoint("TOPLEFT", f.preview, "TOPLEFT", -L.LEGEND_W - 40, -8)
  UI.LayoutCards(f, start + L.LEGEND_W, w + 6)
  art.clip:SetSize(w, h)
  if ok then
    art.map:ClearAllPoints()
    art.map:SetPoint("TOPLEFT", art.clip, "TOPLEFT", 0, 0)
  end
  f.previewHint:SetShown(not ok)
  if not ok then f.previewHint:SetText("No map art available for this zone.") end

  local n = 0
  if ok and state.result then
    local W, H = art.w, art.h
    for i, a in ipairs(state.result.areas) do
      if a.mapId == mapId then
        n = n + 1
        local m = marker(n)
        m.index = i
        local r1, g1, b1, r2, g2, b2, fillA, edgeA, labels = FP.RouteView.AreaStyle(a, i == state.areaIdx, true)
        Map.PaintArea(m, art.map, a, W, H, 4, r1, g1, b1, r2, g2, b2, fillA, edgeA, 12)
        -- the drop rate is the label; areas without one (the rankings) keep their number
        local rate = a.chance ~= nil and not a.discoverMode
        m.num:SetShown(labels and not rate)
        m.num:SetText(i)
        m.pct:SetShown(labels and rate)
        m.pct:SetText(rate and F.Chance(a.chance) or "")
        m:Show()
      end
    end
  end
  for i = n + 1, #art.markers do art.markers[i]:Hide() end
  Map.DrawRoute(art.map, nil, art.w or 0, art.h or 0, false)
  updatePlayerDot()
  if UI.KeepFarmHidden then UI.KeepFarmHidden() end
end

-- Sends the current results to the real world map and redraws the preview.
function UI.PushToMap()
  local state = UI.state
  if state.result and #state.result.areas > 0 then
    Map.SetAreas(nil, state.result.areas, state.areaIdx)
  else
    Map.SetAreas(nil, {}, 1)
  end
  UI.RefreshArt()
end

-- Redraws the preview only if the window exists (used by the settings page).
function UI.RefreshPreview()
  if UI.frame then UI.RefreshArt() end
end

-- Builds the preview widgets on the window f.
function UI.BuildPreview(f)
  -- the selected zone's map, dimmed, behind everything else
  f.bgArt = FP.MapArt.Create(f, "cover", 0.14)
  f.bgArt.clip:SetPoint("TOPLEFT", 4, -(L.HEADER_H + 2))
  f.bgArt.clip:SetPoint("BOTTOMRIGHT", -4, 4)
  f.bgArt.clip:Hide()

  f.preview = FP.Widgets.Panel(f, L.MAP_W + 6, L.MAP_H + 6, 0.7, 12)
  f.preview:SetPoint("TOPLEFT", L.LEFT + L.LEGEND_W, L.MAP_Y)
  f.previewArt = FP.MapArt.Create(f.preview, "fit")
  f.previewArt.markers = {}
  -- white dot: where you stand, to check the preview against the real world map
  local me = CreateFrame("Frame", nil, f.previewArt.map)
  me:SetSize(10, 10)
  me:SetFrameLevel(f.previewArt.map:GetFrameLevel() + 6)
  me.tex = me:CreateTexture(nil, "OVERLAY")
  me.tex:SetAllPoints()
  me.tex:SetTexture(BLOB)
  me.tex:SetVertexColor(1, 1, 1, 1)
  me:Hide()
  f.previewArt.me = me
  local acc = 0
  f.preview:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    updatePlayerDot()
  end)
  f.previewArt.clip:SetPoint("TOPLEFT", 3, -3)
  f.previewArt.clip:SetSize(L.MAP_W, L.MAP_H)
  f.previewHint = f.preview:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.previewHint:SetPoint("CENTER")
  f.previewHint:SetWidth(420)
  f.previewHint:SetText("Search an item above, or pick a zone, to see it on the map.")

  -- legend left of the preview: a coloured square per area type, one per row
  local legend = CreateFrame("Frame", nil, f)
  local ROW = 20
  legend:SetSize(L.LEGEND_W - 6, #FP.RouteView.LEGEND * ROW)
  legend:SetPoint("TOPLEFT", f.preview, "TOPLEFT", -L.LEGEND_W + 2, -8)
  for i, entry in ipairs(FP.RouteView.LEGEND) do
    local c = FP.RouteView.TYPE_COLORS[entry[1]].fill
    local sq = legend:CreateTexture(nil, "ARTWORK")
    sq:SetSize(10, 10)
    sq:SetPoint("TOPLEFT", 0, -(i - 1) * ROW - 5)
    sq:SetColorTexture(c[1], c[2], c[3], 1)
    local text = legend:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", sq, "RIGHT", 6, 0)
    text:SetTextColor(0.85, 0.85, 0.85)
    text:SetText(entry[2])
  end
  f.previewLegend = legend
end
