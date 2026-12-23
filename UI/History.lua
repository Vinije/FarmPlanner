local _, FP = ...

-- Session history window listing saved farming runs (newest first) with per-hour rates and totals.
local History = {}
FP.History = History

local ROW_HEIGHT = 32
local COLUMNS = {
  { key = "date", title = "When", width = 96 },
  { key = "item", title = "Item", width = 140 },
  { key = "zone", title = "Zone", width = 110 },
  { key = "time", title = "Time", width = 52 },
  { key = "drops", title = "Drops", width = 84 },
  { key = "xp", title = "XP", width = 94 },
  { key = "gold", title = "Gold (loot + items)", width = 112 },
}

local windowFrame
local selectedSession

local function getSessions()
  return FP.DB.Get().sessions
end

local function computePerHour(total, seconds)
  if not seconds or seconds <= 0 then return 0 end
  return total * 3600 / seconds
end

local function formatNumber(value)
  local rounded = math.floor((value or 0) + 0.5)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(rounded) or tostring(rounded)
end

local function grey(text)
  return "|cff9d9d9d" .. text .. "|r"
end

local function fillRow(row, session)
  local Session = FP.Session
  local totalGold = (session.money or 0) + (session.itemValue or 0)

  row.cells.date:SetText(session.at and session.at > 0 and date("%Y-%m-%d\n%H:%M", session.at) or "?")
  row.cells.item:SetText(session.itemName or "?")
  row.cells.zone:SetText(FP.Data.ZoneName(session.mapId) or "?")
  row.cells.time:SetText(Session.FormatTime(session.secs))
  row.cells.drops:SetText(string.format("%s\n%s", formatNumber(session.target), grey(string.format("%.1f/h", computePerHour(session.target or 0, session.secs)))))
  row.cells.xp:SetText(string.format("%s\n%s", formatNumber(session.xp), grey(formatNumber(computePerHour(session.xp or 0, session.secs)) .. "/h")))
  row.cells.gold:SetText(string.format("%s\n%s", Session.FormatMoney(totalGold), Session.FormatMoney(computePerHour(totalGold, session.secs)) .. grey(" /h")))
end

local function buildWindow()
  local frame = CreateFrame("Frame", "FarmPlannerHistoryFrame", UIParent, "BackdropTemplate")
  windowFrame = frame
  frame:SetSize(760, 470)
  frame:SetPoint("CENTER", 40, 0)
  FP.Widgets.BelowWorldMap(frame)
  frame:SetFrameLevel(400)
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  frame:SetBackdrop({ bgFile = FP.Theme.TEX.PANEL_BG, tile = true, tileSize = 16 })
  frame:SetBackdropColor(unpack(FP.Theme.HISTORY))
  FP.Widgets.GoldFrame(frame)
  frame:Hide()
  table.insert(UISpecialFrames, "FarmPlannerHistoryFrame")

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("Farming sessions")
  FP.Widgets.CloseButton(frame, -8, -8, 24)

  local colX = 14
  for _, col in ipairs(COLUMNS) do
    local header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", colX, -44)
    header:SetText(col.title)
    colX = colX + col.width
  end

  local scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", 10, -62)
  scrollFrame:SetSize(712, 310)
  local contentFrame = CreateFrame("Frame", nil, scrollFrame)
  contentFrame:SetSize(712, 1)
  scrollFrame:SetScrollChild(contentFrame)
  frame.content, frame.rows = contentFrame, {}

  frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  frame.empty:SetPoint("CENTER", 0, 20)
  frame.empty:SetText("No sessions yet. Navigate to a farming area; the session is saved when you stop it.")

  frame.showButton = FP.Widgets.NewButton(frame)
  frame.showButton:SetSize(150, 22)
  frame.showButton:SetPoint("BOTTOMLEFT", 14, 40)
  frame.showButton:SetText("Show in main view")
  frame.showButton:SetScript("OnClick", function()
    if selectedSession then FP.UI.ShowSession(selectedSession) end
  end)

  frame.navButton = FP.Widgets.NewButton(frame)
  frame.navButton:SetSize(150, 22)
  frame.navButton:SetPoint("LEFT", frame.showButton, "RIGHT", 6, 0)
  frame.navButton:SetText("Navigate there")
  frame.navButton:SetScript("OnClick", function()
    if selectedSession then FP.UI.NavigateSession(selectedSession) end
  end)
  frame.navButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Sessions recorded before this feature have no saved position and can only be shown by zone.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame.navButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.hint:SetPoint("LEFT", frame.navButton, "RIGHT", 10, 0)
  frame.hint:SetText("Click a session to see where it happened.")

  frame.totals = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.totals:SetPoint("BOTTOMLEFT", 16, 16)
  frame.totals:SetWidth(720)
  frame.totals:SetJustifyH("LEFT")
