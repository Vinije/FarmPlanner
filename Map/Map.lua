local ADDON, FP = ...

local Map = {}
FP.Map = Map

local BLOB = FP.Theme.TEX.BLOB
local POLL_INTERVAL = 0.25

local state = { mapId = nil, areas = {}, selected = 1 }
local overlay
local waypointUid
local ownPin   -- the map pin this addon set itself: { m, x, y }

-- True when the pin at map m, x, y is the one this addon set (so it is not taken for a pin the player placed).
function Map.IsOwnPin(m, x, y)
  return ownPin ~= nil and ownPin.m == m and math.abs(ownPin.x - x) < 0.002 and math.abs(ownPin.y - y) < 0.002
end

local function ensureWorldMap()
  if not _G.WorldMapFrame and _G.UIParentLoadAddOn then
    pcall(_G.UIParentLoadAddOn, "Blizzard_WorldMap")
  end
  return _G.WorldMapFrame
end

local function getMapChild()
  local wm = ensureWorldMap()
  local sc = wm and wm.ScrollContainer
  return sc and sc.Child or nil
end

local function currentMapId()
  local wm = _G.WorldMapFrame
  if wm and wm.GetMapID then
    local ok, id = pcall(wm.GetMapID, wm)
    if ok and type(id) == "number" then return id end
  end
  return nil
end

local function acquireOverlay()
  local child = getMapChild()
  if not child then return nil end
  if overlay and overlay.child == child then return overlay end
  if overlay then overlay:Hide(); overlay:SetParent(nil) end

  overlay = CreateFrame("Frame", nil, child)
  overlay.child = child
  overlay.regions = {}
  overlay:SetAllPoints(child)
  -- always above the map: its pins and detail frames use their own layers and levels, which differ between clients
  overlay:SetFrameStrata("FULLSCREEN_DIALOG")
  overlay:SetFrameLevel(10)
  overlay:EnableMouse(false)
  return overlay
end

local function getRegion(i)
  local ov = overlay
  local r = ov.regions[i]
  if r then return r end
  r = CreateFrame("Frame", nil, ov)
  r:SetFrameStrata("FULLSCREEN_DIALOG")
  r:EnableMouse(false)
  r.edge = r:CreateTexture(nil, "ARTWORK")
  r.edge:SetTexture(BLOB)
  r.edge:SetAllPoints(r)
  r.fill = r:CreateTexture(nil, "ARTWORK", nil, 1)
  r.fill:SetTexture(BLOB)
  r.fill:SetPoint("TOPLEFT", 4, -4)
  r.fill:SetPoint("BOTTOMRIGHT", -4, 4)
  r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  r.label:SetPoint("CENTER")
  ov.regions[i] = r
  return r
end

-- Paints an area on frame f (which draws it with its edge and fill textures, inset by `inset` pixels). Areas with a
-- shape become a cloud of soft spots placed on their spawn points, and f is resized to fit them; the rest stay an ellipse.
--
-- The outline is the border of the whole cloud: every spawn point adds a soft bump to a field, and the contour of that
-- field (marching squares) is the smooth outline that wraps the points, drawn as a glow and a bright core line.
local CORE_PX = 2
local FIELD_T = 0.13                 -- a single point gives a circle of 0.8 of the radius
local SINGLE_R = 0.8
local CASES = {
  [1] = { 4, 1 }, [2] = { 1, 2 }, [3] = { 4, 2 }, [4] = { 2, 3 }, [5] = { 4, 1, 2, 3 }, [6] = { 1, 3 },
  [7] = { 4, 3 }, [8] = { 3, 4 }, [9] = { 1, 3 }, [10] = { 1, 2, 3, 4 }, [11] = { 2, 3 }, [12] = { 2, 4 },
  [13] = { 1, 2 }, [14] = { 4, 1 },
}

