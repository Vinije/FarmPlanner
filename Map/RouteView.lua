local ADDON, FP = ...

-- Draws the route of the selected farming area on the minimap (and, if you ask for it, on the world map and
-- the preview), with its own settings: colour, thickness, opacity, stop dots and the minimap shape.
local R = {}
FP.RouteView = R

R.COLORS = {
  { name = "White", 1, 1, 1 },
  { name = "Green", 0.2, 1, 0.3 },
  { name = "Yellow", 1, 0.85, 0.1 },
  { name = "Cyan", 0.2, 0.9, 1 },
  { name = "Orange", 1, 0.5, 0.1 },
  { name = "Pink", 1, 0.4, 0.8 },
}
R.WIDTHS = { 1, 2, 3, 4 }
R.ALPHAS = { 0.4, 0.6, 0.8, 1 }
R.SHAPES = { "Round", "Square" }

R.AREA_FILLS = { 0.1, 0.2, 0.3, 0.45 }
R.AREA_MODES = { "By type", "Single colour" }
-- custom colours for the fill and the border of the areas; the first entry means "by type" (the automatic colour)
R.AREA_COLORS = {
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
R.EDGE_WIDTHS = { 1, 2, 3, 4, 6 }
R.GLOWS = { { name = "Off", 0 }, { name = "Soft", 0.3 }, { name = "Strong", 0.6 } }

local DEFAULTS = {
  minimap = false, dots = true, world = false, color = 2, width = 2, alpha = 3, shape = 1,
  areaFill = 1, areaEdge = true, areaLabels = true, areaMode = 1,
  fillColor = 1, edgeColor = 1, edgeWidth = 2, edgeGlow = 1,
  walkLoops = true,    -- order and draw an area's loop over real terrain (needs Shortest Path Forever)
  backdrop = false,    -- a dimmed map of the zone behind the whole window
}

-- yards across the minimap for the zoom levels 0..5, outdoors and indoors
local OUTDOOR = { 466.67, 400, 333.33, 266.67, 200, 133.33 }
local INDOOR = { 300, 240, 180, 120, 80, 50 }
local BLOB = FP.Theme.TEX.BLOB
local TICK = 0.05

function R.Settings()
  return FP.DB.Section("route", DEFAULTS)
end

-- r, g, b, a of the route lines
function R.Color()
  local s = R.Settings()
  local c = R.COLORS[s.color] or R.COLORS[1]
  return c[1], c[2], c[3], R.ALPHAS[s.alpha] or 1
end

function R.Width()
  return R.WIDTHS[R.Settings().width] or 2
end

-- Automatic colours by area type: edge r,g,b and fill r,g,b. The legend under the preview lists these.
R.TYPE_COLORS = {
  drop = { edge = { 1, 0.8, 0.1 }, fill = { 1, 0.7, 0.1 } },
  vendor = { edge = { 0.3, 0.7, 1 }, fill = { 0.2, 0.5, 1 } },
  skin = { edge = { 1, 0.45, 0.35 }, fill = { 0.95, 0.35, 0.25 } },
  herb = { edge = { 0.25, 0.9, 0.8 }, fill = { 0.15, 0.8, 0.7 } },
  ore = { edge = { 0.8, 0.4, 1 }, fill = { 0.7, 0.3, 1 } },
  session = { edge = { 1, 0.5, 0.2 }, fill = { 1, 0.45, 0.15 } },
}
R.LEGEND = {
  { "drop", "Drop" }, { "vendor", "Vendor" }, { "skin", "Skinning" }, { "herb", "Herbs" }, { "ore", "Mining" },
}

-- "drop", "vendor", "skin", "herb", "ore" or "session"
function R.AreaType(area)
  if area.kind == "session" then return "session" end
  if area.kind == "vendor" or area.kind == "npc" then return "vendor" end
  if area.kind == "gather" then
    local top = area.npcs and area.npcs[1]
    local label = top and top.label
    if label == "skin" or label == "herb" or label == "ore" then return label end
    return "ore"
  end
  return "drop"
end

-- Colours and opacities for drawing an area: edge r,g,b, fill r,g,b, fill alpha, edge alpha, labels shown.
-- preview is the (more opaque) look inside the addon window.
function R.AreaStyle(area, selected, preview)
  local s = R.Settings()
  local er, eg, eb, fr, fg, fb
  if s.areaMode == 2 and not selected then
    er, eg, eb = R.Color()
    fr, fg, fb = er, eg, eb
  elseif selected then
    er, eg, eb, fr, fg, fb = 0.1, 1, 0.3, 0.1, 0.9, 0.3
  else
    local c = R.TYPE_COLORS[R.AreaType(area)]
    er, eg, eb = unpack(c.edge)
    fr, fg, fb = unpack(c.fill)
  end
  local fill = R.AREA_FILLS[s.areaFill] or 0.3
  if selected then fill = math.min(1, fill + 0.1) end
  if preview then fill = math.min(1, fill + 0.1) end
  -- custom colours replace the automatic ones, except on the selected area, which stays green
  if not selected then
    local fc, ec = R.AREA_COLORS[s.fillColor or 1], R.AREA_COLORS[s.edgeColor or 1]
    if fc and fc[1] then fr, fg, fb = fc[1], fc[2], fc[3] end
    if ec and ec[1] then er, eg, eb = ec[1], ec[2], ec[3] end
  end
  local edge = s.areaEdge and (preview and 0.8 or 0.55) or 0
  return er, eg, eb, fr, fg, fb, fill, edge, s.areaLabels
end

-- ---------------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------------
-- World position of a route's points and the unit vectors of east and south on its map; cached on the area.
local function prepare(area)
  if area.routeWorld ~= nil then return area.routeWorld or nil end
  local V = FP.Vendors
  local c0, ax, ay = V.WorldPos(area.mapId, 0, 0)
  local c1, bx, by = V.WorldPos(area.mapId, 1, 0)
  local c2, cx, cy = V.WorldPos(area.mapId, 0, 1)
  if not (c0 and c0 == c1 and c0 == c2) then area.routeWorld = false return nil end
  local function unit(dx, dy)
    local l = math.sqrt(dx * dx + dy * dy)
    if l == 0 then return nil end
    return dx / l, dy / l
  end
  local ex, ey = unit(bx - ax, by - ay)
  local sx, sy = unit(cx - ax, cy - ay)
  if not (ex and sx) then area.routeWorld = false return nil end
  local pts = {}
  for i, p in ipairs(area.walk or area.route) do
    local c, wx, wy = V.WorldPos(area.mapId, p.x, p.y)
    if not c or c ~= c0 then area.routeWorld = false return nil end
    pts[i] = { wx = wx, wy = wy }
  end
  local w = { cont = c0, ex = ex, ey = ey, sx = sx, sy = sy, pts = pts }
  area.routeWorld = w
  return w
end

-- Segment (x0,y0)-(x1,y1) clipped to a circle or square of radius r around the origin, or nil when outside.
local function clip(x0, y0, x1, y1, r, square)
  local dx, dy = x1 - x0, y1 - y0
  local t0, t1 = 0, 1
  if square then
    local function edge(p, q)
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
    if not (edge(-dx, x0 + r) and edge(dx, r - x0) and edge(-dy, y0 + r) and edge(dy, r - y0)) then return nil end
  else
    local a = dx * dx + dy * dy
    local c = x0 * x0 + y0 * y0 - r * r
    if a == 0 then
      if c > 0 then return nil end
    else
      local b = 2 * (x0 * dx + y0 * dy)
      local disc = b * b - 4 * a * c
      if disc < 0 then return nil end
      local sq = math.sqrt(disc)
      t0, t1 = math.max(0, (-b - sq) / (2 * a)), math.min(1, (-b + sq) / (2 * a))
      if t0 > t1 then return nil end
    end
  end
  return x0 + dx * t0, y0 + dy * t0, x0 + dx * t1, y0 + dy * t1
end

-- ---------------------------------------------------------------------------
-- Minimap overlay
-- ---------------------------------------------------------------------------
local overlay

local function ensureOverlay()
  if overlay then return overlay end
  if not (Minimap and CreateFrame) then return nil end
  overlay = CreateFrame("Frame", nil, Minimap)
  overlay:SetAllPoints(Minimap)
  overlay:SetFrameLevel(Minimap:GetFrameLevel() + 6)
  overlay:EnableMouse(false)
  overlay.lines, overlay.dots = {}, {}
  return overlay
end

local function hideAll()
  if not overlay then return end
  for _, l in ipairs(overlay.lines) do l:Hide() end
  for _, d in ipairs(overlay.dots) do d:Hide() end
end

local function cvarRotate()
  local get = (C_CVar and C_CVar.GetCVar) or GetCVar
  return get and get("rotateMinimap") == "1"
end

local function update()
  local s = R.Settings()
  local area = FP.Map and FP.Map.Selected and FP.Map.Selected()
  if not (s.minimap and area and area.route and #area.route > 1 and area.kind ~= "vendor") then
    hideAll()
    return
  end
  local ov = ensureOverlay()
  if not ov then return end
  local w = prepare(area)
  local pm, px, py = FP.Vendors.PlayerPosition()
  if not (w and pm) then hideAll() return end
  local pc, pwx, pwy = FP.Vendors.WorldPos(pm, px, py)
  if not pc or pc ~= w.cont then hideAll() return end

  local zoom = Minimap:GetZoom() or 0
  local indoors = IsIndoors and IsIndoors()
  local yards = (indoors and INDOOR or OUTDOOR)[zoom + 1] or OUTDOOR[1]
  local radiusPx = Minimap:GetWidth() / 2
  local k = radiusPx / (yards / 2)
  local f = cvarRotate() and GetPlayerFacing and GetPlayerFacing() or 0
  local sin, cos = math.sin(f), math.cos(f)
  local square = s.shape == 2
  local r, g, b, a = R.Color()
  local thick = R.Width()

  local pos = {}
  for i, p in ipairs(w.pts) do
    local dx, dy = p.wx - pwx, p.wy - pwy
    local east = dx * w.ex + dy * w.ey
    local north = -(dx * w.sx + dy * w.sy)
    pos[i] = { (east * cos + north * sin) * k, (-east * sin + north * cos) * k }
  end

  local n = #pos
  for i = 1, math.max(n, #ov.lines) do
    local ln = ov.lines[i]
    local shown = false
    if i <= n then
      local p, q = pos[i], pos[i % n + 1]
      local x0, y0, x1, y1 = clip(p[1], p[2], q[1], q[2], radiusPx - 2, square)
      if x0 then
        if not ln then
          ln = ov:CreateLine(nil, "OVERLAY")
          ov.lines[i] = ln
        end
        ln:SetThickness(thick)
        ln:SetColorTexture(r, g, b, a)
        ln:SetStartPoint("CENTER", Minimap, x0, y0)
        ln:SetEndPoint("CENTER", Minimap, x1, y1)
        ln:Show()
        shown = true
      end
    end
    if ln and not shown then ln:Hide() end
  end

  local dotCount = s.dots and (area.walk and 1 or n) or 0
  for i = 1, math.max(dotCount, #ov.dots) do
    local d = ov.dots[i]
    local shown = false
    if i <= dotCount then
      local p = pos[i]
      local inside = square and (math.abs(p[1]) <= radiusPx - 3 and math.abs(p[2]) <= radiusPx - 3)
        or (not square and p[1] * p[1] + p[2] * p[2] <= (radiusPx - 3) ^ 2)
      if inside then
        if not d then
          d = ov:CreateTexture(nil, "OVERLAY", nil, 2)
          d:SetTexture(BLOB)
          ov.dots[i] = d
        end
        local size = i == 1 and 9 or 6
        d:SetSize(size + thick, size + thick)
        if i == 1 then d:SetVertexColor(0.2, 1, 0.2, 1) else d:SetVertexColor(r, g, b, math.min(1, a + 0.1)) end
        d:ClearAllPoints()
        d:SetPoint("CENTER", Minimap, "CENTER", p[1], p[2])
        d:Show()
        shown = true
      end
    end
    if d and not shown then d:Hide() end
  end
end

local driver = CreateFrame and CreateFrame("Frame")
if driver then
  local acc = 0
  driver:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < TICK then return end
    acc = 0
    local ok, err = pcall(update)
    if not ok and not R.failed then
      R.failed = true
      DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "minimap route error: " .. tostring(err))
    end
  end)
end

-- Redraws everything that shows the route after a setting changed.
-- /farm map: why the loop of the selected area is or is not drawn on the minimap and the world map.
function R.Status()
  local s = R.Settings()
  local out = {}
  local area = FP.Map and FP.Map.Selected and FP.Map.Selected()
  out[#out + 1] = "minimap route: " .. tostring(s.minimap) .. ", world map route: " .. tostring(s.world)
  if not area then
    out[#out + 1] = "no area is selected (pick one in the Farm tab and press Show on map)"
    return out
  end
  out[#out + 1] = string.format("selected area: kind %s, map %s, route stops %d, walked points %d", tostring(area.kind),
    tostring(area.mapId), #(area.route or {}), #(area.walk or {}))
  local pm, px, py = FP.Vendors.PlayerPosition()
  out[#out + 1] = "your map: " .. tostring(pm) .. (pm == area.mapId and " (same as the area)" or " (the area is on another map)")
  area.routeWorld = nil
  local w = prepare(area)
  out[#out + 1] = "world positions of the route: " .. (w and "ok" or "NOT available (the minimap line needs them)")
  local wm = _G.WorldMapFrame
  local shown = wm and wm.GetMapID and wm:GetMapID()
  for _, line in ipairs(FP.Map.Status()) do out[#out + 1] = line end
  out[#out + 1] = "world map shows map: " .. tostring(shown) .. (shown == area.mapId and "" or " (open the area's zone to see its route)")
  return out
end

function R.Apply()
  update()
  if FP.Map and FP.Map.Refresh then FP.Map.Refresh() end
  if FP.UI and FP.UI.RefreshPreview then FP.UI.RefreshPreview() end
end

function R.Toggle()
  FP.UI.ShowSettings()
end