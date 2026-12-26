local _, FP = ...

local Map = {}
FP.Map = Map

local BLOB_TEXTURE = FP.Theme.TEX.BLOB
local POLL_INTERVAL_SEC = 0.25
local CORE_LINE_PX = 2
local FIELD_THRESHOLD = 0.13
local FILL_ROW_PX = 2
local ELLIPSE_STEPS = 40

local MARCHING_CASES = {
  [1] = { 4, 1 }, [2] = { 1, 2 }, [3] = { 4, 2 }, [4] = { 2, 3 },
  [5] = { 4, 1, 2, 3 }, [6] = { 1, 3 }, [7] = { 4, 3 }, [8] = { 3, 4 },
  [9] = { 1, 3 }, [10] = { 1, 2, 3, 4 }, [11] = { 2, 3 }, [12] = { 2, 4 },
  [13] = { 1, 2 }, [14] = { 4, 1 },
}

local mapState = { mapId = nil, areas = {}, selected = 1 }
local overlayFrame
local tomtomWaypointUid
local ownMapPin -- { m, x, y } for pins placed by this addon

function Map.IsOwnPin(mapId, x, y)
  return ownMapPin ~= nil
    and ownMapPin.m == mapId
    and math.abs(ownMapPin.x - x) < 0.002
    and math.abs(ownMapPin.y - y) < 0.002
end

local function ensureWorldMap()
  if not _G.WorldMapFrame and _G.UIParentLoadAddOn then
    pcall(_G.UIParentLoadAddOn, "Blizzard_WorldMap")
  end
  return _G.WorldMapFrame
end

local function getMapChild()
  local worldMap = ensureWorldMap()
  local scrollContainer = worldMap and worldMap.ScrollContainer
  return scrollContainer and scrollContainer.Child or nil
end

local function getCurrentMapId()
  local worldMap = _G.WorldMapFrame
  if worldMap and worldMap.GetMapID then
    local ok, mapId = pcall(worldMap.GetMapID, worldMap)
    if ok and type(mapId) == "number" then return mapId end
  end
  return nil
end

local function acquireOverlay()
  local child = getMapChild()
  if not child then return nil end
  if overlayFrame and overlayFrame.child == child then return overlayFrame end
  if overlayFrame then
    overlayFrame:Hide()
    overlayFrame:SetParent(nil)
  end

  overlayFrame = CreateFrame("Frame", nil, child)
  overlayFrame.child = child
  overlayFrame.regions = {}
  overlayFrame:SetAllPoints(child)
  overlayFrame:SetFrameStrata("FULLSCREEN_DIALOG")
  overlayFrame:SetFrameLevel(10)
  overlayFrame:EnableMouse(false)
  return overlayFrame
end

local function getOrCreateRegion(index)
  local region = overlayFrame.regions[index]
  if region then return region end

  region = CreateFrame("Frame", nil, overlayFrame)
  region:SetFrameStrata("FULLSCREEN_DIALOG")
  region:EnableMouse(false)

  region.edge = region:CreateTexture(nil, "ARTWORK")
  region.edge:SetTexture(BLOB_TEXTURE)
  region.edge:SetAllPoints(region)

  region.fill = region:CreateTexture(nil, "ARTWORK", nil, 1)
  region.fill:SetTexture(BLOB_TEXTURE)
  region.fill:SetPoint("TOPLEFT", 4, -4)
  region.fill:SetPoint("BOTTOMRIGHT", -4, 4)

  region.label = region:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  region.label:SetPoint("CENTER")

  overlayFrame.regions[index] = region
  return region
end

