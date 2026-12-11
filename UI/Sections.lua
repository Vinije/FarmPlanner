local ADDON, FP = ...

-- The look of the main window: a dark header strip with the logo and the name, and thin boxes that separate the
-- sections of the farm tab. Sections are bordered boxes with no fill: the page stays one flat colour, so the active
-- tab (which has that colour) blends into it. A new section is one more rectangle in UI\Layout.lua.
local UI, L = FP.UI, FP.Layout

local LOGO = "Interface\\AddOns\\FarmPlanner\\Media\\Logo.tga"
local BORDER = { 0.32, 0.27, 0.14, 0.95 }    -- dull gold
local ACCENT = { 0.78, 0.62, 0.2, 0.8 }      -- brighter gold for the line under the header
UI.ACCENT = ACCENT

local function section(f, r)
  local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
  box:SetPoint("TOPLEFT", r.x, r.y)
  box:SetSize(r.w, r.h)
  box:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  box:SetBackdropBorderColor(unpack(BORDER))
  return box
end

-- The header: dark strip, gold line, logo and name.
function UI.BuildHeader(f)
  local strip = f:CreateTexture(nil, "BACKGROUND")
  strip:SetPoint("TOPLEFT", 4, -4)
  strip:SetPoint("TOPRIGHT", -4, -4)
  strip:SetHeight(L.HEADER_H - 4)
  strip:SetColorTexture(0.02, 0.02, 0.03, 1)

  local line = f:CreateTexture(nil, "BORDER")
  line:SetPoint("TOPLEFT", 4, -L.HEADER_H)
  line:SetPoint("TOPRIGHT", -4, -L.HEADER_H)
  line:SetHeight(1)
  line:SetColorTexture(unpack(ACCENT))

  f.logo = f:CreateTexture(nil, "ARTWORK")
  f.logo:SetTexture(LOGO)
  f.logo:SetSize(L.LOGO_SIZE, L.LOGO_SIZE)
  f.logo:SetPoint("TOPLEFT", L.LOGO_X, -(L.HEADER_H - L.LOGO_SIZE) / 2)

  -- a big title where the client has the large font, the normal large one otherwise
  local ok, title = pcall(f.CreateFontString, f, nil, "OVERLAY", "GameFontNormalHuge")
  if not ok or not title then title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge") end
  f.title = title
  f.title:SetPoint("TOPLEFT", L.TITLE_X, -(L.HEADER_H / 2) + 11)
  f.title:SetText(FP.NAME)
end

-- Boxes around the three sections of the farm tab and a divider between the filters and the details.
function UI.BuildSections(f)
  section(f, L.SECTION_FIND)
  section(f, L.SECTION_RESULTS)
  section(f, L.SECTION_SIDE)

  local divider = f:CreateTexture(nil, "BORDER")
  divider:SetPoint("TOPLEFT", L.SECTION_SIDE.x + 8, L.DIVIDER_Y)
  divider:SetSize(L.SECTION_SIDE.w - 16, 1)
  divider:SetColorTexture(unpack(BORDER))
end
