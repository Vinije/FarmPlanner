local _, FP = ...

-- Draws the selected farming area's walking loop on the minimap and provides shared area/route styling.
local RouteView = {}
FP.RouteView = RouteView

RouteView.COLORS = {
  { name = "White", 1, 1, 1 },
  { name = "Green", 0.2, 1, 0.3 },
  { name = "Yellow", 1, 0.85, 0.1 },
  { name = "Cyan", 0.2, 0.9, 1 },
  { name = "Orange", 1, 0.5, 0.1 },
  { name = "Pink", 1, 0.4, 0.8 },
}
RouteView.WIDTHS = { 1, 2, 3, 4 }
RouteView.ALPHAS = { 0.4, 0.6, 0.8, 1 }
RouteView.SHAPES = { "Round", "Square" }

RouteView.AREA_FILLS = { 0.1, 0.2, 0.3, 0.45 }
RouteView.AREA_MODES = { "By type", "Single colour" }
RouteView.AREA_COLORS = {
  { name = "Automatic" },
  { name = "Green", 0.2, 1, 0.3 },
  { name = "Gold", 1, 0.8, 0.1 },
  { name = "Orange", 1, 0.5, 0.1 },
  { name = "Red", 1, 0.25, 0.2 },
  { name = "Pink", 1, 0.4, 0.8 },
  { name = "Purple", 0.7, 0.35, 1 },
  { name = "Blue", 0.3, 0.6, 1 },
  { name = "Cyan", 0.2, 0.9, 1 },
  { name = "White", 1, 1, 1 },
}
RouteView.EDGE_WIDTHS = { 1, 2, 3, 4, 6 }
RouteView.GLOWS = {
  { name = "Off", 0 },
  { name = "Soft", 0.3 },
  { name = "Strong", 0.6 },
}

local DEFAULTS = {
  minimap = false,
  dots = true,
  world = false,
  color = 2,
  width = 2,
  alpha = 3,
  shape = 1,
  areaFill = 1,
  areaEdge = true,
  areaLabels = true,
  areaMode = 1,
  fillColor = 1,
  edgeColor = 1,
  edgeWidth = 2,
  edgeGlow = 1,
  walkLoops = true,
  backdrop = false,
}

-- Minimap diameters in yards for zoom levels 0..5.
local OUTDOOR_YARDS = { 466.67, 400, 333.33, 266.67, 200, 133.33 }
local INDOOR_YARDS = { 300, 240, 180, 120, 80, 50 }
local BLOB_TEXTURE = FP.Theme.TEX.BLOB
local UPDATE_INTERVAL_SEC = 0.05

function RouteView.Settings()
  return FP.DB.Section("route", DEFAULTS)
end

function RouteView.Color()
  local settings = RouteView.Settings()
  local color = RouteView.COLORS[settings.color] or RouteView.COLORS[1]
  return color[1], color[2], color[3], RouteView.ALPHAS[settings.alpha] or 1
end

function RouteView.Width()
  return RouteView.WIDTHS[RouteView.Settings().width] or 2
end

RouteView.TYPE_COLORS = {
  drop = { edge = { 1, 0.8, 0.1 }, fill = { 1, 0.7, 0.1 } },
  vendor = { edge = { 0.3, 0.7, 1 }, fill = { 0.2, 0.5, 1 } },
  skin = { edge = { 1, 0.45, 0.35 }, fill = { 0.95, 0.35, 0.25 } },
  herb = { edge = { 0.25, 0.9, 0.8 }, fill = { 0.15, 0.8, 0.7 } },
  ore = { edge = { 0.8, 0.4, 1 }, fill = { 0.7, 0.3, 1 } },
  session = { edge = { 1, 0.5, 0.2 }, fill = { 1, 0.45, 0.15 } },
}

RouteView.LEGEND = {
  { "drop", "Drop" },
  { "vendor", "Vendor" },
  { "skin", "Skinning" },
  { "herb", "Herbs" },
  { "ore", "Mining" },
}