-- Computes a smoothed marching-squares contour for a spawn cloud shape (cached on shape.contour).
function Map.Contour(shape)
  if shape.contour then return shape.contour end
  local pts = shape.pts
  local rx, ry = shape.r / 1.5, shape.r
  local u0, v0, u1, v1 = math.huge, math.huge, -math.huge, -math.huge
  for _, pt in ipairs(pts) do
    u0, u1 = math.min(u0, pt.x / rx), math.max(u1, pt.x / rx)
    v0, v1 = math.min(v0, pt.y / ry), math.max(v1, pt.y / ry)
  end
  u0, v0, u1, v1 = u0 - 1.1, v0 - 1.1, u1 + 1.1, v1 + 1.1

  local step = math.max(0.2, math.max(u1 - u0, v1 - v0) / 90)
  local nx, ny = math.ceil((u1 - u0) / step), math.ceil((v1 - v0) / step)
  local field = {}
  for i = 0, nx do
    field[i] = {}
    for j = 0, ny do field[i][j] = 0 end
  end

  for _, pt in ipairs(pts) do
    local pu, pv = pt.x / rx, pt.y / ry
    local ia = math.max(0, math.floor((pu - 1 - u0) / step))
    local ib = math.min(nx, math.ceil((pu + 1 - u0) / step))
    local ja = math.max(0, math.floor((pv - 1 - v0) / step))
    local jb = math.min(ny, math.ceil((pv + 1 - v0) / step))
    for i = ia, ib do
      local du = u0 + i * step - pu
      for j = ja, jb do
        local dv = v0 + j * step - pv
        local distSq = du * du + dv * dv
        if distSq < 1 then
          field[i][j] = field[i][j] + (1 - distSq) * (1 - distSq)
        end
      end
    end
  end

  local segments = {}
  local function gridPos(i, j)
    return u0 + i * step, v0 + j * step
  end

  for i = 0, nx - 1 do
    for j = 0, ny - 1 do
      local a, b, c, d = field[i][j], field[i + 1][j], field[i + 1][j + 1], field[i][j + 1]
      local caseIndex = (a >= FIELD_THRESHOLD and 1 or 0)
        + (b >= FIELD_THRESHOLD and 2 or 0)
        + (c >= FIELD_THRESHOLD and 4 or 0)
        + (d >= FIELD_THRESHOLD and 8 or 0)
      local caseEdges = MARCHING_CASES[caseIndex]
      if caseEdges then
        local function interpolateEdge(edgeId)
          local f1, f2, i1, j1, i2, j2
          if edgeId == 1 then f1, f2, i1, j1, i2, j2 = a, b, i, j, i + 1, j
          elseif edgeId == 2 then f1, f2, i1, j1, i2, j2 = b, c, i + 1, j, i + 1, j + 1
          elseif edgeId == 3 then f1, f2, i1, j1, i2, j2 = d, c, i, j + 1, i + 1, j + 1
          else f1, f2, i1, j1, i2, j2 = a, d, i, j, i, j + 1 end
          local t = (FIELD_THRESHOLD - f1) / (f2 - f1)
          local xa, ya = gridPos(i1, j1)
          local xb, yb = gridPos(i2, j2)
          return (xa + (xb - xa) * t) * rx, (ya + (yb - ya) * t) * ry
        end
        for k = 1, #caseEdges, 2 do
          local x1, y1 = interpolateEdge(caseEdges[k])
          local x2, y2 = interpolateEdge(caseEdges[k + 1])
          local n = #segments
          segments[n + 1], segments[n + 2], segments[n + 3], segments[n + 4] = x1, y1, x2, y2
        end
      end
    end
  end

  shape.contour = Map.Smooth(segments)
  return shape.contour
end

