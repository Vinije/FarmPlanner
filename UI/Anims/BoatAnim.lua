local _, FP = ...

-- Boat travel busy animation overlay for WoW: Forever (reusable across other flavors).
-- Draws a dotted route loop across the preview frame with a rotating/bobbing ship icon.
FP.BoatAnim = FP.BoatAnim or {}

-- Normalized waypoints (0..1 relative to overlay BOTTOMLEFT -> TOPRIGHT).
-- Tracing a gentle figure-8 / ocean-crossing loop inside the preview window.
local DEFAULT_WAYPOINTS = {
  { x = 0.14, y = 0.28 },
  { x = 0.26, y = 0.56 },
  { x = 0.44, y = 0.72 },
  { x = 0.64, y = 0.64 },
  { x = 0.82, y = 0.46 },
  { x = 0.76, y = 0.24 },
  { x = 0.54, y = 0.20 },
  { x = 0.34, y = 0.34 },
  { x = 0.14, y = 0.28 },
}

-- Safe fallback candidates for ship/boat icons in Forever / Classic / Retail.
-- You can also pass a custom texture path or atlas name into FP.BoatAnim.Create(parent, opts).
local DEFAULT_ATLAS_CANDIDATES = {
  "Taxi_Frame_Gray",
  "Vehicle-Air-Horde",
  "poi-travel-boat",
}

local function trySetBoatTexture(tex, customAtlas, customTex)
  if customTex then
    tex:SetTexture(customTex)
    return true
  end
  if customAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(customAtlas) then
    tex:SetAtlas(customAtlas, false)
    return true
  end
  if C_Texture and C_Texture.GetAtlasInfo then
    for _, name in ipairs(DEFAULT_ATLAS_CANDIDATES) do
      if C_Texture.GetAtlasInfo(name) then
        tex:SetAtlas(name, false)
        return true
      end
    end
  end
  -- Clean guaranteed built-in fallback (compass / voyage style icon)
  tex:SetTexture("Interface\\Icons\\INV_Misc_Map02")
  return false
end

local function buildSegmentLengths(points)
  local lengths, total = {}, 0
  for i = 1, #points - 1 do
    local dx = points[i + 1].x - points[i].x
    local dy = points[i + 1].y - points[i].y
    local len = math.sqrt(dx * dx + dy * dy)
    lengths[i] = len
    total = total + len
  end
  return lengths, total
end

local function samplePath(points, lengths, total, dist)
  local d = dist % total
  local acc = 0
  for i = 1, #lengths do
    local seg = lengths[i]
    if d <= acc + seg or i == #lengths then
      local t = seg > 0 and (d - acc) / seg or 0
      local p0, p1 = points[i], points[i + 1]
      return p0.x + (p1.x - p0.x) * t, p0.y + (p1.y - p0.y) * t, p1.x - p0.x, p1.y - p0.y
    end
    acc = acc + seg
  end
  return points[1].x, points[1].y, 1, 0
end

function FP.BoatAnim.Create(parent, opts)
  opts = opts or {}
  local points = opts.waypoints or DEFAULT_WAYPOINTS
  local speed = opts.speed or 0.22 -- normalized path units per second
  local boatSize = opts.size or 28
  local dotCount = opts.dotCount or 26
  local dotSize = opts.dotSize or 4

  local container = CreateFrame("Frame", nil, parent)
  container:SetAllPoints(parent)

  -- Build dotted trail along the route
  local lengths, total = buildSegmentLengths(points)
  local dots = {}
  for i = 1, dotCount do
    local dot = container:CreateTexture(nil, "ARTWORK")
    dot:SetSize(dotSize, dotSize)
    dot:SetColorTexture(1, 0.88, 0.55, 0.65)
    dots[i] = dot
  end

  local boat = container:CreateTexture(nil, "OVERLAY")
  boat:SetSize(boatSize, boatSize)
  trySetBoatTexture(boat, opts.atlas, opts.texture)

  local elapsedTotal = 0
  local lastW, lastH = 0, 0

  local function layoutDots(w, h)
    for i = 1, dotCount do
      local frac = (i - 1) / dotCount
      local nx, ny = samplePath(points, lengths, total, frac * total)
      dots[i]:ClearAllPoints()
      dots[i]:SetPoint("CENTER", container, "BOTTOMLEFT", nx * w, ny * h)
    end
  end

  container:SetScript("OnShow", function()
    elapsedTotal = 0
    lastW, lastH = 0, 0
  end)

  container:SetScript("OnUpdate", function(self, elapsed)
    local w, h = self:GetWidth(), self:GetHeight()
    if w <= 1 or h <= 1 then return end

    if w ~= lastW or h ~= lastH then
      lastW, lastH = w, h
      layoutDots(w, h)
    end

    elapsedTotal = elapsedTotal + elapsed
    local dist = elapsedTotal * speed
    local nx, ny, dx, dy = samplePath(points, lengths, total, dist)
    local bob = math.sin(elapsedTotal * 5) * 2.5

    boat:ClearAllPoints()
    boat:SetPoint("CENTER", self, "BOTTOMLEFT", nx * w, ny * h + bob)

    -- Point the icon in direction of travel (if texture API supports SetRotation)
    if boat.SetRotation then
      local angle = math.atan2(dy * h, dx * w)
      boat:SetRotation(angle)
    end

    -- Subtle animated wake: brighten dots closest behind the boat
    local headFrac = (dist % total) / total
    for i = 1, dotCount do
      local dotFrac = (i - 1) / dotCount
      local behind = (headFrac - dotFrac) % 1
      local alpha = behind < 0.25 and (0.95 - behind * 2.2) or 0.30
      dots[i]:SetAlpha(alpha)
    end
  end)

  container.boat = boat
  container.dots = dots
  return container
end
