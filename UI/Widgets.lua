local _, FP = ...

-- Reusable UI widget builders: frames, borders, buttons, pills, tabs, cards, dropdowns, sliders, and virtual lists.
local Widgets = {}
FP.Widgets = Widgets

local Theme = FP.Theme
Widgets.ROW_H = 20
local ROW_HEIGHT = Widgets.ROW_H

local DEFAULT_BACKDROP = {
  bgFile = Theme.TEX.PANEL_BG,
  tile = true,
  tileSize = 16,
}

local RINGS_BIG = {
  { 1, Theme.BEZEL_OUTER },
  { 1, Theme.BEZEL },
  { 1, Theme.BEZEL_INNER },
}
local RINGS_THIN = {
  { 1, Theme.DIVIDER },
  { 1, Theme.DIVIDER_OUTER },
}

local STRATA_ORDER = {
  "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}
local isWorldMapHooked = false
local windowsBelowMap = {}

function Widgets.GoldFrame(frame, useThinStyle)
  local inset = 0
  for _, ring in ipairs(useThinStyle and RINGS_THIN or RINGS_BIG) do
    local color = ring[2]
    local function addEdge(p1, p2, width, height, x1, y1, x2, y2)
      local tex = frame:CreateTexture(nil, "BORDER")
      tex:SetPoint(p1, x1, y1)
      tex:SetPoint(p2, x2, y2)
      if width then tex:SetWidth(width) end
      if height then tex:SetHeight(height) end
      tex:SetColorTexture(color[1], color[2], color[3], color[4])
    end

    addEdge("TOPLEFT", "TOPRIGHT", nil, 1, inset, -inset, -inset, -inset)
    addEdge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1, inset, inset, -inset, inset)
    addEdge("TOPLEFT", "BOTTOMLEFT", 1, nil, inset, -inset, inset, inset)
    addEdge("TOPRIGHT", "BOTTOMRIGHT", 1, nil, -inset, -inset, -inset, inset)
    inset = inset + ring[1]
  end
end

function Widgets.BelowWorldMap(frame)
  local worldMap = _G.WorldMapFrame
  local targetStrata = "MEDIUM"
  if worldMap and worldMap.GetFrameStrata then
    local mapStrata = worldMap:GetFrameStrata()
    for i, name in ipairs(STRATA_ORDER) do
      if name == mapStrata then
        targetStrata = STRATA_ORDER[math.max(1, i - 1)]
        break
      end
    end
  end

  frame:SetFrameStrata(targetStrata)
  windowsBelowMap[frame] = true

  if worldMap and not isWorldMapHooked and worldMap.HookScript then
    isWorldMapHooked = true
    worldMap:HookScript("OnShow", function()
      for trackedFrame in pairs(windowsBelowMap) do
        Widgets.BelowWorldMap(trackedFrame)
      end
    end)
  end
end

function Widgets.Matches(text, filter)
  return filter == "" or text:lower():find(filter, 1, true) ~= nil
end

function Widgets.Tip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function Widgets.Panel(parent, width, height, alpha, _, hidden)
  local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  panel:SetSize(width, height)
  local backdrop = {}
  for key, value in pairs(DEFAULT_BACKDROP) do backdrop[key] = value end
  panel:SetBackdrop(backdrop)
  panel:SetBackdropColor(Theme.PANEL[1], Theme.PANEL[2], Theme.PANEL[3], alpha or Theme.PANEL[4])
  Widgets.GoldFrame(panel, true)
  if hidden then panel:Hide() end
  return panel
end

function Widgets.Popup(parent, width, height, x, y)
  local popup = Widgets.Panel(parent, width, height, 0.98, 12, true)
  popup:SetBackdropColor(unpack(Theme.POPUP))
  popup:SetPoint("TOPLEFT", x, y)
  popup:SetFrameStrata("TOOLTIP")
  popup:EnableMouse(true)
  return popup
end