-- Joins unordered contour segments into closed loops and smooths them with Chaikin corner cutting.
function Map.Smooth(segments)
  local function pointKey(x, y)
    return string.format("%.7f,%.7f", x, y)
  end

  local adjacency = {}
  local segCount = #segments / 4
  for i = 0, segCount - 1 do
    local k = i * 4
    for _, key in ipairs({ pointKey(segments[k + 1], segments[k + 2]), pointKey(segments[k + 3], segments[k + 4]) }) do
      adjacency[key] = adjacency[key] or {}
      table.insert(adjacency[key], i)
    end
  end

  local used, output = {}, {}
  for startIdx = 0, segCount - 1 do
    if not used[startIdx] then
      used[startIdx] = true
      local k = startIdx * 4
      local loop = { { segments[k + 1], segments[k + 2] } }
      local x, y = segments[k + 3], segments[k + 4]
      local startKey = pointKey(segments[k + 1], segments[k + 2])

      while pointKey(x, y) ~= startKey do
        loop[#loop + 1] = { x, y }
        local nextSeg
        for _, candidateIdx in ipairs(adjacency[pointKey(x, y)] or {}) do
          if not used[candidateIdx] then
            nextSeg = candidateIdx
            break
          end
        end
        if not nextSeg then break end
        used[nextSeg] = true
        local q = nextSeg * 4
        if pointKey(segments[q + 1], segments[q + 2]) == pointKey(x, y) then
          x, y = segments[q + 3], segments[q + 4]
        else
          x, y = segments[q + 1], segments[q + 2]
        end
      end

      local pts = loop
      if #pts >= 8 then
        for _ = 1, 4 do
          local relaxed, len = {}, #pts
          for i = 1, len do
            local prev, curr, nxt = pts[(i - 2) % len + 1], pts[i], pts[i % len + 1]
            relaxed[i] = { (prev[1] + 2 * curr[1] + nxt[1]) / 4, (prev[2] + 2 * curr[2] + nxt[2]) / 4 }
          end
          pts = relaxed
        end
        local thinned = {}
        for i = 1, #pts, 2 do thinned[#thinned + 1] = pts[i] end
        pts = thinned
      end

      if #pts >= 3 then
        for _ = 1, 2 do
          local rounded = {}
          for i = 1, #pts do
            local a, b = pts[i], pts[i % #pts + 1]
            rounded[#rounded + 1] = { 0.75 * a[1] + 0.25 * b[1], 0.75 * a[2] + 0.25 * b[2] }
            rounded[#rounded + 1] = { 0.25 * a[1] + 0.75 * b[1], 0.25 * a[2] + 0.75 * b[2] }
          end
          pts = rounded
        end
        for i = 1, #pts do
          local a, b = pts[i], pts[i % #pts + 1]
          local n = #output
          output[n + 1], output[n + 2], output[n + 3], output[n + 4] = a[1], a[2], b[1], b[2]
        end
      end
    end
  end
  return output
end

local function drawLineLayer(frame, poolKey, sublevel, segments, thickness, r, g, b, alpha)
  frame[poolKey] = frame[poolKey] or {}
  local pool = frame[poolKey]
  local segCount = #segments / 4

  for i = 1, math.max(segCount, #pool) do
    local line = pool[i]
    if i <= segCount and alpha > 0 then
      if not line then
        line = frame:CreateLine(nil, "ARTWORK", nil, sublevel)
        pool[i] = line
      end
      local k = (i - 1) * 4
      local x1, y1, x2, y2 = segments[k + 1], segments[k + 2], segments[k + 3], segments[k + 4]
      local dx, dy = x2 - x1, y2 - y1
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 0 then
        local overshoot = thickness * 0.5 / len
        x1, y1 = x1 - dx * overshoot, y1 - dy * overshoot
        x2, y2 = x2 + dx * overshoot, y2 + dy * overshoot
      end
      line:SetThickness(thickness)
      line:SetColorTexture(r, g, b, alpha)
      line:SetStartPoint("TOPLEFT", frame, x1, -y1)
      line:SetEndPoint("TOPLEFT", frame, x2, -y2)
      line:Show()
    elseif line then
      line:Hide()
    end
  end
end

local function drawAreaOutline(frame, segments, r, g, b, edgeAlpha)
  if not frame.CreateLine then return end
  local settings = FP.RouteView.Settings()
  local coreWidth = FP.RouteView.EDGE_WIDTHS[settings.edgeWidth] or CORE_LINE_PX
  local glowStrength = (FP.RouteView.GLOWS[settings.edgeGlow] or FP.RouteView.GLOWS[2])[1]

  drawLineLayer(frame, "glowLines", 0, segments, coreWidth + 5, r, g, b, glowStrength > 0 and edgeAlpha * glowStrength or 0)
  drawLineLayer(frame, "rimLines", 2, segments, coreWidth + 2, 0, 0, 0, 0)
  drawLineLayer(frame, "coreLines", 3, segments, coreWidth, r + (1 - r) * 0.55, g + (1 - g) * 0.55, b + (1 - b) * 0.55, math.min(1, edgeAlpha * 1.2))
end

local function buildScanlineFill(segments, height)
  local strips = {}
  local segCount = #segments / 4

  for y = FILL_ROW_PX / 2, height, FILL_ROW_PX do
    local crossings = {}
    for i = 0, segCount - 1 do
      local k = i * 4
      local ya, yb = segments[k + 2], segments[k + 4]
      if (ya <= y) ~= (yb <= y) then
        crossings[#crossings + 1] = segments[k + 1] + (y - ya) / (yb - ya) * (segments[k + 3] - segments[k + 1])
      end
    end
    table.sort(crossings)
    for i = 1, #crossings - 1, 2 do
      local n = #strips
      strips[n + 1], strips[n + 2], strips[n + 3], strips[n + 4] = crossings[i], y - FILL_ROW_PX / 2, crossings[i + 1], y + FILL_ROW_PX / 2
    end
  end
  return strips
end

function Map.PaintArea(frame, anchor, area, width, height, _, er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha, minSize)
  local shape = area.shape
  local pts = shape and shape.pts
  if not (pts and #pts > 0) then
    local w = math.max(2 * area.rx * width, minSize or 0)
    local h = math.max(2 * area.ry * height, minSize or 0)
    frame:SetSize(w, h)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", anchor, "TOPLEFT", area.x * width, -area.y * height)
    frame.edge:Hide()
    frame.fill:Show()
    frame.fill:SetVertexColor(fr, fg, fb, fillAlpha)
    for _, tex in ipairs(frame.spotFills or {}) do tex:Hide() end
    for _, tex in ipairs(frame.fillStrips or {}) do tex:Hide() end

    local segments = {}
    for i = 0, ELLIPSE_STEPS - 1 do
      local a1 = i / ELLIPSE_STEPS * 2 * math.pi
      local a2 = (i + 1) / ELLIPSE_STEPS * 2 * math.pi
      local k = #segments
      segments[k + 1] = w / 2 + (w / 2 - 2) * math.cos(a1)
      segments[k + 2] = h / 2 + (h / 2 - 2) * math.sin(a1)
      segments[k + 3] = w / 2 + (w / 2 - 2) * math.cos(a2)
      segments[k + 4] = h / 2 + (h / 2 - 2) * math.sin(a2)
    end
    drawAreaOutline(frame, segments, er, eg, eb, edgeAlpha)
    return
  end

  local sx, sy = shape.r / 1.5 * width, shape.r * height
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, pt in ipairs(pts) do
    x0, x1 = math.min(x0, pt.x * width - sx), math.max(x1, pt.x * width + sx)
    y0, y1 = math.min(y0, pt.y * height - sy), math.max(y1, pt.y * height + sy)
  end

  frame:SetSize(math.max(x1 - x0, minSize or 0), math.max(y1 - y0, minSize or 0))
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", anchor, "TOPLEFT", (x0 + x1) / 2, -(y0 + y1) / 2)
  frame.edge:Hide()
  frame.fill:Hide()

  local contour = Map.Contour(shape)
  local localSegments = {}
  for k = 1, #contour, 2 do
    localSegments[k] = contour[k] * width - x0
    localSegments[k + 1] = contour[k + 1] * height - y0
  end
  drawAreaOutline(frame, localSegments, er, eg, eb, edgeAlpha)

  frame.fillStrips = frame.fillStrips or {}
  local strips = buildScanlineFill(localSegments, y1 - y0)
  local stripCount = #strips / 4
  for i = 1, math.max(stripCount, #frame.fillStrips) do
    local tex = frame.fillStrips[i]
    if i <= stripCount then
      if not tex then
        tex = frame:CreateTexture(nil, "ARTWORK", nil, 1)
        frame.fillStrips[i] = tex
      end
      local k = (i - 1) * 4
      tex:SetColorTexture(fr, fg, fb, fillAlpha)
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", frame, "TOPLEFT", strips[k + 1], -strips[k + 2])
      tex:SetSize(math.max(strips[k + 3] - strips[k + 1], 0.5), FILL_ROW_PX)
      tex:Show()
    elseif tex then
      tex:Hide()
    end
  end
  for _, tex in ipairs(frame.spotFills or {}) do tex:Hide() end
end

function Map.DrawRoute(host, area, width, height, visible)
  if not host.CreateLine then return end
  if not host.routeFrame then
    local routeFrame = CreateFrame("Frame", nil, host)
    routeFrame:SetAllPoints(host)
    routeFrame:SetFrameLevel(host:GetFrameLevel() + 20)
    if host == overlayFrame then
      routeFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    end
    routeFrame:EnableMouse(false)
    host.routeFrame, host.lines = routeFrame, {}
    host.routeStart = routeFrame:CreateTexture(nil, "OVERLAY")
    host.routeStart:SetTexture(BLOB_TEXTURE)
    host.routeStart:SetSize(10, 10)
    host.routeStart:SetVertexColor(0.2, 1, 0.2, 1)
  end

  local route = visible and area and (area.walk or area.route)
  local count = (route and #route > 1) and #route or 0
  for i = 1, math.max(count, #host.lines) do
    local line = host.lines[i]
    if i <= count then
      if not line then
        line = host.routeFrame:CreateLine(nil, "OVERLAY")
        host.lines[i] = line
      end
      line:SetThickness(FP.RouteView.Width())
      line:SetColorTexture(FP.RouteView.Color())
      local a, b = route[i], route[i % count + 1]
      line:SetStartPoint("TOPLEFT", host, a.x * width, -a.y * height)
      line:SetEndPoint("TOPLEFT", host, b.x * width, -b.y * height)
      line:Show()
    elseif line then
      line:Hide()
    end
  end

  if count > 0 then
    host.routeStart:ClearAllPoints()
    host.routeStart:SetPoint("CENTER", host, "TOPLEFT", route[1].x * width, -route[1].y * height)
    host.routeStart:Show()
  else
    host.routeStart:Hide()
  end
end

local function layoutOverlay()
  if not acquireOverlay() then return end
  local width, height = overlayFrame.child:GetWidth(), overlayFrame.child:GetHeight()
  local shownMapId = getCurrentMapId()
  local canDraw = shownMapId ~= nil and width > 0 and height > 0
  local selectedArea = mapState.areas[mapState.selected]

  Map.DrawRoute(
    overlayFrame,
    selectedArea,
    width,
    height,
    canDraw and selectedArea ~= nil and selectedArea.mapId == shownMapId and FP.RouteView.Settings().world
  )

  for i = 1, math.max(#overlayFrame.regions, #mapState.areas) do
    local area = mapState.areas[i]
    if canDraw and area and area.mapId == shownMapId then
      local region = getOrCreateRegion(i)
      local isSelected = (i == mapState.selected)
      local er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha, showLabels =
        FP.RouteView.AreaStyle(area, isSelected, false)
      Map.PaintArea(region, overlayFrame, area, width, height, 8, er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha)
      region.label:SetShown(showLabels)
      if area.chance and not area.discoverMode then
        region.label:SetTextColor(1, 1, 1)
        region.label:SetText(FP.UIFormat.Chance(area.chance))
      else
        region.label:SetTextColor(1, 0.82, 0)
        region.label:SetText(area.label or area.btn or string.format("#%d", i))
      end
      region:Show()
    elseif overlayFrame.regions[i] then
      overlayFrame.regions[i]:Hide()
    end
  end
end

local function tryHookWorldMapClicks()
  local worldMap = _G.WorldMapFrame
  local scrollContainer = worldMap and worldMap.ScrollContainer
  if not (scrollContainer and scrollContainer.HookScript and scrollContainer.GetNormalizedCursorPosition) then
    return false
  end

  local hintFrame = CreateFrame("Frame", nil, scrollContainer)
  hintFrame:SetFrameLevel(scrollContainer:GetFrameLevel() + 300)
  hintFrame:SetSize(330, 20)
  hintFrame:SetPoint("BOTTOMLEFT", scrollContainer, "BOTTOMLEFT", 8, 8)
  hintFrame:EnableMouse(false)

  hintFrame.bg = hintFrame:CreateTexture(nil, "BACKGROUND")
  hintFrame.bg:SetAllPoints()
  hintFrame.bg:SetColorTexture(0, 0, 0, 0.55)

  hintFrame.text = hintFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hintFrame.text:SetPoint("CENTER")
  hintFrame.text:SetText("|cffffd100Ctrl + Shift + click|r: navigate here  (Farm & Travel Advisor)")

  scrollContainer:HookScript("OnMouseUp", function(self, button)
    if button ~= "LeftButton" or not (IsShiftKeyDown() and IsControlKeyDown()) then return end
    local x, y = self:GetNormalizedCursorPosition()
    local mapId = worldMap.GetMapID and worldMap:GetMapID()
    if not (mapId and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1) then
      return
    end
    FP.Nav.StartPoint(mapId, x, y)
  end)
  return true
end

local hookWatcher = CreateFrame("Frame")
local hookElapsed = 0
hookWatcher:SetScript("OnUpdate", function(self, deltaSeconds)
  hookElapsed = hookElapsed + deltaSeconds
  if hookElapsed < 1 then return end
  hookElapsed = 0
  if tryHookWorldMapClicks() then
    self:SetScript("OnUpdate", nil)
  end
end)

local pollFrame = CreateFrame("Frame")
local pollElapsed = 0
pollFrame:SetScript("OnUpdate", function(_, deltaSeconds)
  if #mapState.areas == 0 and not (overlayFrame and overlayFrame:IsShown() and #overlayFrame.regions > 0) then
    return
  end
  pollElapsed = pollElapsed + deltaSeconds
  if pollElapsed < POLL_INTERVAL_SEC then return end
  pollElapsed = 0
  local ok, err = pcall(layoutOverlay)
  if not ok and not Map.failed then
    Map.failed = true
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "world map overlay error: " .. tostring(err))
  end
end)

local function refineSelectedArea()
  local area = mapState.areas[mapState.selected]
  if area and FP.WalkLoops then
    FP.WalkLoops.Refine(area, function()
      layoutOverlay()
      if FP.UI and FP.UI.RefreshPreview then FP.UI.RefreshPreview() end
    end)
  end
end

function Map.SetAreas(mapId, areas, selected)
  mapState.mapId, mapState.areas, mapState.selected = mapId, areas or {}, selected or 1
  pcall(layoutOverlay)
  pcall(refineSelectedArea)
end

function Map.Status()
  local shownCount = 0
  for _, region in ipairs(overlayFrame and overlayFrame.regions or {}) do
    if region:IsShown() then shownCount = shownCount + 1 end
  end
  local status = { string.format("world map overlay: %d area(s) pushed, %d drawn now", #mapState.areas, shownCount) }
  status[#status + 1] = overlayFrame
    and string.format("overlay level %s, strata %s", tostring(overlayFrame:GetFrameLevel()), tostring(overlayFrame:GetFrameStrata()))
    or "overlay not created yet (open the world map once)"
  return status
end

function Map.Selected()
  return mapState.areas[mapState.selected]
end

function Map.Refresh()
  layoutOverlay()
end

function Map.Select(index)
  mapState.selected = index
  pcall(layoutOverlay)
  pcall(refineSelectedArea)
end

function Map.OpenZone(mapId)
  local worldMap = ensureWorldMap()
  if not worldMap then return end
  if not worldMap:IsShown() then pcall(_G.ToggleWorldMap) end
  if worldMap.SetMapID then pcall(worldMap.SetMapID, worldMap, mapId) end
  local ok, err = pcall(layoutOverlay)
  if not ok then
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "world map overlay error: " .. tostring(err))
  end
end

function Map.ClearWaypoint()
  if tomtomWaypointUid and _G.TomTom and _G.TomTom.RemoveWaypoint then
    pcall(_G.TomTom.RemoveWaypoint, _G.TomTom, tomtomWaypointUid)
  end
  tomtomWaypointUid = nil
  ownMapPin = nil
  if _G.C_Map and _G.C_Map.ClearUserWaypoint then
    pcall(_G.C_Map.ClearUserWaypoint)
  end
end

function Map.Clear()
  Map.ClearWaypoint()
  if FP.Nav then FP.Nav.Cancel() end
  mapState.mapId, mapState.areas = nil, {}
  layoutOverlay()
end

function Map.Navigate(area, title, pinOnly)
  Map.ClearWaypoint()

  local tomtom = _G.TomTom
  if tomtom and tomtom.AddWaypoint and not pinOnly then
    local ok, uid = pcall(tomtom.AddWaypoint, tomtom, area.mapId, area.tx, area.ty, {
      title = title,
      persistent = false,
      minimap = true,
      world = true,
      crazy = true,
      from = "FarmPlanner",
      silent = true,
    })
    if ok and uid then
      tomtomWaypointUid = uid
      return "TomTom"
    end
  end

  local mapApi, pointApi = _G.C_Map, _G.UiMapPoint
  if mapApi and mapApi.SetUserWaypoint and pointApi and pointApi.CreateFromCoordinates then
    ownMapPin = { m = area.mapId, x = area.tx, y = area.ty }
    local ok = pcall(function()
      mapApi.SetUserWaypoint(pointApi.CreateFromCoordinates(area.mapId, area.tx, area.ty))
      if _G.C_SuperTrack and _G.C_SuperTrack.SetSuperTrackedUserWaypoint then
        _G.C_SuperTrack.SetSuperTrackedUserWaypoint(true)
      end
    end)
    if ok then return "map pin" end
  end
  return nil
end
