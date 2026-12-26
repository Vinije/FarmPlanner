local addonName, FP = ...
FP.BoatAnim = FP.BoatAnim or {}

local DEFAULT_WAYPOINTS = {
  { 0.16, 0.28 },
  { 0.28, 0.20 },
  { 0.45, 0.24 },
  { 0.54, 0.42 },
  { 0.68, 0.34 },
  { 0.82, 0.46 },
  { 0.78, 0.70 },
  { 0.58, 0.76 },
  { 0.44, 0.64 },
  { 0.24, 0.72 },
  { 0.14, 0.52 },
}

local function buildSegments(points)
  local segs = {}
  local total = 0
  local n = #points
  for i = 1, n do
    local a = points[i]
    local b = points[(i % n) + 1]
    local dx = b[1] - a[1]
    local dy = b[2] - a[2]
    local len = math.sqrt(dx * dx + dy * dy)
    segs[i] = { ax = a[1], ay = a[2], bx = b[1], by = b[2], dx = dx, dy = dy, len = len, startDist = total }
    total = total + len
  end
  return segs, total
end

local function samplePath(segs, total, dist)
  dist = dist % total
  for i = 1, #segs do
    local s = segs[i]
    if dist <= s.startDist + s.len then
      local t = s.len > 0 and (dist - s.startDist) / s.len or 0
      return s.ax + s.dx * t, s.ay + s.dy * t, s.dx, s.dy
    end
  end
  local s = segs[1]
  return s.ax, s.ay, s.dx, s.dy
end

local function lerpAngle(a, b, t)
  local diff = (b - a + math.pi) % (2 * math.pi) - math.pi
  return a + diff * t
end

function FP.BoatAnim.Create(parent, opts)
  opts = opts or {}
  local points = opts.waypoints or DEFAULT_WAYPOINTS
  local speed = opts.speed or 0.14          -- normalized map units per second
  local boatSize = opts.size or 45
  local dotCount = opts.dotCount or 28
  local dotSize = opts.dotSize or 4
  local turnSpeed = opts.turnSpeed or 8     -- radians/sec smoothing
  local texturePath = opts.texture or "Interface\\AddOns\\FarmPlanner\\media\\boat.tga"
  -- boat.tga points straight UP (North = +pi/2). Subtract pi/2 so SetRotation(0) faces North.
  local headingOffset = opts.headingOffset or (-math.pi / 2)

  local frame = CreateFrame("Frame", nil, parent)
  frame:SetAllPoints(parent)

  local segs, total = buildSegments(points)

  -- Dotted travel trail
  local dots = {}
  for i = 1, dotCount do
    local dot = frame:CreateTexture(nil, "ARTWORK")
    dot:SetSize(dotSize, dotSize)
    dot:SetColorTexture(0.95, 0.88, 0.65, 0.35)
    dots[i] = dot
  end

  -- Boat texture
  local boat = frame:CreateTexture(nil, "OVERLAY")
  boat:SetSize(boatSize, boatSize)
  if opts.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(opts.atlas) then
    boat:SetAtlas(opts.atlas, false)
  else
    boat:SetTexture(texturePath)
  end

  local progress = 0
  local currentAngle = nil
  local bobTime = 0

  local function updateLayout(dt)
    local w = frame:GetWidth() or 0
    local h = frame:GetHeight() or 0
    if w <= 0 or h <= 0 then return end

    progress = (progress + speed * dt) % total
    bobTime = bobTime + dt

    -- Place dotted trail and fade in the wake directly behind the boat
    for i = 1, dotCount do
      local dDist = ((i - 1) / dotCount) * total
      local dx, dy = samplePath(segs, total, dDist)
      local dot = dots[i]
      dot:ClearAllPoints()
      dot:SetPoint("CENTER", frame, "BOTTOMLEFT", dx * w, dy * h)

      local behind = (progress - dDist) % total
      local wake = math.max(0, 1 - behind / (total * 0.25))
      dot:SetAlpha(0.20 + wake * 0.70)
    end

    -- Sample boat position & direction in pixel space so rotation matches screen aspect ratio
    local x, y, vx, vy = samplePath(segs, total, progress)
    local bob = math.sin(bobTime * 4.5) * 1.5
    boat:ClearAllPoints()
    boat:SetPoint("CENTER", frame, "BOTTOMLEFT", x * w, y * h + bob)

    local targetAngle = math.atan2(vy * h, vx * w) + headingOffset
    if not currentAngle then
      currentAngle = targetAngle
    else
      local blend = math.min(1, dt * turnSpeed)
      currentAngle = lerpAngle(currentAngle, targetAngle, blend)
    end
    boat:SetRotation(currentAngle)
  end

  frame:SetScript("OnUpdate", function(_, elapsed)
    updateLayout(elapsed)
  end)

  frame:SetScript("OnShow", function()
    updateLayout(0)
  end)

  frame.boat = boat
  frame.dots = dots
  return frame
end