function RouteView.AreaType(area)
  if area.kind == "session" then return "session" end
  if area.kind == "vendor" or area.kind == "npc" then return "vendor" end
  if area.kind == "gather" then
    local topNpc = area.npcs and area.npcs[1]
    local label = topNpc and topNpc.label
    if label == "skin" or label == "herb" or label == "ore" then
      return label
    end
    return "ore"
  end
  return "drop"
end

function RouteView.AreaStyle(area, isSelected, isPreview)
  local settings = RouteView.Settings()
  local er, eg, eb, fr, fg, fb

  if settings.areaMode == 2 and not isSelected then
    er, eg, eb = RouteView.Color()
    fr, fg, fb = er, eg, eb
  elseif isSelected then
    er, eg, eb, fr, fg, fb = 0.1, 1, 0.3, 0.1, 0.9, 0.3
  else
    local palette = RouteView.TYPE_COLORS[RouteView.AreaType(area)]
    er, eg, eb = unpack(palette.edge)
    fr, fg, fb = unpack(palette.fill)
  end

  local fillAlpha = RouteView.AREA_FILLS[settings.areaFill] or 0.3
  if isSelected then fillAlpha = math.min(1, fillAlpha + 0.1) end
  if isPreview then fillAlpha = math.min(1, fillAlpha + 0.1) end

  if not isSelected then
    local customFill = RouteView.AREA_COLORS[settings.fillColor or 1]
    local customEdge = RouteView.AREA_COLORS[settings.edgeColor or 1]
    if customFill and customFill[1] then fr, fg, fb = customFill[1], customFill[2], customFill[3] end
    if customEdge and customEdge[1] then er, eg, eb = customEdge[1], customEdge[2], customEdge[3] end
  end

  local edgeAlpha = settings.areaEdge and (isPreview and 0.8 or 0.55) or 0
  return er, eg, eb, fr, fg, fb, fillAlpha, edgeAlpha, settings.areaLabels
end

-- ---------------------------------------------------------------------------
-- Geometry helpers
-- ---------------------------------------------------------------------------
local function prepareRouteWorldCoords(area)
  if area.routeWorld ~= nil then
    return area.routeWorld or nil
  end

  local Vendors = FP.Vendors
  local c0, ax, ay = Vendors.WorldPos(area.mapId, 0, 0)
  local c1, bx, by = Vendors.WorldPos(area.mapId, 1, 0)
  local c2, cx, cy = Vendors.WorldPos(area.mapId, 0, 1)
  if not (c0 and c0 == c1 and c0 == c2) then
    area.routeWorld = false
    return nil
  end

  local function normalize(dx, dy)
    local len = math.sqrt(dx * dx + dy * dy)
    if len == 0 then return nil end
    return dx / len, dy / len
  end

  local eastX, eastY = normalize(bx - ax, by - ay)
  local southX, southY = normalize(cx - ax, cy - ay)
  if not (eastX and southX) then
    area.routeWorld = false
    return nil
  end

  local worldPoints = {}
  for i, point in ipairs(area.walk or area.route) do
    local cont, wx, wy = Vendors.WorldPos(area.mapId, point.x, point.y)
    if not cont or cont ~= c0 then
      area.routeWorld = false
      return nil
    end
    worldPoints[i] = { wx = wx, wy = wy }
  end

  local cached = { cont = c0, ex = eastX, ey = eastY, sx = southX, sy = southY, pts = worldPoints }
  area.routeWorld = cached
  return cached
end