local function addBorder(frame, color)
  local edges = {}
  local function createEdge(p1, p2, width, height)
    local tex = frame:CreateTexture(nil, "BORDER")
    tex:SetPoint(p1)
    tex:SetPoint(p2)
    if width then tex:SetWidth(width) end
    if height then tex:SetHeight(height) end
    edges[#edges + 1] = tex
  end

  createEdge("TOPLEFT", "TOPRIGHT", nil, 1)
  createEdge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
  createEdge("TOPLEFT", "BOTTOMLEFT", 1, nil)
  createEdge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)

  function edges.SetColor(_, r, g, b)
    for _, tex in ipairs(edges) do tex:SetColorTexture(r, g, b, 1) end
  end
  edges:SetColor(color[1], color[2], color[3])
  return edges
end
Widgets.AddBorder = addBorder

function Widgets.NewButton(parent)
  local button = CreateFrame("Button", nil, parent)
  button.plate = button:CreateTexture(nil, "BACKGROUND")
  button.plate:SetAllPoints()
  button.plate:SetColorTexture(Theme.PLATE[1], Theme.PLATE[2], Theme.PLATE[3], 1)
  button.border = addBorder(button, Theme.GOLD)

  button:SetHighlightTexture(Theme.TEX.FLAT, "ADD")
  local highlight = button:GetHighlightTexture()
  if highlight then highlight:SetAlpha(0.14) end

  button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  button.label:SetPoint("CENTER", 0, 0)
  button.label:SetPoint("LEFT", 4, 0)
  button.label:SetPoint("RIGHT", -4, 0)
  button.text = ""
  button.plateColor = Theme.PLATE

  function button:SetPlate(r, g, b)
    self.plateColor = { r, g, b }
    self.plate:SetColorTexture(r, g, b, 1)
  end
  function button:SetText(text)
    self.text = text or ""
    self.label:SetText(self.text)
  end
  function button:GetText() return self.text end
  function button:GetTextWidth() return self.label:GetStringWidth() end

  local baseSetEnabled = button.SetEnabled
  function button:SetEnabled(enabled)
    baseSetEnabled(self, enabled)
    if enabled then
      self.label:SetTextColor(unpack(Theme.TEXT))
      self.border:SetColor(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3])
    else
      self.label:SetTextColor(unpack(Theme.TEXT_DISABLED))
      self.border:SetColor(Theme.GOLD_DIM[1], Theme.GOLD_DIM[2], Theme.GOLD_DIM[3])
    end
  end

  button:SetScript("OnMouseDown", function(self)
    if self:IsEnabled() then
      self.plate:SetColorTexture(Theme.PLATE_DOWN[1], Theme.PLATE_DOWN[2], Theme.PLATE_DOWN[3], 1)
    end
  end)
  button:SetScript("OnMouseUp", function(self)
    local c = self.plateColor
    self.plate:SetColorTexture(c[1], c[2], c[3], 1)
  end)
  return button
end

function Widgets.Pill(parent, text, x, y, width, height, isToggle, onClick, tooltip)
  local pill = Widgets.NewButton(parent)
  pill:SetSize(width, height)
  pill:SetPoint("TOPLEFT", x, y)
  pill:SetText(text)
  pill.checked = false

  function pill:SetChecked(checked)
    self.checked = checked and true or false
    if self.checked then
      self:SetPlate(unpack(Theme.PILL_ON))
      self.border:SetColor(Theme.GOLD_BRIGHT[1], Theme.GOLD_BRIGHT[2], Theme.GOLD_BRIGHT[3])
      self.label:SetTextColor(unpack(Theme.TEXT_ON))
    else
      self:SetPlate(Theme.PLATE[1], Theme.PLATE[2], Theme.PLATE[3])
      self.border:SetColor(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3])
      self.label:SetTextColor(unpack(Theme.TEXT))
    end
  end
  function pill:GetChecked() return self.checked end

  pill:SetScript("OnClick", function(self)
    if isToggle then self:SetChecked(not self.checked) end
    if onClick then onClick(self.checked) end
  end)
  if tooltip then Widgets.Tip(pill, tooltip) end
  return pill
end

