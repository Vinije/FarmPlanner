local _, FP = ...

-- Map preview inside the farm window: zone art, clickable area markers, legend, and player dot.
local UI, Layout, Map, Format = FP.UI, FP.Layout, FP.Map, FP.UIFormat
local BLOB_TEXTURE = FP.Theme.TEX.BLOB

local function getOrCreateMarker(index)
  local art = UI.frame.previewArt
  local marker = art.markers[index]
  if marker then return marker end

  marker = CreateFrame("Button", nil, art.map)
  marker:SetFrameLevel(art.map:GetFrameLevel() + 2)

  marker.edge = marker:CreateTexture(nil, "ARTWORK")
  marker.edge:SetTexture(BLOB_TEXTURE)
  marker.edge:SetAllPoints()

  marker.fill = marker:CreateTexture(nil, "ARTWORK", nil, 1)
  marker.fill:SetTexture(BLOB_TEXTURE)
  marker.fill:SetPoint("TOPLEFT", 2, -2)
  marker.fill:SetPoint("BOTTOMRIGHT", -2, 2)

  marker.num = marker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  marker.num:SetPoint("CENTER")

  marker.pct = marker:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  marker.pct:SetPoint("CENTER")
  marker.pct:SetTextColor(1, 1, 1)

  marker.iconBg = marker:CreateTexture(nil, "OVERLAY", nil, 1)
  marker.iconBg:SetSize(30, 30)
  marker.iconBg:SetPoint("CENTER")
  marker.iconBg:SetTexture(BLOB_TEXTURE)
  marker.iconBg:SetVertexColor(0, 0, 0, 0.7)
  marker.iconBg:Hide()

  marker.icon = marker:CreateTexture(nil, "OVERLAY", nil, 2)
  marker.icon:SetSize(24, 24)
  marker.icon:SetPoint("CENTER")
  marker.icon:SetAtlas("Dungeon")
  marker.icon:Hide()

  marker:SetScript("OnClick", function(self)
    if self.index then UI.SelectArea(self.index) end
  end)
  marker:SetScript("OnEnter", function(self)
    local area = UI.state.result and UI.state.result.areas[self.index or 0]
    if not area then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(Format.ButtonLabel(self.index, area))
    GameTooltip:Show()
  end)
  marker:SetScript("OnLeave", function() GameTooltip:Hide() end)

  art.markers[index] = marker
  return marker
end

local function updatePlayerDot()
  local art = UI.frame and UI.frame.previewArt
  if not art or not art.me then return end
  local mapId, x, y = FP.Vendors.PlayerPosition()
  if art.mapId and mapId == art.mapId and art.w then
    art.me:ClearAllPoints()
    art.me:SetPoint("CENTER", art.map, "TOPLEFT", x * art.w, -y * art.h)
    art.me:Show()
  else
    art.me:Hide()
  end
end

function UI.RefreshArt()
  local frame, state = UI.frame, UI.state
  if not frame then return end

  local selectedArea = state.result and state.result.areas[state.areaIdx]
  local mapId = (state.zone and state.zone.id ~= 0 and state.zone.id) or (selectedArea and selectedArea.mapId) or nil

  if not mapId then
    frame.bgArt:Hide()
    frame.previewArt:Hide()
    frame.previewLegend:Hide()
    Map.DrawRoute(frame.previewArt.map, nil, 0, 0, false)
    frame.previewHint:SetText(
      state.mode == "npcs"
        and "Search an NPC above to see where it is on the map."
        or "Search an item above, or pick a zone, to see it on the map."
    )
    frame.previewHint:Show()
    return
  end

  frame.previewArt:Show()
  frame.previewLegend:Show()

  local hasBg = frame.bgArt:SetMap(mapId, frame:GetWidth() - 8, frame:GetHeight() - 8)
  if hasBg and FP.RouteView.Settings().backdrop then
    frame.bgArt:Show()
  else
    frame.bgArt:Hide()
  end

  local art = frame.previewArt
  local hasArt = art:SetMap(mapId, Layout.MAP_W, Layout.MAP_H)
  local mapW = hasArt and art.w or Layout.MAP_W
  local mapH = hasArt and art.h or Layout.MAP_H

  frame.preview:SetSize(mapW + 6, mapH + 6)
  local startX = Layout.LEFT + (Layout.MAP_W + 6 - (mapW + 6)) / 2
  frame.preview:ClearAllPoints()
  frame.preview:SetPoint("TOPLEFT", startX + Layout.LEGEND_W, Layout.MAP_Y)
  frame.previewLegend:ClearAllPoints()
  frame.previewLegend:SetPoint("TOPLEFT", frame.preview, "TOPLEFT", -Layout.LEGEND_W - 40, -8)
  UI.LayoutCards(frame, startX + Layout.LEGEND_W, mapW + 6)

  art.clip:SetSize(mapW, mapH)
  if hasArt then
    art.map:ClearAllPoints()
    art.map:SetPoint("TOPLEFT", art.clip, "TOPLEFT", 0, 0)
  end

  frame.previewHint:SetShown(not hasArt)
  if not hasArt then frame.previewHint:SetText("No map art available for this zone.") end

  local shownCount = 0
  if hasArt and state.result then
    local width, height = art.w, art.h
    for i, area in ipairs(state.result.areas) do
      if area.mapId == mapId then
        shownCount = shownCount + 1
        local marker = getOrCreateMarker(shownCount)
        marker.index = i
        local er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha, showLabels =
          FP.RouteView.AreaStyle(area, i == state.areaIdx, true)
        Map.PaintArea(marker, art.map, area, width, height, 4, er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha, 12)

        local hasRate = area.chance ~= nil and not area.discoverMode
        local dungeon = Format.DungeonOf(area)
        marker.icon:SetShown(dungeon ~= nil)
        if marker.iconBg then marker.iconBg:SetShown(dungeon ~= nil) end
        marker.num:SetShown(showLabels and not hasRate and not dungeon)
        marker.num:SetText(i)
        marker.pct:SetShown(showLabels and hasRate and not dungeon)
        marker.pct:SetText(hasRate and Format.Chance(area.chance) or "")
        marker:Show()
      end
    end
  end

  for i = shownCount + 1, #art.markers do art.markers[i]:Hide() end
  Map.DrawRoute(art.map, nil, art.w or 0, art.h or 0, false)
  updatePlayerDot()
  if UI.KeepFarmHidden then UI.KeepFarmHidden() end