end

function History.Delete(session)
  local function removeEntry()
    local list = getSessions()
    for i = #list, 1, -1 do
      if list[i] == session then table.remove(list, i) end
    end
    if selectedSession == session then selectedSession = nil end
    History.Refresh()
  end

  if not (_G.StaticPopupDialogs and _G.StaticPopup_Show) then return removeEntry() end
  _G.StaticPopupDialogs["FARMPLANNER_DELETE_SESSION"] = {
    text = "Delete this farming session?\n\n%s",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = removeEntry,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
  }
  local timestamp = session.at and session.at > 0 and date("%Y-%m-%d %H:%M", session.at) or "?"
  _G.StaticPopup_Show("FARMPLANNER_DELETE_SESSION", string.format("%s, %s", session.itemName or "?", timestamp))
end

local function getOrCreateRow(index)
  local row = windowFrame.rows[index]
  if row then return row end

  row = CreateFrame("Button", nil, windowFrame.content)
  row:SetSize(712, ROW_HEIGHT)
  row:SetHighlightTexture(FP.Theme.TEX.ROW_HIGHLIGHT, "ADD")
  row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  row.sel:SetAllPoints()
  row.sel:SetColorTexture(unpack(FP.Theme.SELECT))
  row.sel:Hide()
  row:SetScript("OnClick", function(self)
    selectedSession = self.session
    History.RefreshSelection()
    FP.UI.ShowSession(self.session)
  end)
  row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(unpack(FP.Theme.STRIPE))
  if index % 2 ~= 0 then row.bg:SetAlpha(0) end

  row.cells = {}
  local colX = 4
  for _, col in ipairs(COLUMNS) do
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", colX, -3)
    text:SetSize(col.width - 6, ROW_HEIGHT - 4)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    row.cells[col.key] = text
    colX = colX + col.width
  end

  row.delete = FP.Widgets.IconButton(row, "Trash", 22, -2, 0, function() History.Delete(row.session) end, "Delete this session", "RIGHT")
  windowFrame.rows[index] = row
  return row
end

function History.RefreshSelection()
  if not windowFrame then return end
  for _, row in ipairs(windowFrame.rows) do
    row.sel:SetShown(row.session ~= nil and row.session == selectedSession and row:IsShown())
  end
  windowFrame.navButton:SetEnabled(selectedSession ~= nil and selectedSession.area ~= nil)
  windowFrame.showButton:SetEnabled(selectedSession ~= nil)
end

function History.Refresh()
  if not windowFrame then return end
  local list = getSessions()
  local Session = FP.Session
  local totalSecs, totalDrops, totalXP, totalGold = 0, 0, 0, 0
  local count = #list

  for i = 1, count do
    local session = list[count - i + 1]
    local row = getOrCreateRow(i)
    fillRow(row, session)
    row.session = session
    row:Show()
    totalSecs = totalSecs + (session.secs or 0)
    totalDrops = totalDrops + (session.target or 0)
    totalXP = totalXP + (session.xp or 0)
    totalGold = totalGold + (session.money or 0) + (session.itemValue or 0)
  end

  for i = count + 1, #windowFrame.rows do windowFrame.rows[i]:Hide() end
  windowFrame.content:SetHeight(math.max(count * ROW_HEIGHT, 1))
  windowFrame.empty:SetShown(count == 0)

  local stillExists = false
  for i = 1, count do
    if list[i] == selectedSession then stillExists = true break end
  end
  if not stillExists then selectedSession = nil end
  History.RefreshSelection()

  if count == 0 then
    windowFrame.totals:SetText("")
  else
    windowFrame.totals:SetText(string.format(
      "%d sessions, %s played: %s drops, %s xp, %s  (%s gold per hour)",
      count,
      Session.FormatTime(totalSecs),
      formatNumber(totalDrops),
      formatNumber(totalXP),
      Session.FormatMoney(totalGold),
      Session.FormatMoney(computePerHour(totalGold, totalSecs))
    ))
  end
end

function History.Toggle()
  if not windowFrame then buildWindow() end
  FP.Widgets.BelowWorldMap(windowFrame)
  if windowFrame:IsShown() then
    windowFrame:Hide()
  else
    History.Refresh()
    windowFrame:Show()
  end
end

function History.IsShown()
  return windowFrame ~= nil and windowFrame:IsShown()
end