function Widgets.Tab(parent, text, x, y, width, height, onClick, tooltip)
  local tab = Widgets.NewButton(parent)
  tab:SetSize(width, height)
  tab:SetPoint("TOPLEFT", x, y)
  tab.label:SetFontObject("GameFontNormal")
  tab:SetText(text)

  function tab:SetChecked(checked)
    self.checked = checked and true or false
    if self.checked then
      self:SetPlate(unpack(Theme.TAB_ON))
      self.border:SetColor(Theme.GOLD_BRIGHT[1], Theme.GOLD_BRIGHT[2], Theme.GOLD_BRIGHT[3])
      self.label:SetTextColor(unpack(Theme.TAB_TEXT_ON))
    else
      self:SetPlate(unpack(Theme.TAB_OFF))
      self.border:SetColor(Theme.GOLD_DIM[1], Theme.GOLD_DIM[2], Theme.GOLD_DIM[3])
      self.label:SetTextColor(unpack(Theme.TAB_TEXT_OFF))
    end
  end
  tab:SetChecked(false)
  tab:SetScript("OnClick", onClick)
  if tooltip then Widgets.Tip(tab, tooltip) end
  return tab
end

function Widgets.ActionButton(parent, text, x, y, width, height, onClick, tooltip, point, isPrimary, iconPath)
  local button = Widgets.NewButton(parent)
  button:SetSize(width, height)
  button:SetPoint(point or "TOPLEFT", x, y)
  button.label:SetFontObject("GameFontNormalSmall")
  button:SetText(text)

  local iconPad = 6 -- padding around the icon (higher = smaller icon, more breathing room)
  local captionGap = 4 -- space between the bottom of the icon and the label text
  local iconSize = (Theme.TEX.ACTION_ICON_SIZE * 2.3) - (iconPad * 2)

  button.glyph = button:CreateTexture(nil, "ARTWORK")
  button.glyph:SetSize(iconSize, iconSize)
  button.glyph:SetPoint("CENTER", 0, 0)

  button.caption = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  button.caption:SetPoint("TOP", button.glyph, "BOTTOM", 0, -captionGap)
  button.caption:SetTextColor(unpack(Theme.TEXT_MUTED))

  local baseSetText = button.SetText
  function button:SetText(text)
    baseSetText(self, text)
    if self.caption then self.caption:SetText(self.text) end
  end

  function button:SetButtonIcon(path)
    self.glyph:SetShown(path ~= nil)
    if path then self.glyph:SetTexture(path) end
    self.label:SetShown(path == nil)
    self.caption:SetShown(path ~= nil)
    self.plate:SetShown(path == nil)
    for _, edge in ipairs(self.border) do edge:SetShown(path == nil) end
    if path then
      self:SetHighlightTexture(path, "ADD")
      local highlight = self:GetHighlightTexture()
      if highlight then
        highlight:SetAlpha(0.25)
        highlight:ClearAllPoints()
        highlight:SetAllPoints(self.glyph)
      end
    end
  end

  button:SetButtonIcon(iconPath)
  button:SetPlate(unpack(isPrimary and Theme.ACTION_PRIMARY or Theme.ACTION))
  button.border:SetColor(unpack(Theme.ACTION_EDGE))
  if onClick then button:SetScript("OnClick", onClick) end
  if tooltip then Widgets.Tip(button, tooltip) end
  return button
end

function Widgets.ArrowButton(parent, direction, x, y, width, height, onClick, tooltip)
  local button = Widgets.NewButton(parent)
  button:SetSize(width, height)
  button:SetPoint("TOPLEFT", x, y)
  button:SetPlate(unpack(Theme.ARROW))

  local pathPrefix = Theme.TEX.ARROW_PREFIX .. (direction == "prev" and "PrevPage" or "NextPage") .. "-"
  button.glyph = button:CreateTexture(nil, "ARTWORK")
  button.glyph:SetSize(width + 4, width + 4)
  button.glyph:SetPoint("CENTER", 0, 0)
  button.glyph:SetTexture(pathPrefix .. "Up")

  button:SetScript("OnMouseDown", function(self)
    if self:IsEnabled() then self.glyph:SetTexture(pathPrefix .. "Down") end
  end)
  button:HookScript("OnMouseUp", function(self)
    self.glyph:SetTexture(pathPrefix .. "Up")
  end)

  local baseSetEnabled = button.SetEnabled
  function button:SetEnabled(enabled)
    baseSetEnabled(self, enabled)
    self.glyph:SetAlpha(enabled and 1 or 0.3)
    if self.glyph.SetDesaturated then self.glyph:SetDesaturated(not enabled) end
  end

  button:SetScript("OnClick", onClick)
  if tooltip then Widgets.Tip(button, tooltip) end
  return button