-- The outline of a cloud as flat segments { x1, y1, x2, y2, ... } in map fractions. Cached on the shape.
function Map.Contour(shape)
  if shape.contour then return shape.contour end
  local pts, rx, ry = shape.pts, shape.r / 1.5, shape.r
  local u0, v0, u1, v1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(pts) do
    u0, u1 = math.min(u0, p.x / rx), math.max(u1, p.x / rx)
    v0, v1 = math.min(v0, p.y / ry), math.max(v1, p.y / ry)
  end
  u0, v0, u1, v1 = u0 - 1.1, v0 - 1.1, u1 + 1.1, v1 + 1.1
  local step = math.max(0.2, math.max(u1 - u0, v1 - v0) / 90)
  local nx, ny = math.ceil((u1 - u0) / step), math.ceil((v1 - v0) / step)
  local field = {}
  for i = 0, nx do field[i] = {} for j = 0, ny do field[i][j] = 0 end end
  for _, p in ipairs(pts) do
    local pu, pv = p.x / rx, p.y / ry
    local ia, ib = math.max(0, math.floor((pu - 1 - u0) / step)), math.min(nx, math.ceil((pu + 1 - u0) / step))
    local ja, jb = math.max(0, math.floor((pv - 1 - v0) / step)), math.min(ny, math.ceil((pv + 1 - v0) / step))
    for i = ia, ib do
      local du = u0 + i * step - pu
      for j = ja, jb do
        local dv = v0 + j * step - pv
        local d2 = du * du + dv * dv
        if d2 < 1 then field[i][j] = field[i][j] + (1 - d2) * (1 - d2) end
      end
    end
  end
  local segs = {}
  local function at(i, j) return u0 + i * step, v0 + j * step end
  for i = 0, nx - 1 do
    for j = 0, ny - 1 do
      local a, b, c, d = field[i][j], field[i + 1][j], field[i + 1][j + 1], field[i][j + 1]
      local idx = (a >= FIELD_T and 1 or 0) + (b >= FIELD_T and 2 or 0) + (c >= FIELD_T and 4 or 0) + (d >= FIELD_T and 8 or 0)
      local case = CASES[idx]
      if case then
        local function edge(e)
          local f1, f2, i1, j1, i2, j2
          if e == 1 then f1, f2, i1, j1, i2, j2 = a, b, i, j, i + 1, j
          elseif e == 2 then f1, f2, i1, j1, i2, j2 = b, c, i + 1, j, i + 1, j + 1
          elseif e == 3 then f1, f2, i1, j1, i2, j2 = d, c, i, j + 1, i + 1, j + 1
          else f1, f2, i1, j1, i2, j2 = a, d, i, j, i, j + 1 end
          local t = (FIELD_T - f1) / (f2 - f1)
          local xa, ya = at(i1, j1)
          local xb, yb = at(i2, j2)
          return (xa + (xb - xa) * t) * rx, (ya + (yb - ya) * t) * ry
        end
        for k = 1, #case, 2 do
          local x1, y1 = edge(case[k])
          local x2, y2 = edge(case[k + 1])
          segs[#segs + 1], segs[#segs + 2], segs[#segs + 3], segs[#segs + 4] = x1, y1, x2, y2
        end
      end
    end
  end
  shape.contour = Map.Smooth(segs)
  return shape.contour
end

-- Joins the unordered segments { x1, y1, x2, y2, ... } of a contour into closed loops, thins each loop out and rounds
-- it with Chaikin corner cutting (a quadratic B-spline), so the border is a smooth curve instead of a grid's steps.
function Map.Smooth(segs)
  local function key(x, y) return string.format("%.7f,%.7f", x, y) end
  local ends, n = {}, #segs / 4
  for i = 0, n - 1 do
    local k = i * 4
    for _, e in ipairs({ key(segs[k + 1], segs[k + 2]), key(segs[k + 3], segs[k + 4]) }) do
      ends[e] = ends[e] or {}
      table.insert(ends[e], i)
    end
  end
  local used, out = {}, {}
  for start = 0, n - 1 do
    if not used[start] then
      used[start] = true
      local k = start * 4
      local loop = { { segs[k + 1], segs[k + 2] } }
      local x, y = segs[k + 3], segs[k + 4]
      local first = key(segs[k + 1], segs[k + 2])
      while key(x, y) ~= first do
        loop[#loop + 1] = { x, y }
        local nextSeg
        for _, i in ipairs(ends[key(x, y)] or {}) do
          if not used[i] then nextSeg = i break end
        end
        if not nextSeg then break end
        used[nextSeg] = true
        local q = nextSeg * 4
        if key(segs[q + 1], segs[q + 2]) == key(x, y) then x, y = segs[q + 3], segs[q + 4] else x, y = segs[q + 1], segs[q + 2] end
      end
      -- thin the loop out, then round it
      local pts = loop
      if #pts >= 8 then
        -- relax the grid's jitter (moving average along the loop) before thinning
        for _ = 1, 4 do
          local relaxed, m = {}, #pts
          for i = 1, m do
            local p, a, c = pts[(i - 2) % m + 1], pts[i], pts[i % m + 1]
            relaxed[i] = { (p[1] + 2 * a[1] + c[1]) / 4, (p[2] + 2 * a[2] + c[2]) / 4 }
          end
          pts = relaxed
        end
        local thin = {}
        for i = 1, #pts, 2 do thin[#thin + 1] = pts[i] end
        pts = thin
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
          out[#out + 1], out[#out + 2], out[#out + 3], out[#out + 4] = a[1], a[2], b[1], b[2]
        end
      end
    end
  end
  return out
end

-- Lines of one layer of the outline (glow or core) on frame f; segs are { x1, y1, x2, y2, ... } in pixels from f's top-left.
local function drawLines(f, key, sub, segs, thickness, r, g, b, alpha)
  f[key] = f[key] or {}
  local pool = f[key]
  local n = #segs / 4
  for i = 1, math.max(n, #pool) do
    local ln = pool[i]
    if i <= n and alpha > 0 then
      if not ln then
        ln = f:CreateLine(nil, "ARTWORK", nil, sub)
        pool[i] = ln
      end
      local k = (i - 1) * 4
      ln:SetThickness(thickness)
      ln:SetColorTexture(r, g, b, alpha)
      -- lines have no end caps, so overshoot slightly to close the gaps at the joints
      local x1, y1, x2, y2 = segs[k + 1], segs[k + 2], segs[k + 3], segs[k + 4]
      local dx, dy = x2 - x1, y2 - y1
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 0 then
        local o = thickness * 0.5 / len
        x1, y1, x2, y2 = x1 - dx * o, y1 - dy * o, x2 + dx * o, y2 + dy * o
      end
      ln:SetStartPoint("TOPLEFT", f, x1, -y1)
      ln:SetEndPoint("TOPLEFT", f, x2, -y2)
      ln:Show()
    elseif ln then
      ln:Hide()
    end
  end
end

local function drawOutline(f, segs, r, g, b, edgeA)
  if not f.CreateLine then return end
  local s = FP.RouteView.Settings()
  local core = FP.RouteView.EDGE_WIDTHS[s.edgeWidth] or CORE_PX
  local glow = (FP.RouteView.GLOWS[s.edgeGlow] or FP.RouteView.GLOWS[2])[1]
  -- a soft glow in the area colour, a dark rim that separates the border from the fill, and a bright line on top
  drawLines(f, "glowLines", 0, segs, core + 5, r, g, b, glow > 0 and edgeA * glow or 0)
  drawLines(f, "rimLines", 2, segs, core + 2, 0, 0, 0, 0)
  drawLines(f, "coreLines", 3, segs, core, r + (1 - r) * 0.55, g + (1 - g) * 0.55, b + (1 - b) * 0.55, math.min(1, edgeA * 1.2))
end

-- The inside of an outline as thin horizontal rectangles { x1, y1, x2, y2 } (pixels from the frame's top-left): each row
-- is filled between the crossings of the outline, so the fill is as smooth as the border and no wider than it.
local ROW_PX = 2
local function scanFill(segs, height)
  local strips = {}
  local n = #segs / 4
  for y = ROW_PX / 2, height, ROW_PX do
    local xs = {}
    for i = 0, n - 1 do
      local k = i * 4
      local ya, yb = segs[k + 2], segs[k + 4]
      if (ya <= y) ~= (yb <= y) then
        xs[#xs + 1] = segs[k + 1] + (y - ya) / (yb - ya) * (segs[k + 3] - segs[k + 1])
      end
    end
    table.sort(xs)
    for i = 1, #xs - 1, 2 do
      strips[#strips + 1], strips[#strips + 2] = xs[i], y - ROW_PX / 2
      strips[#strips + 1], strips[#strips + 2] = xs[i + 1], y + ROW_PX / 2
    end
  end
  return strips
end

local ELLIPSE_STEPS = 40

function Map.PaintArea(f, anchor, a, W, H, inset, er, eg, eb, fr, fg, fb, fillA, edgeA, minSize)
  local shape = a.shape
  local pts = shape and shape.pts
  if not (pts and #pts > 0) then
    local w, h = math.max(2 * a.rx * W, minSize or 0), math.max(2 * a.ry * H, minSize or 0)
    f:SetSize(w, h)
    f:ClearAllPoints()
    f:SetPoint("CENTER", anchor, "TOPLEFT", a.x * W, -a.y * H)
    f.edge:Hide()
    f.fill:Show()
    f.fill:SetVertexColor(fr, fg, fb, fillA)
    for _, t in ipairs(f.spotFills or {}) do t:Hide() end
    for _, t in ipairs(f.fillStrips or {}) do t:Hide() end
    local segs = {}
    for i = 0, ELLIPSE_STEPS - 1 do
      local t1, t2 = i / ELLIPSE_STEPS * 2 * math.pi, (i + 1) / ELLIPSE_STEPS * 2 * math.pi
      local k = #segs
      segs[k + 1], segs[k + 2] = w / 2 + (w / 2 - 2) * math.cos(t1), h / 2 + (h / 2 - 2) * math.sin(t1)
      segs[k + 3], segs[k + 4] = w / 2 + (w / 2 - 2) * math.cos(t2), h / 2 + (h / 2 - 2) * math.sin(t2)
    end
    drawOutline(f, segs, er, eg, eb, edgeA)
    return
  end
  local sx, sy = shape.r / 1.5 * W, shape.r * H
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(pts) do
    x0, x1 = math.min(x0, p.x * W - sx), math.max(x1, p.x * W + sx)
    y0, y1 = math.min(y0, p.y * H - sy), math.max(y1, p.y * H + sy)
  end
  f:SetSize(math.max(x1 - x0, minSize or 0), math.max(y1 - y0, minSize or 0))
  f:ClearAllPoints()
  f:SetPoint("CENTER", anchor, "TOPLEFT", (x0 + x1) / 2, -(y0 + y1) / 2)
  f.edge:Hide()
  f.fill:Hide()

  -- the border: the contour in map fractions, moved to this frame's pixels
  local contour = Map.Contour(shape)
  local segs = {}
  for k = 1, #contour, 2 do
    segs[k] = contour[k] * W - x0
    segs[k + 1] = contour[k + 1] * H - y0
  end
  drawOutline(f, segs, er, eg, eb, edgeA)

  -- the inner area: one flat colour over everything inside the outline
  f.fillStrips = f.fillStrips or {}
  local strips = scanFill(segs, y1 - y0)
  local n = #strips / 4
  for i = 1, math.max(n, #f.fillStrips) do
    local t = f.fillStrips[i]
    if i <= n then
      if not t then
        t = f:CreateTexture(nil, "ARTWORK", nil, 1)
        f.fillStrips[i] = t
      end
      local k = (i - 1) * 4
      t:SetColorTexture(fr, fg, fb, fillA)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", f, "TOPLEFT", strips[k + 1], -strips[k + 2])
      t:SetSize(math.max(strips[k + 3] - strips[k + 1], 0.5), ROW_PX)
      t:Show()
    elseif t then
      t:Hide()
    end
  end
  for _, t in ipairs(f.spotFills or {}) do t:Hide() end
end

-- The walking loop of an area, drawn as a closed polyline (with a dot on the first stop) on `host`, a frame
-- whose size maps to W x H. Hides the loop when `visible` is false or the area has no route.
function Map.DrawRoute(host, area, W, H, visible)
  if not host.CreateLine then return end
  if not host.routeFrame then
    local rf = CreateFrame("Frame", nil, host)
    rf:SetAllPoints(host)
    rf:SetFrameLevel(host:GetFrameLevel() + 20)
    if host == overlay then rf:SetFrameStrata("FULLSCREEN_DIALOG") end
    rf:EnableMouse(false)
    host.routeFrame, host.lines = rf, {}
    host.routeStart = rf:CreateTexture(nil, "OVERLAY")
    host.routeStart:SetTexture(BLOB)
    host.routeStart:SetSize(10, 10)
    host.routeStart:SetVertexColor(0.2, 1, 0.2, 1)
  end
  local route = visible and area and (area.walk or area.route)
  local n = route and #route > 1 and #route or 0
  for i = 1, math.max(n, #host.lines) do
    local ln = host.lines[i]
    if i <= n then
      if not ln then
        ln = host.routeFrame:CreateLine(nil, "OVERLAY")
        host.lines[i] = ln
      end
      ln:SetThickness(FP.RouteView.Width())
      ln:SetColorTexture(FP.RouteView.Color())
      local a, b = route[i], route[i % n + 1]
      ln:SetStartPoint("TOPLEFT", host, a.x * W, -a.y * H)
      ln:SetEndPoint("TOPLEFT", host, b.x * W, -b.y * H)
      ln:Show()
    elseif ln then
      ln:Hide()
    end
  end
  if n > 0 then
    host.routeStart:ClearAllPoints()
    host.routeStart:SetPoint("CENTER", host, "TOPLEFT", route[1].x * W, -route[1].y * H)
    host.routeStart:Show()
  else
    host.routeStart:Hide()
  end
end
local function layout()
  if not acquireOverlay() then return end
  local W, H = overlay.child:GetWidth(), overlay.child:GetHeight()
  local shown = currentMapId()
  local drawable = shown ~= nil and W > 0 and H > 0
  local sel = state.areas[state.selected]
  Map.DrawRoute(overlay, sel, W, H, drawable and sel ~= nil and sel.mapId == shown and FP.RouteView.Settings().world)
  for i = 1, math.max(#overlay.regions, #state.areas) do
    local a = state.areas[i]
    if drawable and a and a.mapId == shown then
      local r = getRegion(i)
      local selected = i == state.selected
      local er, eg, eb, fr, fg, fb, fillA, edgeA, labels = FP.RouteView.AreaStyle(a, selected, false)
      Map.PaintArea(r, overlay, a, W, H, 8, er, eg, eb, fr, fg, fb, fillA, edgeA)
      r.label:SetShown(labels)
      -- same as the preview in the window: the drop rate in white, or the label for areas that have none
      if a.chance and not a.discoverMode then
        r.label:SetTextColor(1, 1, 1)
        r.label:SetText(FP.UIFormat.Chance(a.chance))
      else
        r.label:SetTextColor(1, 0.82, 0)
        r.label:SetText(a.label or a.btn or string.format("#%d", i))
      end
      r:Show()
    elseif overlay.regions[i] then
      overlay.regions[i]:Hide()
    end
  end
end

-- Ctrl + Shift + left click anywhere on the world map navigates to that point. The map is created on demand, so the
-- hook is put on it as soon as it exists. A small hint on the map tells the player.
local clickHooked
local function hookClicks()
  local wm = _G.WorldMapFrame
  local sc = wm and wm.ScrollContainer
  if not (sc and sc.HookScript and sc.GetNormalizedCursorPosition) then return false end
  local hintFrame = CreateFrame("Frame", nil, sc)
  hintFrame:SetFrameLevel(sc:GetFrameLevel() + 300)
  hintFrame:SetSize(330, 20)
  hintFrame:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", 8, 8)
  hintFrame:EnableMouse(false)
  hintFrame.bg = hintFrame:CreateTexture(nil, "BACKGROUND")
  hintFrame.bg:SetAllPoints()
  hintFrame.bg:SetColorTexture(0, 0, 0, 0.55)
  hintFrame.text = hintFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hintFrame.text:SetPoint("CENTER")
  hintFrame.text:SetText("|cffffd100Ctrl + Shift + click|r: navigate here  (Farm & Travel Advisor)")
  sc:HookScript("OnMouseUp", function(self, button)
    if button ~= "LeftButton" or not (IsShiftKeyDown() and IsControlKeyDown()) then return end
    local x, y = self:GetNormalizedCursorPosition()
    local m = wm.GetMapID and wm:GetMapID()
    if not (m and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return end
    FP.Nav.StartPoint(m, x, y)
  end)
  return true
end

local hookWatch = CreateFrame("Frame")
local hookAcc = 0
hookWatch:SetScript("OnUpdate", function(self, dt)
  hookAcc = hookAcc + dt
  if hookAcc < 1 then return end
  hookAcc = 0
  if hookClicks() then
    clickHooked = true
    self:SetScript("OnUpdate", nil)
  end
end)

local driver = CreateFrame("Frame")
local elapsed = 0
driver:SetScript("OnUpdate", function(_, dt)
  if #state.areas == 0 and not (overlay and overlay:IsShown() and #overlay.regions > 0) then return end
  elapsed = elapsed + dt
  if elapsed < POLL_INTERVAL then return end
  elapsed = 0
  local ok, err = pcall(layout)
  if not ok and not Map.failed then
    Map.failed = true
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "world map overlay error: " .. tostring(err))
  end
end)

-- Marks the areas on the world map (visible whenever that zone's map is displayed).
local function refineSelected()
  local a = state.areas[state.selected]
  if a and FP.WalkLoops then
    FP.WalkLoops.Refine(a, function()
      layout()
      if FP.UI and FP.UI.RefreshPreview then FP.UI.RefreshPreview() end
    end)
  end
end

function Map.SetAreas(mapId, areas, selected)
  state.mapId, state.areas, state.selected = mapId, areas or {}, selected or 1
  pcall(layout)
  pcall(refineSelected)
end

-- /farm map: what the world map overlay holds.
function Map.Status()
  local shown = 0
  for _, r in ipairs(overlay and overlay.regions or {}) do if r:IsShown() then shown = shown + 1 end end
  local parts = { string.format("world map overlay: %d area(s) pushed, %d drawn now", #state.areas, shown) }
  parts[#parts + 1] = overlay and string.format("overlay level %s, strata %s", tostring(overlay:GetFrameLevel()), tostring(overlay:GetFrameStrata()))
    or "overlay not created yet (open the world map once)"
  return parts
end

-- The selected area (its route is what the minimap shows), or nil.
function Map.Selected()
  return state.areas[state.selected]
end

function Map.Refresh()
  layout()
end

function Map.Select(index)
  state.selected = index
  pcall(layout)
  pcall(refineSelected)
end

function Map.OpenZone(mapId)
  local wm = ensureWorldMap()
  if not wm then return end
  if not wm:IsShown() then pcall(_G.ToggleWorldMap) end
  if wm.SetMapID then pcall(wm.SetMapID, wm, mapId) end
  local ok, err = pcall(layout)
  if not ok then DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "world map overlay error: " .. tostring(err)) end
end

function Map.ClearWaypoint()
  if waypointUid and _G.TomTom and _G.TomTom.RemoveWaypoint then
    pcall(_G.TomTom.RemoveWaypoint, _G.TomTom, waypointUid)
  end
  waypointUid = nil
  ownPin = nil
  if _G.C_Map and _G.C_Map.ClearUserWaypoint then pcall(_G.C_Map.ClearUserWaypoint) end
end

function Map.Clear()
  Map.ClearWaypoint()
  if FP.Nav then FP.Nav.Cancel() end
  state.mapId, state.areas = nil, {}
  layout()
end

-- Sets a waypoint (TomTom arrow if available, the built-in map pin otherwise).
-- Returns the name of the navigation method used, or nil when none worked.
function Map.Navigate(area, title, pinOnly)
  Map.ClearWaypoint()

  local tomtom = _G.TomTom
  if tomtom and tomtom.AddWaypoint and not pinOnly then
    local ok, uid = pcall(tomtom.AddWaypoint, tomtom, area.mapId, area.tx, area.ty, {
      title = title, persistent = false, minimap = true, world = true, crazy = true,
      from = "FarmPlanner", silent = true,
    })
    if ok and uid then
      waypointUid = uid
      return "TomTom"
    end
  end

  local cm, point = _G.C_Map, _G.UiMapPoint
  if cm and cm.SetUserWaypoint and point and point.CreateFromCoordinates then
    ownPin = { m = area.mapId, x = area.tx, y = area.ty }
    local ok = pcall(function()
      cm.SetUserWaypoint(point.CreateFromCoordinates(area.mapId, area.tx, area.ty))
      if _G.C_SuperTrack and _G.C_SuperTrack.SetSuperTrackedUserWaypoint then
        _G.C_SuperTrack.SetSuperTrackedUserWaypoint(true)
      end
    end)
    if ok then return "map pin" end
  end
  return nil
end
