local ADDON, FP = ...

-- Reusable widgets for the windows: a virtual scroll list, a search box, a drop-down panel, buttons and
-- tooltips. Nothing here knows about farming; the windows are built from these pieces.
local W = {}
FP.Widgets = W

W.ROW_H = 20
local ROW_H = W.ROW_H

local BACKDROP = {
  bgFile = "Interface/Tooltips/UI-Tooltip-Background",
  edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
  tile = true, tileSize = 16,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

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
  backdrop.edgeSize = edgeSize or 12
  p:SetBackdrop(backdrop)
  p:SetBackdropColor(0, 0, 0, alpha or 0.7)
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

-- A standard red button. point defaults to TOPLEFT.
function W.Button(parent, text, x, y, width, height, onClick, tooltip, point)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, height)
  b:SetPoint(point or "TOPLEFT", x, y)
  b:SetText(text)
  if onClick then b:SetScript("OnClick", onClick) end
  if tooltip then W.Tip(b, tooltip) end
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