local function clipSegmentToMinimap(x0, y0, x1, y1, radius, isSquare)
  local dx, dy = x1 - x0, y1 - y0
  local t0, t1 = 0, 1

  if isSquare then
    local function clipEdge(p, q)
      if p == 0 then return q >= 0 end
      local t = q / p
      if p < 0 then
        if t > t1 then return false end
        if t > t0 then t0 = t end
      else
        if t < t0 then return false end
        if t < t1 then t1 = t end
      end
      return true
    end
    if not (clipEdge(-dx, x0 + radius) and clipEdge(dx, radius - x0) and clipEdge(-dy, y0 + radius) and clipEdge(dy, radius - y0)) then
      return nil
    end
  else
    local a = dx * dx + dy * dy
    local c = x0 * x0 + y0 * y0 - radius * radius
    if a == 0 then
      if c > 0 then return nil end
    else
      local b = 2 * (x0 * dx + y0 * dy)
      local disc = b * b - 4 * a * c
      if disc < 0 then return nil end
      local root = math.sqrt(disc)
      t0 = math.max(0, (-b - root) / (2 * a))
      t1 = math.min(1, (-b + root) / (2 * a))
      if t0 > t1 then return nil end
    end
  end

  return x0 + dx * t0, y0 + dy * t0, x0 + dx * t1, y0 + dy * t1
end

-- ---------------------------------------------------------------------------
-- Minimap overlay
-- ---------------------------------------------------------------------------
local overlayFrame

local function ensureOverlay()
  if overlayFrame then return overlayFrame end
  if not (Minimap and CreateFrame) then return nil end

  overlayFrame = CreateFrame("Frame", nil, Minimap)
  overlayFrame:SetAllPoints(Minimap)
  overlayFrame:SetFrameLevel(Minimap:GetFrameLevel() + 6)
  overlayFrame:EnableMouse(false)
  overlayFrame.lines, overlayFrame.dots = {}, {}
  return overlayFrame
end

local function hideOverlay()
  if not overlayFrame then return end
  for _, line in ipairs(overlayFrame.lines) do line:Hide() end
  for _, dot in ipairs(overlayFrame.dots) do dot:Hide() end
end

local function isMinimapRotating()
  local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
  return getCVar and getCVar("rotateMinimap") == "1"
end

