local ADDON, FP = ...

-- The look of the main window: a dark header strip with the logo and the name, and thin boxes that separate the
-- sections of the farm tab. Sections are bordered boxes with no fill: the page stays one flat colour, so the active
-- tab (which has that colour) blends into it. A new section is one more rectangle in UI\Layout.lua.
local UI, L = FP.UI, FP.Layout

local LOGO = FP.Theme.TEX.LOGO
local ACCENT = FP.Theme.ACCENT      -- the line under the header
UI.ACCENT = ACCENT

local function section(f, r)
  local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
  box:SetPoint("TOPLEFT", r.x, r.y)
  box:SetSize(r.w, r.h)
  FP.Widgets.GoldFrame(box, true)
  return box
end

-- The header: dark strip, gold line, logo and name.
function UI.BuildHeader(f)
  local strip = f:CreateTexture(nil, "BACKGROUND")
  strip:SetPoint("TOPLEFT", 4, -4)
  strip:SetPoint("TOPRIGHT", -4, -4)
  strip:SetHeight(L.HEADER_H - 4)
  strip:SetColorTexture(unpack(FP.Theme.HEADER_STRIP))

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
  -- local ok, title = pcall(f.CreateFontString, f, nil, "OVERLAY", "GameFontNormalHuge")
  -- if not ok or not title then title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge") end
  -- f.title = title
  -- f.title:SetPoint("TOPLEFT", L.TITLE_X, -(L.HEADER_H / 2) + 11)
  -- f.title:SetText(FP.NAME)

  local HEADER_FONT = FP.Theme.TEX.TITLE_FONT

  -- Main title: FARM & TRAVEL ADVISOR
  local title = f:CreateFontString(nil, "OVERLAY")
  title:SetFont(HEADER_FONT, 17, "") -- or "OUTLINE" for a crisp edge
  title:SetText("FARM & TRAVEL ADVISOR")
  f.title = title
  f.title:SetPoint("TOPLEFT", L.TITLE_X, -(L.HEADER_H / 2) + 11)
  title:SetTextColor(unpack(FP.Theme.TITLE))
  title:SetShadowColor(0, 0, 0, 0.9)
  title:SetShadowOffset(1, -1)

  -- Subtitle: v3.0.0 • Stand-alone Advisor
  local subtitle = f:CreateFontString(nil, "OVERLAY")
  subtitle:SetFont(FP.Theme.TEX.SUBTITLE_FONT, 11, "")
  subtitle:SetText("v" .. FP.VERSION .. " • Stand-alone Advisor")
  subtitle:SetTextColor(unpack(FP.Theme.SUBTITLE))
  subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
  
end

-- Boxes around the three sections of the farm tab.
function UI.BuildSections(f)
  section(f, L.SECTION_FIND)
  section(f, L.SECTION_RESULTS)
  section(f, L.SECTION_SIDE)
end
