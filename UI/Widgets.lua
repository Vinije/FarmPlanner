local ADDON, FP = ...

-- Reusable widgets for the windows: a virtual scroll list, a search box, a drop-down panel, buttons and
-- tooltips. Nothing here knows about farming; the windows are built from these pieces.
local W = {}
FP.Widgets = W

W.ROW_H = 20
local ROW_H = W.ROW_H

local BACKDROP = {
  bgFile = "Interface/Tooltips/UI-Tooltip-Background",
  tile = true, tileSize = 16,
}

-- The frame style of the icons: a dark outline, a gold bevel and a light inner edge, with gold studs in the corners of
-- big windows. W.GoldFrame(frame) draws 4 px inside the frame's edge (3 px for W.GoldFrame(frame, true), thin and
-- without studs, for small panels and sections). The backdrop of the frame must have no edge of its own.
local RINGS_BIG = {
  { 1, { 0.04, 0.03, 0.01, 1 } },
  { 1, { 0.78, 0.6, 0.2, 1 } },
  { 1, { 0.58, 0.43, 0.14, 1 } },
  { 1, { 0.96, 0.82, 0.42, 0.9 } },
}
local RINGS_THIN = {
  { 1, { 0.04, 0.03, 0.01, 1 } },
  { 1, { 0.7, 0.54, 0.19, 1 } },
  { 1, { 0.2, 0.15, 0.06, 1 } },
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
  if not thin then
    for _, corner in ipairs({ { "TOPLEFT", 1, -1 }, { "TOPRIGHT", -1, -1 }, { "BOTTOMLEFT", 1, 1 }, { "BOTTOMRIGHT", -1, 1 } }) do
      local stud = frame:CreateTexture(nil, "ARTWORK")
      stud:SetSize(7, 7)
      stud:SetPoint(corner[1], corner[2], corner[3])
      stud:SetColorTexture(0.96, 0.8, 0.36, 1)
      local pit = frame:CreateTexture(nil, "OVERLAY")
      pit:SetSize(3, 3)
      pit:SetPoint("CENTER", stud, "CENTER")
      pit:SetColorTexture(0.45, 0.32, 0.08, 1)
    end
  end
end

function W.Matches(text, filter)
  return filter == "" or text:lower():find(filter, 1, true) ~= nil
end

-- Shows `text` in the game tooltip while the mouse is over the widget.
function W.Tip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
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
  p:SetBackdropColor(0.02, 0.03, 0.05, alpha or 0.7)
  W.GoldFrame(p, true)
  if hidden then p:Hide() end
  return p
end

-- A drop-down panel: drawn above everything else, hidden until opened.
function W.Popup(parent, width, height, x, y)
  local p = W.Panel(parent, width, height, 0.98, 12, true)
  p:SetBackdropColor(0.03, 0.03, 0.03, 0.98)
  p:SetPoint("TOPLEFT", x, y)
  p:SetFrameStrata("TOOLTIP")
  p:EnableMouse(true)
  return p
end

local EDGE, EDGE_DIM = { 0.62, 0.5, 0.22 }, { 0.3, 0.26, 0.15 }
local PLATE = { 0.12, 0.13, 0.17 }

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
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(0.14) end
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.text = ""
  function b:SetText(text) self.text = text or "" self.label:SetText(self.text) end
  function b:GetText() return self.text end
  function b:GetTextWidth() return self.label:GetStringWidth() end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(enabled)
    setEnabled(self, enabled)
    if enabled then
      self.label:SetTextColor(1, 1, 1)
      self.border:SetColor(EDGE[1], EDGE[2], EDGE[3])
    else
      self.label:SetTextColor(0.5, 0.5, 0.5)
      self.border:SetColor(EDGE_DIM[1], EDGE_DIM[2], EDGE_DIM[3])
    end
  end
  b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then self.plate:SetColorTexture(0.07, 0.075, 0.1, 1) end end)
  b:SetScript("OnMouseUp", function(self) self.plate:SetColorTexture(PLATE[1], PLATE[2], PLATE[3], 1) end)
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

W.ICON_PATH = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\"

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
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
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