end

function UI.PushToMap()
  local state = UI.state
  if state.result and #state.result.areas > 0 then
    Map.SetAreas(nil, state.result.areas, state.areaIdx)
  else
    Map.SetAreas(nil, {}, 1)
  end
  UI.RefreshArt()
end

function UI.RefreshPreview()
  if UI.frame then UI.RefreshArt() end
end

function UI.BuildPreview(frame)
  frame.bgArt = FP.MapArt.Create(frame, "cover", 0.14)
  frame.bgArt.clip:SetPoint("TOPLEFT", 4, -(Layout.HEADER_H + 2))
  frame.bgArt.clip:SetPoint("BOTTOMRIGHT", -4, 4)
  frame.bgArt.clip:Hide()

  frame.preview = FP.Widgets.Panel(frame, Layout.MAP_W + 6, Layout.MAP_H + 6, 0.7, 12)
  frame.preview:SetPoint("TOPLEFT", Layout.LEFT + Layout.LEGEND_W, Layout.MAP_Y)
  frame.previewArt = FP.MapArt.Create(frame.preview, "fit")
  frame.previewArt.markers = {}

  local playerDot = CreateFrame("Frame", nil, frame.previewArt.map)
  playerDot:SetSize(10, 10)
  playerDot:SetFrameLevel(frame.previewArt.map:GetFrameLevel() + 6)
  playerDot.tex = playerDot:CreateTexture(nil, "OVERLAY")
  playerDot.tex:SetAllPoints()
  playerDot.tex:SetTexture(BLOB_TEXTURE)
  playerDot.tex:SetVertexColor(1, 1, 1, 1)
  playerDot:Hide()
  frame.previewArt.me = playerDot

  local elapsed = 0
  frame.preview:SetScript("OnUpdate", function(_, deltaSeconds)
    elapsed = elapsed + deltaSeconds
    if elapsed < 0.5 then return end
    elapsed = 0
    updatePlayerDot()
  end)

  frame.previewArt.clip:SetPoint("TOPLEFT", 3, -3)
  frame.previewArt.clip:SetSize(Layout.MAP_W, Layout.MAP_H)
  frame.previewHint = frame.preview:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.previewHint:SetPoint("CENTER")
  frame.previewHint:SetWidth(420)
  frame.previewHint:SetText("Search an item above, or pick a zone, to see it on the map.")

  local legend = CreateFrame("Frame", nil, frame)
  local rowHeight = 20
  legend:SetSize(Layout.LEGEND_W - 6, #FP.RouteView.LEGEND * rowHeight)
  legend:SetPoint("TOPLEFT", frame.preview, "TOPLEFT", -Layout.LEGEND_W + 2, -8)

  for i, entry in ipairs(FP.RouteView.LEGEND) do
    local color = FP.RouteView.TYPE_COLORS[entry[1]].fill
    local swatch = legend:CreateTexture(nil, "ARTWORK")
    swatch:SetSize(10, 10)
    swatch:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight - 5)
    swatch:SetColorTexture(color[1], color[2], color[3], 1)

    local label = legend:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", swatch, "RIGHT", 6, 0)
    label:SetTextColor(0.85, 0.85, 0.85)
    label:SetText(entry[2])
  end
  frame.previewLegend = legend
end
