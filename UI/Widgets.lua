local ADDON, FP = ...

-- Reusable widgets for the windows: a virtual scroll list, a search box, a drop-down panel, buttons and
-- tooltips. Nothing here knows about farming; the windows are built from these pieces.
local W = {}
FP.Widgets = W

W.ROW_H = 20
local ROW_H = W.ROW_H

local BACKDROP = {
  bgFile = FP.Theme.TEX.PANEL_BG,
  tile = true, tileSize = 16,
}

-- The frame style of the icons: a dark outline, a gold bevel and a light inner edge, with gold studs in the corners of
-- big windows. W.GoldFrame(frame) draws 4 px inside the frame's edge (3 px for W.GoldFrame(frame, true), thin and
-- without studs, for small panels and sections). The backdrop of the frame must have no edge of its own.
local T = FP.Theme

local RINGS_BIG = {
  { 1, T.BEZEL_OUTER },
  { 1, T.BEZEL },
  { 1, T.BEZEL_INNER },
}
local RINGS_THIN = {
  { 1, T.DIVIDER },
  { 1, T.DIVIDER_OUTER },
}

function W.GoldFrame(frame, thin)
  local inset = 0
  for _, ring in ipairs(thin and RINGS_THIN or RINGS_BIG) do
    local c = ring[2]
    local function line(p1, p2, w, h, x1, y1, x2, y2)
      local t = frame:CreateTexture(nil, "BORDER")
      t:SetPoint(p1, x1, y1)
      t:SetPoint(p2, x2, y2)
      if w then t:SetWidth(w) end
      if h then t:SetHeight(h) end
      t:SetColorTexture(c[1], c[2], c[3], c[4])
    end
    local i = inset
    line("TOPLEFT", "TOPRIGHT", nil, 1, i, -i, -i, -i)
    line("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1, i, i, -i, i)
    line("TOPLEFT", "BOTTOMLEFT", 1, nil, i, -i, i, i)
    line("TOPRIGHT", "BOTTOMRIGHT", 1, nil, -i, -i, -i, i)
    inset = inset + ring[1]
  end
end

-- Keeps a window under the world map: the map's own layer (it differs between clients) decides, ours is the one below.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local hooked
local below = {}   -- the windows kept under the map

function W.BelowWorldMap(frame)
  local map = _G.WorldMapFrame
  local strata = "MEDIUM"
  if map and map.GetFrameStrata then
    local ms = map:GetFrameStrata()
    for i, name in ipairs(STRATA) do
      if name == ms then strata = STRATA[math.max(1, i - 1)] end
    end
  end
  frame:SetFrameStrata(strata)
  below[frame] = true
  -- the map may be created later; follow it when it opens
  if map and not hooked and map.HookScript then
    hooked = true
    map:HookScript("OnShow", function()
      for f in pairs(below) do W.BelowWorldMap(f) end
    end)
  end
end

function W.Matches(text, filter)
  return filter == "" or text:lower():find(filter, 1, true) ~= nil
end

-- Shows `text` in the game tooltip while the mouse is over the widget.
function W.Tip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A framed panel (dark background and border); returns the frame, hidden when `hidden` is true.
function W.Panel(parent, width, height, alpha, edgeSize, hidden)
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetSize(width, height)
  local backdrop = {}
  for k, v in pairs(BACKDROP) do backdrop[k] = v end
  p:SetBackdrop(backdrop)
  p:SetBackdropColor(T.PANEL[1], T.PANEL[2], T.PANEL[3], alpha or T.PANEL[4])
  W.GoldFrame(p, true)
  if hidden then p:Hide() end
  return p
end

-- A drop-down panel: drawn above everything else, hidden until opened.
function W.Popup(parent, width, height, x, y)
  local p = W.Panel(parent, width, height, 0.98, 12, true)
  p:SetBackdropColor(unpack(T.POPUP))
  p:SetPoint("TOPLEFT", x, y)
  p:SetFrameStrata("TOOLTIP")
  p:EnableMouse(true)
  return p
end

local EDGE, EDGE_DIM = T.GOLD, T.GOLD_DIM
local PLATE = T.PLATE

-- A 1px border drawn with four textures; border:SetColor(r, g, b).
local function addBorder(frame, color)
  local e = {}
  local function edge(p1, p2, w, h)
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetPoint(p1)
    t:SetPoint(p2)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    e[#e + 1] = t
  end
  edge("TOPLEFT", "TOPRIGHT", nil, 1)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
  edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
  edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
  function e.SetColor(_, r, g, b)
    for _, t in ipairs(e) do t:SetColorTexture(r, g, b, 1) end
  end
  e:SetColor(color[1], color[2], color[3])
  return e
end
W.AddBorder = addBorder

-- An empty text button: dark plate, gold border, lighter on hover, greyed when disabled. Use :SetText, :SetSize,
-- :SetPoint and :SetScript("OnClick") like on any button.
function W.NewButton(parent)
  local b = CreateFrame("Button", nil, parent)
  b.plate = b:CreateTexture(nil, "BACKGROUND")
  b.plate:SetAllPoints()
  b.plate:SetColorTexture(PLATE[1], PLATE[2], PLATE[3], 1)
  b.border = addBorder(b, EDGE)
  b:SetHighlightTexture(FP.Theme.TEX.FLAT, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(0.14) end
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.text = ""
  b.plateColor = PLATE
  function b:SetPlate(r, g, bl) self.plateColor = { r, g, bl } self.plate:SetColorTexture(r, g, bl, 1) end
  function b:SetText(text) self.text = text or "" self.label:SetText(self.text) end
  function b:GetText() return self.text end
  function b:GetTextWidth() return self.label:GetStringWidth() end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(enabled)
    setEnabled(self, enabled)
    if enabled then
      self.label:SetTextColor(unpack(T.TEXT))
      self.border:SetColor(EDGE[1], EDGE[2], EDGE[3])
    else
      self.label:SetTextColor(unpack(T.TEXT_DISABLED))
      self.border:SetColor(EDGE_DIM[1], EDGE_DIM[2], EDGE_DIM[3])
    end
  end
  b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then self.plate:SetColorTexture(T.PLATE_DOWN[1], T.PLATE_DOWN[2], T.PLATE_DOWN[3], 1) end end)
  b:SetScript("OnMouseUp", function(self)
    local c = self.plateColor
    self.plate:SetColorTexture(c[1], c[2], c[3], 1)
  end)
  return b
end

local GOLD_EDGE = T.GOLD_BRIGHT

-- A rounded-look filter chip. With toggle, a click flips it and onClick(checked) is called; pill:SetChecked(on) lights
-- it up in gold without calling onClick.
function W.Pill(parent, text, x, y, width, height, toggle, onClick, tooltip)
  local b = W.NewButton(parent)
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  b:SetText(text)
  b.checked = false
  function b:SetChecked(on)
    self.checked = on and true or false
    if self.checked then
      self:SetPlate(unpack(T.PILL_ON))
      self.border:SetColor(GOLD_EDGE[1], GOLD_EDGE[2], GOLD_EDGE[3])
      self.label:SetTextColor(unpack(T.TEXT_ON))
    else
      self:SetPlate(PLATE[1], PLATE[2], PLATE[3])
      self.border:SetColor(EDGE[1], EDGE[2], EDGE[3])
      self.label:SetTextColor(unpack(T.TEXT))
    end
  end
  function b:GetChecked() return self.checked end
  b:SetScript("OnClick", function(self)
    if toggle then self:SetChecked(not self.checked) end
    if onClick then onClick(self.checked) end
  end)
  if tooltip then W.Tip(b, tooltip) end
  return b
end

-- A tab of the strip in the header: the chosen one is filled in gold. tab:SetChecked(on) changes it.
function W.Tab(parent, text, x, y, width, height, onClick, tooltip)
  local b = W.NewButton(parent)
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  b.label:SetFontObject("GameFontNormal")
  b:SetText(text)
  function b:SetChecked(on)
    self.checked = on and true or false
    if self.checked then
      self:SetPlate(unpack(T.TAB_ON))
      self.border:SetColor(GOLD_EDGE[1], GOLD_EDGE[2], GOLD_EDGE[3])
      self.label:SetTextColor(unpack(T.TAB_TEXT_ON))
    else
      self:SetPlate(unpack(T.TAB_OFF))
      self.border:SetColor(EDGE_DIM[1], EDGE_DIM[2], EDGE_DIM[3])
      self.label:SetTextColor(unpack(T.TAB_TEXT_OFF))
    end
  end
  b:SetChecked(false)
  b:SetScript("OnClick", onClick)
  if tooltip then W.Tip(b, tooltip) end
  return b
end

-- A text button with a gold plate for the actions at the bottom of the details; primary ones are brighter.
function W.ActionButton(parent, text, x, y, width, height, onClick, tooltip, point, primary, icon)
  local b = W.NewButton(parent)
  b:SetSize(width, height)
  b:SetPoint(point or "TOPLEFT", x, y)
  b.label:SetFontObject("GameFontNormalSmall")
  b:SetText(text)
  -- an optional icon (a texture path); with one the button shows only the icon (the text stays for tests)
  local size = T.TEX.ACTION_ICON_SIZE
  b.glyph = b:CreateTexture(nil, "ARTWORK")
  b.glyph:SetSize(size*2.3, size*2.3)
  b.glyph:SetPoint("CENTER", 0, 0)
  function b:SetButtonIcon(path)
    self.glyph:SetShown(path ~= nil)
    if path then self.glyph:SetTexture(path) end
    self.label:SetShown(path == nil)
    -- the icon art has its own frame, so drop the plate, border and rectangular highlight behind it
    self.plate:SetShown(path == nil)
    for _, t in ipairs(self.border) do t:SetShown(path == nil) end
    if path then
      self:SetHighlightTexture(path, "ADD")
      local hl = self:GetHighlightTexture()
      if hl then
        hl:SetAlpha(0.25)
        hl:ClearAllPoints()
        hl:SetAllPoints(self.glyph)
      end
    end
  end
  b:SetButtonIcon(icon)
  if primary then b:SetPlate(unpack(T.ACTION_PRIMARY)) else b:SetPlate(unpack(T.ACTION)) end
  b.border:SetColor(unpack(T.ACTION_EDGE))
  if onClick then b:SetScript("OnClick", onClick) end
  if tooltip then W.Tip(b, tooltip) end
  return b
end

-- A tall button with an arrow (direction "prev" or "next") to page through the destination cards.
function W.ArrowButton(parent, direction, x, y, width, height, onClick, tooltip)
  local b = W.NewButton(parent)
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  b:SetPlate(unpack(T.ARROW))
  local path = T.TEX.ARROW_PREFIX .. (direction == "prev" and "PrevPage" or "NextPage") .. "-"
  b.glyph = b:CreateTexture(nil, "ARTWORK")
  b.glyph:SetSize(width + 4, width + 4)
  b.glyph:SetPoint("CENTER", 0, 0)
  b.glyph:SetTexture(path .. "Up")
  b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then self.glyph:SetTexture(path .. "Down") end end)
  b:HookScript("OnMouseUp", function(self) self.glyph:SetTexture(path .. "Up") end)
  local setEnabled = b.SetEnabled
  function b:SetEnabled(enabled)
    setEnabled(self, enabled)
    self.glyph:SetAlpha(enabled and 1 or 0.3)
    if self.glyph.SetDesaturated then self.glyph:SetDesaturated(not enabled) end
  end
  b:SetScript("OnClick", onClick)
  if tooltip then W.Tip(b, tooltip) end
  return b
end

-- A standard button. point defaults to TOPLEFT.
function W.Button(parent, text, x, y, width, height, onClick, tooltip, point)
  local b = W.NewButton(parent)
  b:SetSize(width, height)
  b:SetPoint(point or "TOPLEFT", x, y)
  b:SetText(text)
  if onClick then b:SetScript("OnClick", onClick) end
  if tooltip then W.Tip(b, tooltip) end
  return b
end

W.ICON_PATH = T.TEX.ICON_PATH

-- A button that is only an icon (Media/Icons/<name>.tga) on a bordered plate; the text is shown as a tooltip on
-- hover. Disabled buttons are greyed out. b:SetIcon(name) changes the picture. Position: point (default TOPLEFT) at x, y.
function W.IconButton(parent, icon, size, x, y, onClick, tooltip, point)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b:SetPoint(point or "TOPLEFT", x, y)
  -- the icons carry their own plate and frame, so the picture fills the whole button
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  function b:SetIcon(name) self.icon:SetTexture(name:find("^Interface") and name or (W.ICON_PATH .. name .. ".tga")) end
  b:SetIcon(icon)
  b:SetHighlightTexture(T.TEX.FLAT, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(0.18) end
  if onClick then b:SetScript("OnClick", onClick) end
  if tooltip then W.Tip(b, tooltip) end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(enabled)
    setEnabled(self, enabled)
    if self.icon.SetDesaturated then self.icon:SetDesaturated(not enabled) end
    self.icon:SetAlpha(enabled and 1 or 0.45)
  end
  return b
end

-- A destination card: a numbered badge, the place, the zone, what it yields and the way there. The border and the title
-- follow the area colour on the map. card:SetSelected(true/false) lights it up.
function W.Card(parent, x, y, width, height, onClick)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  -- rounded corners come from the tooltip border; bg and border keep the colour calls of plain textures
  b:SetBackdrop({
    bgFile = T.TEX.FLAT, edgeFile = T.TEX.ROUND_EDGE,
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  b.bg = { SetColorTexture = function(_, r, g, bl, a) b:SetBackdropColor(r, g, bl, a or 1) end }
  b.border = { SetColor = function(_, r, g, bl) b:SetBackdropBorderColor(r, g, bl, 1) end }
  b:SetHighlightTexture(T.TEX.FLAT, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then
    hl:SetAlpha(0.08)
    hl:ClearAllPoints()
    hl:SetPoint("TOPLEFT", 4, -4)
    hl:SetPoint("BOTTOMRIGHT", -4, 4)
  end
  -- the number of the result, as on the map markers
  b.badge = b:CreateTexture(nil, "ARTWORK")
  b.badge:SetSize(22, 22)
  b.badge:SetPoint("TOPLEFT", 10, -10)
  b.num = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.num:SetPoint("CENTER", b.badge, "CENTER", 0, 0)
  b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b.badge, "TOPRIGHT", 6, 0)
  b.title:SetPoint("RIGHT", -6, 0)
  b.title:SetJustifyH("LEFT")
  b.title:SetWordWrap(false)
  b.place = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.place:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -1)
  b.place:SetPoint("RIGHT", -6, 0)
  b.place:SetJustifyH("LEFT")
  b.place:SetWordWrap(false)
  b.place:SetTextColor(unpack(T.TEXT_MUTED))
  b.stat = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.stat:SetPoint("TOPLEFT", 12, -44)
  b.stat:SetPoint("RIGHT", -6, 0)
  b.stat:SetJustifyH("LEFT")
  b.stat:SetWordWrap(false)
  b.travel = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.travel:SetPoint("TOPLEFT", b.stat, "BOTTOMLEFT", 0, -3)
  b.travel:SetPoint("RIGHT", -6, 0)
  b.travel:SetJustifyH("LEFT")
  b.travel:SetWordWrap(false)
  b.travel:SetTextColor(unpack(T.TEXT_FAINT))
  b:SetScript("OnClick", onClick)
  -- the colours follow the area colour on the map; gold until one is set
  b.color = { 1, 0.82, 0 }
  function b:SetSelected(selected)
    self.selected = selected
    local c = self.color
    if selected then
      self.bg:SetColorTexture(c[1] * 0.2, c[2] * 0.2, c[3] * 0.2, 1)
      self.border:SetColor(c[1], c[2], c[3])
      self.badge:SetColorTexture(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 1)
    else
      self.bg:SetColorTexture(unpack(T.CARD))
      self.border:SetColor(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5)
      self.badge:SetColorTexture(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 1)
    end
    self.num:SetTextColor(c[1], c[2], c[3])
    self.title:SetTextColor(c[1], c[2], c[3])
  end
  function b:SetAreaColor(r, g, bl)
    self.color = { r, g, bl }
    self:SetSelected(self.selected)
  end
  b:SetSelected(false)
  return b
end

-- The close icon in the top-right corner of a window. By default it hides the parent.
function W.CloseButton(parent, x, y, size, onClick, tooltip)
  return W.IconButton(parent, "Close", size or 24, x or -6, y or -6,
    onClick or function() parent:Hide() end, tooltip or "Close", "TOPRIGHT")
end

-- A drop-down list of choices: a button showing the current choice that opens a small list. options is
-- { { text = "..." }, ... }; onSelect(index) is called when one is picked. d:SetSelected(index) changes the shown
-- choice without calling onSelect; d.onOpen (optional) runs when the list opens; d:Close() closes the list; d:IsMouseOver() is true over the button or list.
function W.Dropdown(parent, x, y, width, options, onSelect, tooltip)
  local ROW = 20
  local d = { options = options, selected = 1 }
  d.button = W.Button(parent, options[1] and options[1].text or "", x, y, width, 22, function() d:Toggle() end, tooltip)
  d.popup = W.Popup(parent, width, #options * ROW + 8, x, y - 25)
  d.rows = {}
  for i, opt in ipairs(options) do
    local row = CreateFrame("Button", nil, d.popup)
    row:SetSize(width - 8, ROW)
    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW)
    row:SetHighlightTexture(T.TEX.ROW_HIGHLIGHT, "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(unpack(T.SELECT))
    row.sel:Hide()
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetText(opt.text)
    row:SetScript("OnClick", function()
      d:SetSelected(i)
      d:Close()
      onSelect(i)
    end)
    d.rows[i] = row
  end
  -- the pop-up grows to fit the longest option (room for the marker included)
  local popupW = width
  for _, row in ipairs(d.rows) do
    local tw = row.text:GetStringWidth()
    popupW = math.max(popupW, (type(tw) == "number" and math.ceil(tw) or 0) + 24 + 16)
  end
  if popupW > width then
    d.popup:SetWidth(popupW)
    for _, row in ipairs(d.rows) do row:SetWidth(popupW - 8) end
  end
  -- a small marker in front of an option: a colour square (color = {r,g,b}) or an icon (a texture path)
  function d:SetMarker(i, color, icon)
    local row = self.rows[i]
    if not row then return end
    row.marker = row.marker or row:CreateTexture(nil, "ARTWORK")
    row.marker:ClearAllPoints()
    if icon then
      row.marker:SetSize(14, 14)
      row.marker:SetTexture(icon)
      row.marker:SetVertexColor(1, 1, 1)
    elseif color then
      row.marker:SetSize(10, 10)
      row.marker:SetColorTexture(color[1], color[2], color[3], 1)
    end
    row.marker:SetPoint("LEFT", 6, 0)
    row.marker:SetShown(icon ~= nil or color ~= nil)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", 24, 0)
  end
  function d:SetSelected(i)
    self.selected = i
    self.button:SetText(options[i] and options[i].text or "")
    for k, row in ipairs(self.rows) do row.sel:SetShown(k == i) end
  end
  function d:Toggle()
    if self.popup:IsShown() then
      self.popup:Hide()
    else
      if self.onOpen then self.onOpen() end
      self.popup:Show()
    end
  end
  function d:Close() self.popup:Hide() end
  function d:IsMouseOver() return self.button:IsMouseOver() or self.popup:IsMouseOver() end
  d:SetSelected(1)
  return d
end

-- A check box with its label to the right; onClick receives the new checked state.
function W.Check(parent, x, y, text, tooltip, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", x, y)
  local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  label:SetText(text)
  cb.label = label
  cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  if tooltip then W.Tip(cb, tooltip) end
  return cb
end

-- A horizontal slider with a label above it and the current value shown at the right. get() returns the value,
-- set(value) stores it, fmt(value) writes it. Call slider:Refresh() to show a changed value. Built without a
-- client template so it works on any client version.
function W.Slider(parent, x, y, width, label, min, max, step, get, set, fmt, tooltip)
  local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  title:SetPoint("TOPLEFT", x, y)
  title:SetText(label)
  local valueText = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  valueText:SetPoint("TOPLEFT", x + width - 90, y)
  valueText:SetWidth(90)
  valueText:SetJustifyH("RIGHT")

  local s = CreateFrame("Slider", nil, parent)
  s:SetPoint("TOPLEFT", x, y - 18)
  s:SetSize(width, 14)
  s:SetOrientation("HORIZONTAL")
  s:SetMinMaxValues(min, max)
  s:SetValueStep(step)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetColorTexture(unpack(T.SCROLL_TRACK))
  s.track:SetPoint("LEFT", 0, 0)
  s.track:SetPoint("RIGHT", 0, 0)
  s.track:SetHeight(4)
  s:SetThumbTexture(T.TEX.SLIDER_THUMB)
  local quiet = false
  s:SetScript("OnValueChanged", function(_, value)
    if quiet then return end
    value = math.floor(value / step + 0.5) * step
    set(value)
    valueText:SetText(fmt(value))
  end)
  function s:Refresh()
    quiet = true
    local v = get()
    self:SetValue(v)
    valueText:SetText(fmt(v))
    quiet = false
  end
  if tooltip then W.Tip(s, tooltip) end
  return s
end

-- ---------------------------------------------------------------------------
-- Virtual list: only visible rows exist, so thousands of items stay cheap.
-- ---------------------------------------------------------------------------
local function refreshList(list)
  local offset = list.scroll:GetVerticalScroll()
  local first = math.floor(offset / ROW_H) + 1
  for i, row in ipairs(list.rows) do
    local idx = first + i - 1
    local d = list.data[idx]
    if d then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(idx - 1) * ROW_H)
      row.index = idx
      row.data = d
      row.sel:SetShown(list.selected ~= nil and list.selected == d.id)
      list.render(row, d)
      row:Show()
    else
      row:Hide()
    end
  end
end

-- list:SetData(rows), list:Refresh(); set list.render = function(row, data) and list.selected = id.
function W.List(parent, x, y, width, height, withIcon, onSelect)
  local list = { data = {}, rows = {}, selected = nil }
  local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetSize(width - 26, height)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(width - 26, 1)
  scroll:SetScrollChild(content)
  list.scroll, list.content = scroll, content

  for i = 1, math.ceil(height / ROW_H) + 2 do
    local row = CreateFrame("Button", nil, content)
    row:SetSize(width - 26, ROW_H)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(unpack(T.SELECT))
    row.sel:Hide()
    row:SetHighlightTexture(T.TEX.ROW_HIGHLIGHT, "ADD")
    if withIcon then
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(ROW_H - 2, ROW_H - 2)
      row.icon:SetPoint("LEFT", 2, 0)
    end
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", withIcon and ROW_H + 4 or 6, 0)
    row.text:SetPoint("RIGHT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self) onSelect(self.data) end)
    list.rows[i] = row
  end

  scroll:HookScript("OnVerticalScroll", function() refreshList(list) end)

  function list:SetData(data)
    self.data = data
    content:SetHeight(math.max(#data * ROW_H, 1))
    scroll:SetVerticalScroll(0)
    refreshList(self)
  end
  function list:Refresh() refreshList(self) end
  return list
end

-- A search box with a "Search..." hint; onChange(lowercaseText) is called when the player types.
function W.SearchBox(parent, x, y, width, onChange)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width - 10, 20)
  box:SetPoint("TOPLEFT", x + 6, y)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  local icon = box:CreateTexture(nil, "OVERLAY")
  icon:SetSize(12, 12)
  icon:SetPoint("RIGHT", -3, -1)
  icon:SetTexture(FP.Theme.TEX.SEARCH_ICON)
  icon:SetVertexColor(0.7, 0.7, 0.7)
  box:SetTextInsets(0, 18, 0, 0)
  local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Search...")
  -- only what the player types counts: programmatic SetText calls (restoring the last item or zone) must not
  -- open the drop-down, even when the client delivers the event a moment later
  box:SetScript("OnTextChanged", function(self, userInput)
    hint:SetShown(self:GetText() == "")
    if userInput then onChange(self:GetText():lower()) end
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end