end

function Widgets.Button(parent, text, x, y, width, height, onClick, tooltip, point)
  local button = Widgets.NewButton(parent)
  button:SetSize(width, height)
  button:SetPoint(point or "TOPLEFT", x, y)
  button:SetText(text)
  if onClick then button:SetScript("OnClick", onClick) end
  if tooltip then Widgets.Tip(button, tooltip) end
  return button
end

Widgets.ICON_PATH = Theme.TEX.ICON_PATH

function Widgets.IconButton(parent, iconName, size, x, y, onClick, tooltip, point)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(size, size)
  button:SetPoint(point or "TOPLEFT", x, y)

  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()

  function button:SetIcon(name)
    self.icon:SetTexture(name:find("^Interface") and name or (Widgets.ICON_PATH .. name .. ".tga"))
  end
  button:SetIcon(iconName)

  button:SetHighlightTexture(Theme.TEX.FLAT, "ADD")
  local highlight = button:GetHighlightTexture()
  if highlight then highlight:SetAlpha(0.18) end
  if onClick then button:SetScript("OnClick", onClick) end
  if tooltip then Widgets.Tip(button, tooltip) end

  local baseSetEnabled = button.SetEnabled
  function button:SetEnabled(enabled)
    baseSetEnabled(self, enabled)
    if self.icon.SetDesaturated then self.icon:SetDesaturated(not enabled) end
    self.icon:SetAlpha(enabled and 1 or 0.45)
  end
  return button
end

