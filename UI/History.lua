local ADDON, FP = ...

-- A window listing the saved farming sessions: when, what, where, how long and what it gave
-- (target drops, xp and gold, each with its per-hour rate), newest first, with totals.
local H = {}
FP.History = H

local ROW_H = 32
local COLS = {
  { key = "date", title = "When", width = 96 },
  { key = "item", title = "Item", width = 140 },
  { key = "zone", title = "Zone", width = 110 },
  { key = "time", title = "Time", width = 52 },
  { key = "drops", title = "Drops", width = 84 },
  { key = "xp", title = "XP", width = 94 },
  { key = "gold", title = "Gold (loot + items)", width = 112 },
}
local DELETE_W = 24
local frame
local selected   -- the session table that is selected

local function sessions()
  return FP.DB.Get().sessions
end

local function perHour(total, secs)
  if not secs or secs <= 0 then return 0 end
  return total * 3600 / secs
end

local function num(n)
  n = math.floor((n or 0) + 0.5)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

local function grey(s) return "|cff9d9d9d" .. s .. "|r" end

local function setCell(row, key, text)
  row.cells[key]:SetText(text)
end

local function fillRow(row, s)
  local S = FP.Session
  local gold = (s.money or 0) + (s.itemValue or 0)
  setCell(row, "date", s.at and s.at > 0 and date("%Y-%m-%d\n%H:%M", s.at) or "?")
  setCell(row, "item", s.itemName or "?")
  setCell(row, "zone", FP.Data.ZoneName(s.mapId) or "?")
  setCell(row, "time", S.FormatTime(s.secs))
  setCell(row, "drops", string.format("%s\n%s", num(s.target), grey(string.format("%.1f/h", perHour(s.target or 0, s.secs)))))
  setCell(row, "xp", string.format("%s\n%s", num(s.xp), grey(num(perHour(s.xp or 0, s.secs)) .. "/h")))
  setCell(row, "gold", string.format("%s\n%s", S.FormatMoney(gold), S.FormatMoney(perHour(gold, s.secs)) .. grey(" /h")))
end

local function build()
  local f = CreateFrame("Frame", "FarmPlannerHistoryFrame", UIParent, "BackdropTemplate")
  frame = f
  f:SetSize(760, 470)
  f:SetPoint("CENTER", 40, 0)
  FP.Widgets.BelowWorldMap(f)
  f:SetFrameLevel(400)
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    tile = true, tileSize = 16,
  })
  f:SetBackdropColor(0.045, 0.047, 0.058, 0.98)
  FP.Widgets.GoldFrame(f)
  f:Hide()
  table.insert(UISpecialFrames, "FarmPlannerHistoryFrame")

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("Farming sessions")
  FP.Widgets.CloseButton(f, -8, -8, 24)

  local x = 14
  for _, c in ipairs(COLS) do
    local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h:SetPoint("TOPLEFT", x, -44)
    h:SetText(c.title)
    x = x + c.width
  end

  local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -62)
  scroll:SetSize(712, 310)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(712, 1)
  scroll:SetScrollChild(content)
  f.content, f.rows = content, {}

  f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.empty:SetPoint("CENTER", 0, 20)
  f.empty:SetText("No sessions yet. Navigate to a farming area; the session is saved when you stop it.")

  f.showButton = FP.Widgets.NewButton(f)
  f.showButton:SetSize(150, 22)
  f.showButton:SetPoint("BOTTOMLEFT", 14, 40)
  f.showButton:SetText("Show in main view")
  f.showButton:SetScript("OnClick", function()
    if selected then FP.UI.ShowSession(selected) end
  end)
  f.navButton = FP.Widgets.NewButton(f)
  f.navButton:SetSize(150, 22)
  f.navButton:SetPoint("LEFT", f.showButton, "RIGHT", 6, 0)
  f.navButton:SetText("Navigate there")
  f.navButton:SetScript("OnClick", function()
    if selected then FP.UI.NavigateSession(selected) end
  end)
  f.navButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Sessions recorded before this feature have no saved position and can only be shown by zone.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  f.navButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("LEFT", f.navButton, "RIGHT", 10, 0)
  f.hint:SetText("Click a session to see where it happened.")

  f.totals = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.totals:SetPoint("BOTTOMLEFT", 16, 16)
  f.totals:SetWidth(720)
  f.totals:SetJustifyH("LEFT")
