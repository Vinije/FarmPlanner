local _, FP = ...

-- Header strip (logo, title, subtitle) and bordered section frames for the farm tab.
local UI, Layout = FP.UI, FP.Layout

local LOGO_TEXTURE = FP.Theme.TEX.LOGO
local ACCENT_COLOR = FP.Theme.ACCENT
UI.ACCENT = ACCENT_COLOR

local function createSectionFrame(parent, rect)
  local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  box:SetPoint("TOPLEFT", rect.x, rect.y)
  box:SetSize(rect.w, rect.h)
  FP.Widgets.GoldFrame(box, true)
  return box
end

function UI.BuildHeader(frame)
  local strip = frame:CreateTexture(nil, "BACKGROUND")
  strip:SetPoint("TOPLEFT", 4, -4)
  strip:SetPoint("TOPRIGHT", -4, -4)
  strip:SetHeight(Layout.HEADER_H - 4)
  strip:SetColorTexture(unpack(FP.Theme.HEADER_STRIP))

  local dividerLine = frame:CreateTexture(nil, "BORDER")
  dividerLine:SetPoint("TOPLEFT", 4, -Layout.HEADER_H)
  dividerLine:SetPoint("TOPRIGHT", -4, -Layout.HEADER_H)
  dividerLine:SetHeight(1)
  dividerLine:SetColorTexture(unpack(ACCENT_COLOR))

  frame.logo = frame:CreateTexture(nil, "ARTWORK")
  frame.logo:SetTexture(LOGO_TEXTURE)
  frame.logo:SetSize(Layout.LOGO_SIZE, Layout.LOGO_SIZE)
  frame.logo:SetPoint("TOPLEFT", Layout.LOGO_X, -(Layout.HEADER_H - Layout.LOGO_SIZE) / 2)

  local title = frame:CreateFontString(nil, "OVERLAY")
  title:SetFont(FP.Theme.TEX.TITLE_FONT, 17, "")
  title:SetText(FP.NAME)
  title:SetPoint("TOPLEFT", Layout.TITLE_X, -(Layout.HEADER_H / 2) + 11)
  title:SetTextColor(unpack(FP.Theme.TITLE))
  title:SetShadowColor(0, 0, 0, 0.9)
  title:SetShadowOffset(1, -1)
  frame.title = title

  local subtitle = frame:CreateFontString(nil, "OVERLAY")
  subtitle:SetFont(FP.Theme.TEX.SUBTITLE_FONT, 11, "")
  subtitle:SetText("v" .. FP.VERSION .. " • Stand-alone Advisor")
  subtitle:SetTextColor(unpack(FP.Theme.SUBTITLE))
  subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
end

function UI.BuildSections(frame)
  createSectionFrame(frame, Layout.SECTION_FIND)
  createSectionFrame(frame, Layout.SECTION_RESULTS)
  createSectionFrame(frame, Layout.SECTION_SIDE)
end
