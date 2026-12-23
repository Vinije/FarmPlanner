local _, FP = ...

-- Animated ring of chasing dots used to indicate background work in the UI.
local Spinner = {}
FP.Spinner = Spinner

local DOT_COUNT = 8
local BLOB_TEXTURE = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga"
local STEP_INTERVAL_SEC = 0.09

function Spinner.Create(parent, size)
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(size, size)
  frame.dots = {}

  local radius = (size / 2) - (size * 0.12)
  local dotSize = size * 0.22

  for index = 1, DOT_COUNT do
    local dot = frame:CreateTexture(nil, "OVERLAY")
    dot:SetTexture(BLOB_TEXTURE)
    dot:SetSize(dotSize, dotSize)
    local angle = (index - 1) / DOT_COUNT * 2 * math.pi
    dot:SetPoint("CENTER", frame, "CENTER", math.sin(angle) * radius, math.cos(angle) * radius)
    dot:SetVertexColor(1, 0.82, 0, 1)
    frame.dots[index] = dot
  end

  local elapsed = 0
  local activeStep = 0

  frame:SetScript("OnUpdate", function(_, deltaSeconds)
    elapsed = elapsed + deltaSeconds
    if elapsed < STEP_INTERVAL_SEC then return end
    elapsed = 0

    activeStep = (activeStep % DOT_COUNT) + 1
    for index, dot in ipairs(frame.dots) do
      local age = (activeStep - index) % DOT_COUNT
      dot:SetAlpha(1 - (age / DOT_COUNT * 0.85))
    end
  end)

  frame:Hide()
  return frame
end