-- A result card: the destination icon, a title and a second line. card:SetSelected(true/false) frames it in gold.
function W.Card(parent, x, y, width, height, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(0.1, 0.11, 0.14, 1)
  b.edge = b:CreateTexture(nil, "BORDER")
  b.edge:SetPoint("TOPLEFT")
  b.edge:SetPoint("BOTTOMLEFT")
  b.edge:SetWidth(3)
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(0.08) end
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(height - 2, height - 2)
  b.icon:SetPoint("LEFT", 6, 0)
  b.icon:SetTexture(W.ICON_PATH .. "Destination.tga")
  b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 5, -2)
  b.title:SetPoint("RIGHT", -4, 0)
  b.title:SetJustifyH("LEFT")
  b.title:SetWordWrap(false)
  b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.sub:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 5, 2)
  b.sub:SetPoint("RIGHT", -4, 0)
  b.sub:SetJustifyH("LEFT")
  b.sub:SetWordWrap(false)
  b:SetScript("OnClick", onClick)
  function b:SetSelected(selected)
    self.selected = selected
    if selected then
      self.bg:SetColorTexture(0.2, 0.17, 0.08, 1)
      self.edge:SetColorTexture(1, 0.82, 0, 1)
    else
      self.bg:SetColorTexture(0.1, 0.11, 0.14, 1)
      self.edge:SetColorTexture(0.3, 0.26, 0.15, 1)
    end
  end
  b:SetSelected(false)
  return b
end

-- The close icon in the top-right corner of a window. By default it hides the parent.
function W.CloseButton(parent, x, y, size, onClick, tooltip)
  return W.IconButton(parent, "Close", size or 24, x or -6, y or -6,
    onClick or function() parent:Hide() end, tooltip or "Close", "TOPRIGHT")
end

-- A page tab for the header. The active tab grows `rise` pixels upwards (its bottom edge stays on the line under the
-- header, so it never crosses a separator), takes the page colour and a gold top edge; inactive tabs are darker.
-- tab:SetActive(true/false).
function W.Tab(parent, text, x, y, width, height, onClick, pageColor, accent, rise, icon)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, height)
  b:SetPoint("TOPLEFT", x, y)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.accent = b:CreateTexture(nil, "BORDER")
  b.accent:SetPoint("TOPLEFT")
  b.accent:SetPoint("TOPRIGHT")
  b.accent:SetHeight(2)
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(0.07) end
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.label:SetText(text)
  if icon then
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(height - 2, height - 2)
    b.icon:SetTexture(W.ICON_PATH .. icon .. ".tga")
    b.icon:SetPoint("LEFT", 8, -1)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 5, 0)
  else
    b.label:SetPoint("CENTER", 0, -1)
  end
  b:SetScript("OnClick", onClick)
  function b:SetActive(active)
    self.active = active
    if active then
      self.bg:SetColorTexture(pageColor[1], pageColor[2], pageColor[3], 1)
      self.accent:SetColorTexture(accent[1], accent[2], accent[3], 1)
      self.label:SetTextColor(1, 0.82, 0)
      if self.icon then self.icon:SetDesaturated(false) self.icon:SetAlpha(1) end
      self:SetHeight(height + (rise or 0))
      self:ClearAllPoints()
      self:SetPoint("TOPLEFT", x, y + (rise or 0))
    else
      self.bg:SetColorTexture(0.03, 0.031, 0.04, 1)
      self.accent:SetColorTexture(0.25, 0.21, 0.12, 1)
      self.label:SetTextColor(0.62, 0.58, 0.5)
      if self.icon then self.icon:SetDesaturated(true) self.icon:SetAlpha(0.7) end
      self:SetHeight(height)
      self:ClearAllPoints()
      self:SetPoint("TOPLEFT", x, y)
    end
  end
  b:SetActive(false)
  return b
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
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.2, 0.6, 1, 0.35)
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
  s.track:SetColorTexture(0.35, 0.35, 0.35, 0.9)
  s.track:SetPoint("LEFT", 0, 0)
  s.track:SetPoint("RIGHT", 0, 0)
  s.track:SetHeight(4)
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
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
    row.sel:SetColorTexture(0.2, 0.6, 1, 0.35)
    row.sel:Hide()
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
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
