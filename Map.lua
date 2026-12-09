local ADDON, FP = ...

local Map = {}
FP.Map = Map

local BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga"
local POLL_INTERVAL = 0.25

local state = { mapId = nil, areas = {}, selected = 1 }
local overlay
local waypointUid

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
  r.label = r:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  r.label:SetPoint("CENTER")
  ov.regions[i] = r
  return r
end

-- The walking loop of an area, drawn as a closed polyline (with a dot on the first stop) on `host`, a frame
-- whose size maps to W x H. Hides the loop when `visible` is false or the area has no route.
function Map.DrawRoute(host, area, W, H, visible)
  if not host.CreateLine then return end
  if not host.routeFrame then
    local rf = CreateFrame("Frame", nil, host)
    rf:SetAllPoints(host)
    rf:SetFrameStrata("FULLSCREEN_DIALOG")
    rf:SetFrameLevel(host:GetFrameLevel() + 20)
    rf:EnableMouse(false)
    host.routeFrame, host.lines = rf, {}
    host.routeStart = rf:CreateTexture(nil, "OVERLAY")
    host.routeStart:SetTexture(BLOB)
    host.routeStart:SetSize(10, 10)
    host.routeStart:SetVertexColor(0.2, 1, 0.2, 1)
  end
  local route = visible and area and area.route
  local n = route and #route > 1 and #route or 0
  for i = 1, math.max(n, #host.lines) do
    local ln = host.lines[i]
    if i <= n then
      if not ln then
        ln = host.routeFrame:CreateLine(nil, "OVERLAY")
        ln:SetThickness(2)
        ln:SetColorTexture(1, 1, 1, 0.85)
        host.lines[i] = ln
      end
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
  Map.DrawRoute(overlay, sel, W, H, drawable and sel ~= nil and sel.mapId == shown)
  for i = 1, math.max(#overlay.regions, #state.areas) do
    local a = state.areas[i]
    if drawable and a and a.mapId == shown then
      local r = getRegion(i)
      local selected = i == state.selected
      r:ClearAllPoints()
      r:SetSize(2 * a.rx * W, 2 * a.ry * H)
      r:SetPoint("CENTER", overlay, "TOPLEFT", a.x * W, -a.y * H)
      if selected then
        r.edge:SetVertexColor(0.1, 1, 0.3, 0.55)
        r.fill:SetVertexColor(0.1, 0.9, 0.3, 0.30)
      elseif a.kind == "gather" then
        r.edge:SetVertexColor(0.8, 0.4, 1, 0.55)
        r.fill:SetVertexColor(0.7, 0.3, 1, 0.30)
      elseif a.kind == "vendor" then
        r.edge:SetVertexColor(0.3, 0.7, 1, 0.55)
        r.fill:SetVertexColor(0.2, 0.5, 1, 0.30)
      else
        r.edge:SetVertexColor(1, 0.8, 0.1, 0.40)
        r.fill:SetVertexColor(1, 0.7, 0.1, 0.18)
      end
      r.label:SetText(a.label or a.btn or string.format("#%d  %.1f%%", i, a.chance * 100))
      r:Show()
    elseif overlay.regions[i] then
      overlay.regions[i]:Hide()
    end
  end
end

local driver = CreateFrame("Frame")
local elapsed = 0
driver:SetScript("OnUpdate", function(_, dt)
  if #state.areas == 0 and not (overlay and overlay:IsShown() and #overlay.regions > 0) then return end
  elapsed = elapsed + dt
  if elapsed < POLL_INTERVAL then return end
  elapsed = 0
  layout()
end)

-- Marks the areas on the world map (visible whenever that zone's map is displayed).
function Map.SetAreas(mapId, areas, selected)
  state.mapId, state.areas, state.selected = mapId, areas or {}, selected or 1
  layout()
end

function Map.Select(index)
  state.selected = index
  layout()
end

function Map.OpenZone(mapId)
  local wm = ensureWorldMap()
  if not wm then return end
  if not wm:IsShown() then pcall(_G.ToggleWorldMap) end
  if wm.SetMapID then pcall(wm.SetMapID, wm, mapId) end
  layout()
end

function Map.ClearWaypoint()
  if waypointUid and _G.TomTom and _G.TomTom.RemoveWaypoint then
    pcall(_G.TomTom.RemoveWaypoint, _G.TomTom, waypointUid)
  end
  waypointUid = nil
  if _G.C_Map and _G.C_Map.ClearUserWaypoint then pcall(_G.C_Map.ClearUserWaypoint) end
end

function Map.Clear()
  Map.ClearWaypoint()
  state.mapId, state.areas = nil, {}
  layout()
end

-- Sets a waypoint (TomTom arrow if available, the built-in map pin otherwise).
-- Returns the name of the navigation method used, or nil when none worked.
function Map.Navigate(area, title)
  Map.ClearWaypoint()

  local tomtom = _G.TomTom
  if tomtom and tomtom.AddWaypoint then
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