local function updateMinimapRoute()
  local settings = RouteView.Settings()
  local area = FP.Map and FP.Map.Selected and FP.Map.Selected()
  if not (settings.minimap and area and area.route and #area.route > 1 and area.kind ~= "vendor") then
    hideOverlay()
    return
  end

  local overlay = ensureOverlay()
  if not overlay then return end

  local world = prepareRouteWorldCoords(area)
  local playerMap, playerX, playerY = FP.Vendors.PlayerPosition()
  if not (world and playerMap) then
    hideOverlay()
    return
  end

  local playerCont, playerWx, playerWy = FP.Vendors.WorldPos(playerMap, playerX, playerY)
  if not playerCont or playerCont ~= world.cont then
    hideOverlay()
    return
  end

  local zoom = Minimap:GetZoom() or 0
  local isIndoors = IsIndoors and IsIndoors()
  local mapDiameterYards = (isIndoors and INDOOR_YARDS or OUTDOOR_YARDS)[zoom + 1] or OUTDOOR_YARDS[1]
  local radiusPx = Minimap:GetWidth() / 2
  local pixelsPerYard = radiusPx / (mapDiameterYards / 2)
  local facing = isMinimapRotating() and GetPlayerFacing and GetPlayerFacing() or 0
  local sinF, cosF = math.sin(facing), math.cos(facing)
  local isSquare = settings.shape == 2
  local r, g, b, a = RouteView.Color()
  local lineWidth = RouteView.Width()

  local screenPoints = {}
  for i, pt in ipairs(world.pts) do
    local dx, dy = pt.wx - playerWx, pt.wy - playerWy
    local east = dx * world.ex + dy * world.ey
    local north = -(dx * world.sx + dy * world.sy)
    screenPoints[i] = {
      (east * cosF + north * sinF) * pixelsPerYard,
      (-east * sinF + north * cosF) * pixelsPerYard,
    }
  end

  local pointCount = #screenPoints
  for i = 1, math.max(pointCount, #overlay.lines) do
    local line = overlay.lines[i]
    local shown = false
    if i <= pointCount then
      local p1, p2 = screenPoints[i], screenPoints[i % pointCount + 1]
      local x0, y0, x1, y1 = clipSegmentToMinimap(p1[1], p1[2], p2[1], p2[2], radiusPx - 2, isSquare)
      if x0 then
        if not line then
          line = overlay:CreateLine(nil, "OVERLAY")
          overlay.lines[i] = line
        end
        line:SetThickness(lineWidth)
        line:SetColorTexture(r, g, b, a)
        line:SetStartPoint("CENTER", Minimap, x0, y0)
        line:SetEndPoint("CENTER", Minimap, x1, y1)
        line:Show()
        shown = true
      end
    end
    if line and not shown then line:Hide() end
  end

  local dotCount = settings.dots and (area.walk and 1 or pointCount) or 0
  for i = 1, math.max(dotCount, #overlay.dots) do
    local dot = overlay.dots[i]
    local shown = false
    if i <= dotCount then
      local pt = screenPoints[i]
      local isInside = isSquare
        and (math.abs(pt[1]) <= radiusPx - 3 and math.abs(pt[2]) <= radiusPx - 3)
        or (not isSquare and (pt[1] * pt[1] + pt[2] * pt[2] <= (radiusPx - 3) ^ 2))
      if isInside then
        if not dot then
          dot = overlay:CreateTexture(nil, "OVERLAY", nil, 2)
          dot:SetTexture(BLOB_TEXTURE)
          overlay.dots[i] = dot
        end
        local baseSize = (i == 1) and 9 or 6
        dot:SetSize(baseSize + lineWidth, baseSize + lineWidth)
        if i == 1 then
          dot:SetVertexColor(0.2, 1, 0.2, 1)
        else
          dot:SetVertexColor(r, g, b, math.min(1, a + 0.1))
        end
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", Minimap, "CENTER", pt[1], pt[2])
        dot:Show()
        shown = true
      end
    end
    if dot and not shown then dot:Hide() end
  end
end

local driverFrame = CreateFrame and CreateFrame("Frame")
if driverFrame then
  local elapsed = 0
  driverFrame:SetScript("OnUpdate", function(_, deltaSeconds)
    elapsed = elapsed + deltaSeconds
    if elapsed < UPDATE_INTERVAL_SEC then return end
    elapsed = 0
    local ok, err = pcall(updateMinimapRoute)
    if not ok and not RouteView.failed then
      RouteView.failed = true
      DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "minimap route error: " .. tostring(err))
    end
  end)
end

function RouteView.Status()
  local settings = RouteView.Settings()
  local lines = {
    "minimap route: " .. tostring(settings.minimap) .. ", world map route: " .. tostring(settings.world),
  }

  local area = FP.Map and FP.Map.Selected and FP.Map.Selected()
  if not area then
    lines[#lines + 1] = "no area is selected (pick one in the Farm tab and press Show on map)"
    return lines
  end

  lines[#lines + 1] = string.format(
    "selected area: kind %s, map %s, route stops %d, walked points %d",
    tostring(area.kind), tostring(area.mapId), #(area.route or {}), #(area.walk or {})
  )

  local playerMap = FP.Vendors.PlayerPosition()
  lines[#lines + 1] = "your map: " .. tostring(playerMap)
    .. (playerMap == area.mapId and " (same as the area)" or " (the area is on another map)")

  area.routeWorld = nil
  local world = prepareRouteWorldCoords(area)
  lines[#lines + 1] = "world positions of the route: " .. (world and "ok" or "NOT available (the minimap line needs them)")

  for _, line in ipairs(FP.Map.Status()) do
    lines[#lines + 1] = line
  end

  local worldMap = _G.WorldMapFrame
  local shownMapId = worldMap and worldMap.GetMapID and worldMap:GetMapID()
  lines[#lines + 1] = "world map shows map: " .. tostring(shownMapId)
    .. (shownMapId == area.mapId and "" or " (open the area's zone to see its route)")
  return lines
end

function RouteView.Apply()
  updateMinimapRoute()
  if FP.Map and FP.Map.Refresh then FP.Map.Refresh() end
  if FP.UI and FP.UI.RefreshPreview then FP.UI.RefreshPreview() end
end

function RouteView.Toggle()
  FP.UI.ShowSettings()
end
