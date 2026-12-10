local ADDON, FP = ...

-- A small spinner: a ring of dots whose brightness chases around. Create(parent, size) returns a frame that
-- animates while it is shown.
local S = {}
FP.Spinner = S

local DOTS = 8
local BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga"

function S.Create(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.dots = {}
  local radius = size / 2 - size * 0.12
  for i = 1, DOTS do
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetTexture(BLOB)
    t:SetSize(size * 0.22, size * 0.22)
    local a = (i - 1) / DOTS * 2 * math.pi
    t:SetPoint("CENTER", f, "CENTER", math.sin(a) * radius, math.cos(a) * radius)
    t:SetVertexColor(1, 0.82, 0, 1)
    f.dots[i] = t
  end
  local acc, step = 0, 0
  f:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.09 then return end
    acc = 0
    step = step % DOTS + 1
    for i, t in ipairs(f.dots) do
      local age = (step - i) % DOTS
      t:SetAlpha(1 - age / DOTS * 0.85)
    end
  end)
  f:Hide()
  return f
end