function Widgets.Card(parent, x, y, width, height, onClick)
  local card = CreateFrame("Button", nil, parent, "BackdropTemplate")
  card:SetSize(width, height)
  card:SetPoint("TOPLEFT", x, y)
  card:SetBackdrop({
    bgFile = Theme.TEX.FLAT,
    edgeFile = Theme.TEX.ROUND_EDGE,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  card.bg = { SetColorTexture = function(_, r, g, b, a) card:SetBackdropColor(r, g, b, a or 1) end }
  card.border = { SetColor = function(_, r, g, b) card:SetBackdropBorderColor(r, g, b, 1) end }

  card:SetHighlightTexture(Theme.TEX.FLAT, "ADD")
  local highlight = card:GetHighlightTexture()
  if highlight then
    highlight:SetAlpha(0.08)
    highlight:ClearAllPoints()
    highlight:SetPoint("TOPLEFT", 4, -4)
    highlight:SetPoint("BOTTOMRIGHT", -4, 4)
  end

  card.badge = card:CreateTexture(nil, "ARTWORK")
  card.badge:SetSize(22, 22)
  card.badge:SetPoint("TOPLEFT", 10, -10)
  card.num = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.num:SetPoint("CENTER", card.badge, "CENTER", 0, 0)

  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", card.badge, "TOPRIGHT", 6, 0)
  card.title:SetPoint("RIGHT", -6, 0)
  card.title:SetJustifyH("LEFT")
  card.title:SetWordWrap(false)

  card.place = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.place:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -1)
  card.place:SetPoint("RIGHT", -6, 0)
  card.place:SetJustifyH("LEFT")
  card.place:SetWordWrap(false)
  card.place:SetTextColor(unpack(Theme.TEXT_MUTED))

  card.stat = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.stat:SetPoint("TOPLEFT", 12, -44)
  card.stat:SetPoint("RIGHT", -6, 0)
  card.stat:SetJustifyH("LEFT")
  card.stat:SetWordWrap(false)

  card.travel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.travel:SetPoint("TOPLEFT", card.stat, "BOTTOMLEFT", 0, -3)
  card.travel:SetPoint("RIGHT", -6, 0)
  card.travel:SetJustifyH("LEFT")
  card.travel:SetWordWrap(false)
  card.travel:SetTextColor(unpack(Theme.TEXT_FAINT))

  card:SetScript("OnClick", onClick)
  card.color = { 1, 0.82, 0 }

  function card:SetSelected(selected)
    self.selected = selected
    local c = self.color
    if selected then
      self.bg:SetColorTexture(c[1] * 0.2, c[2] * 0.2, c[3] * 0.2, 1)
      self.border:SetColor(c[1], c[2], c[3])
      self.badge:SetColorTexture(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 1)
    else
      self.bg:SetColorTexture(unpack(Theme.CARD))
      self.border:SetColor(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5)
      self.badge:SetColorTexture(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1)
    end
    self.num:SetTextColor(1, 1, 1)
    self.title:SetTextColor(c[1], c[2], c[3])
  end

  function card:SetAreaColor(r, g, b)
    self.color = { r, g, b }
    self:SetSelected(self.selected)
  end

  card:SetSelected(false)
  return card
end

function Widgets.CloseButton(parent, x, y, size, onClick, tooltip)
  return Widgets.IconButton(
    parent,
    "Close",
    size or 24,
    x or -6,
    y or -6,
    onClick or function() parent:Hide() end,
    tooltip or "Close",
    "TOPRIGHT"
  )
end

function Widgets.Dropdown(parent, x, y, width, options, onSelect, tooltip)
  local optionRowHeight = 20
  local dropdown = { options = options, selected = 1, rows = {} }
  dropdown.button = Widgets.Button(parent, options[1] and options[1].text or "", x, y, width, 22, function() dropdown:Toggle() end, tooltip)
  dropdown.popup = Widgets.Popup(parent, width, #options * optionRowHeight + 8, x, y - 25)

  for i, option in ipairs(options) do
    local row = CreateFrame("Button", nil, dropdown.popup)
    row:SetSize(width - 8, optionRowHeight)
    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * optionRowHeight)
    row:SetHighlightTexture(Theme.TEX.ROW_HIGHLIGHT, "ADD")

    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(unpack(Theme.SELECT))
    row.sel:Hide()

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetText(option.text)

    row:SetScript("OnClick", function()
      dropdown:SetSelected(i)
      dropdown:Close()
      onSelect(i)
    end)
    dropdown.rows[i] = row
  end

  local popupWidth = width
  for _, row in ipairs(dropdown.rows) do
    local textWidth = row.text:GetStringWidth()
    popupWidth = math.max(popupWidth, (type(textWidth) == "number" and math.ceil(textWidth) or 0) + 40)
  end
  if popupWidth > width then
    dropdown.popup:SetWidth(popupWidth)
    for _, row in ipairs(dropdown.rows) do row:SetWidth(popupWidth - 8) end
  end

  function dropdown:SetMarker(index, color, iconPath)
    local row = self.rows[index]
    if not row then return end
    row.marker = row.marker or row:CreateTexture(nil, "ARTWORK")
    row.marker:ClearAllPoints()
    if iconPath then
      row.marker:SetSize(14, 14)
      row.marker:SetTexture(iconPath)
      row.marker:SetVertexColor(1, 1, 1)
    elseif color then
      row.marker:SetSize(10, 10)
      row.marker:SetColorTexture(color[1], color[2], color[3], 1)
    end
    row.marker:SetPoint("LEFT", 6, 0)
    row.marker:SetShown(iconPath ~= nil or color ~= nil)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", 24, 0)
  end

  function dropdown:SetSelected(index)
    self.selected = index
    self.button:SetText(options[index] and options[index].text or "")
    for i, row in ipairs(self.rows) do row.sel:SetShown(i == index) end
  end

  function dropdown:Toggle()
    if self.popup:IsShown() then
      self.popup:Hide()
    else
      if self.onOpen then self.onOpen() end
      self.popup:Show()
    end
  end

  function dropdown:Close() self.popup:Hide() end
  function dropdown:IsMouseOver() return self.button:IsMouseOver() or self.popup:IsMouseOver() end

  dropdown:SetSelected(1)
  return dropdown
end

function Widgets.Check(parent, x, y, text, tooltip, onClick)
  local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  checkbox:SetSize(24, 24)
  checkbox:SetPoint("TOPLEFT", x, y)
  local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0)
  label:SetText(text)
  checkbox.label = label
  checkbox:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  if tooltip then Widgets.Tip(checkbox, tooltip) end
  return checkbox
end

