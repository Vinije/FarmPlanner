local ADDON, FP = ...

local Map = {}
FP.Map = Map

local BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga"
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
function Map.PaintArea(f, anchor, a, W, H, inset, er, eg, eb, fr, fg, fb, fillA, edgeA, minSize)
  local shape = a.shape
  local pts = shape and shape.pts
  if not (pts and #pts > 0) then
    f:SetSize(math.max(2 * a.rx * W, minSize or 0), math.max(2 * a.ry * H, minSize or 0))
    f:ClearAllPoints()
    f:SetPoint("CENTER", anchor, "TOPLEFT", a.x * W, -a.y * H)
    f.edge:Show()
    f.fill:Show()
    f.edge:SetVertexColor(er, eg, eb, edgeA)
    f.fill:SetVertexColor(fr, fg, fb, fillA)
    for _, t in ipairs(f.spots or {}) do t:Hide() end
    for _, t in ipairs(f.spotFills or {}) do t:Hide() end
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
  f.spots, f.spotFills = f.spots or {}, f.spotFills or {}
  -- overlapping spots add up, so each one is fainter than a single area would be
  local fade = #pts > 1 and 0.6 or 1
  for i = 1, math.max(#pts, #f.spots) do
    local p = pts[i]
    if p then
      if not f.spots[i] then
        local e = f:CreateTexture(nil, "ARTWORK")
        e:SetTexture(BLOB)
        local fl = f:CreateTexture(nil, "ARTWORK", nil, 1)
        fl:SetTexture(BLOB)
        f.spots[i], f.spotFills[i] = e, fl
      end
      local e, fl = f.spots[i], f.spotFills[i]
      local px, py = p.x * W - x0, p.y * H - y0
      e:SetSize(2 * sx, 2 * sy)
      e:ClearAllPoints()
      e:SetPoint("CENTER", f, "TOPLEFT", px, -py)
      fl:SetSize(math.max(2 * sx - inset, 2), math.max(2 * sy - inset, 2))
      fl:ClearAllPoints()
      fl:SetPoint("CENTER", e, "CENTER")
      e:SetVertexColor(er, eg, eb, edgeA * fade)
      fl:SetVertexColor(fr, fg, fb, fillA * fade)
      e:Show()
      fl:Show()
    else
      f.spots[i]:Hide()
      f.spotFills[i]:Hide()
    end
  end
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