end

-- Removes a saved session after a confirmation (without one when the client has no popups, as in the tests).
function H.Delete(s)
  local function remove()
    local list = sessions()
    for i = #list, 1, -1 do
      if list[i] == s then table.remove(list, i) end
    end
    if selected == s then selected = nil end
    H.Refresh()
  end
  if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then return remove() end
  _G.StaticPopupDialogs["FARMPLANNER_DELETE_SESSION"] = {
    text = "Delete this farming session?\n\n%s",
    button1 = YES or "Yes", button2 = NO or "No",
    OnAccept = remove,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local when = s.at and s.at > 0 and date("%Y-%m-%d %H:%M", s.at) or "?"
  _G.StaticPopup_Show("FARMPLANNER_DELETE_SESSION", string.format("%s, %s", s.itemName or "?", when))
end

local function getRow(i)
  local row = frame.rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, frame.content)
  row:SetSize(712, ROW_H)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  row.sel:SetAllPoints()
  row.sel:SetColorTexture(0.2, 0.6, 1, 0.35)
  row.sel:Hide()
  row:SetScript("OnClick", function(self)
    selected = self.session
    H.RefreshSelection()
    FP.UI.ShowSession(self.session)
  end)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
  row.cells = {}
  local x = 4
  for _, c in ipairs(COLS) do
    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, -3)
    fs:SetSize(c.width - 6, ROW_H - 4)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    row.cells[c.key] = fs
    x = x + c.width
  end
  frame.rows[i] = row
  row.delete = FP.Widgets.IconButton(row, "Trash", 22, -2, 0, function() H.Delete(row.session) end,
    "Delete this session", "RIGHT")
  return row
end

function H.RefreshSelection()
  if not frame then return end
  for _, row in ipairs(frame.rows) do
    row.sel:SetShown(row.session ~= nil and row.session == selected and row:IsShown())
  end
  frame.navButton:SetEnabled(selected ~= nil and selected.area ~= nil)
  frame.showButton:SetEnabled(selected ~= nil)
end

function H.Refresh()
  if not frame then return end
  local list = sessions()
  local S = FP.Session
  local secs, drops, xp, gold = 0, 0, 0, 0
  local n = #list
  for i = 1, n do
    local s = list[n - i + 1]
    local row = getRow(i)
    fillRow(row, s)
    row.session = s
    row:Show()
    secs = secs + (s.secs or 0)
    drops = drops + (s.target or 0)
    xp = xp + (s.xp or 0)
    gold = gold + (s.money or 0) + (s.itemValue or 0)
  end
  for i = n + 1, #frame.rows do frame.rows[i]:Hide() end
  frame.content:SetHeight(math.max(n * ROW_H, 1))
  frame.empty:SetShown(n == 0)
  local found = false
  for i = 1, n do if list[i] == selected then found = true end end
  if not found then selected = nil end
  H.RefreshSelection()
  if n == 0 then
    frame.totals:SetText("")
  else
    frame.totals:SetText(string.format("%d sessions, %s played: %s drops, %s xp, %s  (%s gold per hour)",
      n, S.FormatTime(secs), num(drops), num(xp), S.FormatMoney(gold), S.FormatMoney(perHour(gold, secs))))
  end
end

function H.Toggle()
  if not frame then build() end
  FP.Widgets.BelowWorldMap(frame)
  if frame:IsShown() then
    frame:Hide()
  else
    H.Refresh()
    frame:Show()
  end
end

function H.IsShown()
  return frame ~= nil and frame:IsShown()
end