function Widgets.Slider(parent, x, y, width, label, minVal, maxVal, step, getValue, setValue, formatFn, tooltip)
  local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  title:SetPoint("TOPLEFT", x, y)
  title:SetText(label)

  local valueText = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  valueText:SetPoint("TOPLEFT", x + width - 90, y)
  valueText:SetWidth(90)
  valueText:SetJustifyH("RIGHT")

  local slider = CreateFrame("Slider", nil, parent)
  slider:SetPoint("TOPLEFT", x, y - 18)
  slider:SetSize(width, 14)
  slider:SetOrientation("HORIZONTAL")
  slider:SetMinMaxValues(minVal, maxVal)
  slider:SetValueStep(step)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end

  slider.track = slider:CreateTexture(nil, "BACKGROUND")
  slider.track:SetColorTexture(unpack(Theme.SCROLL_TRACK))
  slider.track:SetPoint("LEFT", 0, 0)
  slider.track:SetPoint("RIGHT", 0, 0)
  slider.track:SetHeight(4)
  slider:SetThumbTexture(Theme.TEX.SLIDER_THUMB)

  local isQuiet = false
  slider:SetScript("OnValueChanged", function(_, value)
    if isQuiet then return end
    value = math.floor(value / step + 0.5) * step
    setValue(value)
    valueText:SetText(formatFn(value))
  end)

  function slider:Refresh()
    isQuiet = true
    local current = getValue()
    self:SetValue(current)
    valueText:SetText(formatFn(current))
    isQuiet = false
  end

  if tooltip then Widgets.Tip(slider, tooltip) end
  return slider
end

local function refreshVirtualList(list)
  local scrollOffset = list.scroll:GetVerticalScroll()
  local firstIndex = math.floor(scrollOffset / ROW_HEIGHT) + 1
  for i, row in ipairs(list.rows) do
    local dataIndex = firstIndex + i - 1
    local entry = list.data[dataIndex]
    if entry then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(dataIndex - 1) * ROW_HEIGHT)
      row.index = dataIndex
      row.data = entry
      row.sel:SetShown(list.selected ~= nil and list.selected == entry.id)
      list.render(row, entry)
      row:Show()
    else
      row:Hide()
    end
  end
end

function Widgets.List(parent, x, y, width, height, withIcon, onSelect)
  local list = { data = {}, rows = {}, selected = nil }
  local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetSize(width - 26, height)

  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(width - 26, 1)
  scroll:SetScrollChild(content)
  list.scroll, list.content = scroll, content

  for i = 1, math.ceil(height / ROW_HEIGHT) + 2 do
    local row = CreateFrame("Button", nil, content)
    row:SetSize(width - 26, ROW_HEIGHT)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(unpack(Theme.SELECT))
    row.sel:Hide()
    row:SetHighlightTexture(Theme.TEX.ROW_HIGHLIGHT, "ADD")

    if withIcon then
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
      row.icon:SetPoint("LEFT", 2, 0)
    end

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", withIcon and (ROW_HEIGHT + 4) or 6, 0)
    row.text:SetPoint("RIGHT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self) onSelect(self.data) end)
    list.rows[i] = row
  end

  scroll:HookScript("OnVerticalScroll", function() refreshVirtualList(list) end)

  function list:SetData(data)
    self.data = data
    content:SetHeight(math.max(#data * ROW_HEIGHT, 1))
    scroll:SetVerticalScroll(0)
    refreshVirtualList(self)
  end
  function list:Refresh() refreshVirtualList(self) end
  return list
end

function Widgets.SearchBox(parent, x, y, width, onChange)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width - 10, 20)
  box:SetPoint("TOPLEFT", x + 6, y)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")

  local icon = box:CreateTexture(nil, "OVERLAY")
  icon:SetSize(12, 12)
  icon:SetPoint("RIGHT", -3, -1)
  icon:SetTexture(Theme.TEX.SEARCH_ICON)
  icon:SetVertexColor(0.7, 0.7, 0.7)
  box:SetTextInsets(0, 18, 0, 0)

  local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Search...")

  box:SetScript("OnTextChanged", function(self, isUserInput)
    hint:SetShown(self:GetText() == "")
    if isUserInput then onChange(self:GetText():lower()) end
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end
