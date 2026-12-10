local ADDON, FP = ...

-- The journey on screen: a small movable panel (top of the screen by default) that shows the current step, how far
-- away its waypoint is and in which direction, and buttons to move between steps. It can show one step at a time
-- or all steps as a list. Position, size, opacity and what it shows are settings (UI\Settings.lua, "Journey").
local H = {}
FP.JourneyHud = H

local W, J = FP.Widgets, FP.Journey

local WIDTH = 400
local MAX_ROWS = 10
local ROW_H = 18
local DIRECTIONS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local ASPECT = 1.5   -- zone maps are about 3:2, so x is stretched for bearings

local f   -- the frame, built when first needed

local function s() return J.Settings() end

-- ---------------------------------------------------------------------------
-- Pure helpers (also used by the tests)
-- ---------------------------------------------------------------------------
local function distanceText(yards)
  if yards >= 1000 then return string.format("%.1f km", yards / 1000) end
  return string.format("%.0f yd", yards)
end

-- "320 yd NE" for a step with a waypoint in the zone the player is in; otherwise a short note or "".
function H.Direction(step)
  local at = step and step.at
  if not at then return "" end
  local map, px, py = FP.Vendors.PlayerPosition()
  if not map then return "" end
  if map ~= at.mapId then return "in another zone" end
  local dx, dy = (at.x - px) * ASPECT, at.y - py
  local bearing = (math.deg(math.atan2(dx, -dy))) % 360      -- 0 = north, clockwise
  local dir = DIRECTIONS[math.floor((bearing + 22.5) / 45) % 8 + 1]
  local yards = FP.Vendors.Distance(map, px, py, at.mapId, at.x, at.y)
  if yards then return distanceText(yards) .. " " .. dir end
  return dir
end

-- The offsets for SetPoint("TOP", UIParent, "TOP", x, y) that put the panel where the settings say.
function H.Anchor()
  local st = s()
  local scale = st.scale > 0 and st.scale or 1
  return st.x / scale, -st.top / scale
end

-- ---------------------------------------------------------------------------
-- The frame
-- ---------------------------------------------------------------------------
local function savePosition()
  local st = s()
  local es = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  st.x = math.floor((f:GetLeft() + f:GetWidth() / 2) * es - UIParent:GetWidth() / 2 + 0.5)
  st.top = math.max(0, math.floor(UIParent:GetHeight() - f:GetTop() * es + 0.5))
end

local function build()
  f = CreateFrame("Frame", "FarmPlannerJourney", UIParent, "BackdropTemplate")
  f:SetSize(WIDTH, 150)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self)
    if not s().lock then self:StartMoving() end
  end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if not s().lock then
      savePosition()
      H.Apply()
    end
  end)
  f:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0.04, 0.04, 0.04, 0.88)
  f:Hide()

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.title:SetPoint("TOPLEFT", 10, -8)
  f.title:SetWidth(WIDTH - 90)
  f.title:SetJustifyH("LEFT")
  f.counter = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.counter:SetPoint("TOPRIGHT", -32, -8)
  f.counter:SetJustifyH("RIGHT")

  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.close:SetSize(22, 22)
  f.close:SetPoint("TOPRIGHT", 2, 2)
  f.close:SetScript("OnClick", function() J.Stop() end)
  W.Tip(f.close, "Stop the journey.")

  -- one-step view
  f.step = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.step:SetPoint("TOPLEFT", 10, -26)
  f.step:SetWidth(WIDTH - 20)
  f.step:SetJustifyH("LEFT")
  f.step:SetJustifyV("TOP")
  f.step:SetHeight(36)
  f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.info:SetPoint("TOPLEFT", 10, -66)
  f.info:SetWidth(WIDTH - 20)
  f.info:SetJustifyH("LEFT")
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("TOPLEFT", 10, -84)
  f.hint:SetWidth(WIDTH - 20)
  f.hint:SetJustifyH("LEFT")
  f.next = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.next:SetPoint("TOPLEFT", 10, -98)
  f.next:SetWidth(WIDTH - 20)
  f.next:SetJustifyH("LEFT")

  -- list view
  f.rows = {}
  for i = 1, MAX_ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(WIDTH - 20, ROW_H)
    row:SetPoint("TOPLEFT", 10, -26 - (i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0.2, 0.6, 1, 0.30)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 4, 0)
    row.text:SetWidth(WIDTH - 30)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function() J.GoTo(i) end)
    row:Hide()
    f.rows[i] = row
  end

  -- buttons
  local y = 8
  f.back = W.Button(f, "Back", 8, y, 52, 22, function() J.Prev() end, "Previous step.", "BOTTOMLEFT")
  f.nextBtn = W.Button(f, "Next", 64, y, 92, 22, function() J.Next() end,
    "Done with this step: go to the next one. Steps also advance by themselves when you arrive (if that is switched on).", "BOTTOMLEFT")
  f.mark = W.Button(f, "Mark", 160, y, 52, 22, function()
    local j = J.Get()
    if j then J.GoTo(j.index) end
  end, "Put the waypoint for this step on the map again.", "BOTTOMLEFT")
  f.session = W.Button(f, "Start session", 216, y, 96, 22, function()
    local j = J.Get()
    if j and j.done then FP.Session.ShowHUD(true) else J.StartSessionNow() end
  end, "Skip the rest of the travel and start the farming session now.", "BOTTOMLEFT")
  f.view = W.Button(f, "List", 316, y, 76, 22, function()
    J.SetMode(J.Mode() == "list" and "step" or "list")
  end, "Switch between one step at a time and the list of all steps.", "BOTTOMLEFT")

  -- distance and direction change as the player moves
  local acc = 0
  f:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    H.RefreshInfo()
  end)
end

-- ---------------------------------------------------------------------------
-- Showing the journey
-- ---------------------------------------------------------------------------
function H.RefreshInfo()
  local j = J.Get()
  if not (f and f:IsShown() and j) then return end
  local step = j.steps[j.index]
  if j.done or not step then return end
  local where = H.Direction(step)
  local eta = step.secs and step.secs >= 1 and ("about " .. FP.Travel.FormatTime(step.secs)) or ""
  local parts = {}
  if where ~= "" then parts[#parts + 1] = "|cffffffff" .. where .. "|r" end
  if eta ~= "" then parts[#parts + 1] = "|cff9d9d9d" .. eta .. "|r" end
  f.info:SetText(table.concat(parts, "   "))
end

local function scheduleHide(j)
  if j.hideScheduled then return end
  j.hideScheduled = true
  FP.Compat.After(20, function()
    if J.Get() == j and j.done then J.Stop(true) end
  end)
end

-- Redraws the panel for the current journey and settings (hidden when there is no journey or it is switched off).
function H.Refresh()
  local j, st = J.Get(), s()
  if not (j and st.enabled) then
    if f then f:Hide() end
    return
  end
  if not f then build() end
  H.Apply(true)
  f:Show()

  local mode = J.Mode()
  local current = j.steps[j.index]
  local last = j.index >= #j.steps
  f.title:SetText(j.title)
  f.counter:SetText(j.done and "arrived" or string.format("%d / %d", j.index, #j.steps))

  if mode == "list" then
    f.step:Hide(); f.info:Hide(); f.hint:Hide(); f.next:Hide()
    local shown = math.min(#j.steps, MAX_ROWS)
    for i, row in ipairs(f.rows) do
      local step = j.steps[i]
      if step and i <= shown then
        local done = j.done or i < j.index
        local isCurrent = not j.done and i == j.index
        row.bg:SetShown(isCurrent)
        local color = done and "|cff9d9d9d" or isCurrent and "|cffffffff" or "|cffd0d0d0"
        row.text:SetText(string.format("%s%s%d. %s|r", color, isCurrent and "> " or "", i, step.text))
        row:Show()
      else
        row:Hide()
      end
    end
    f:SetHeight(26 + shown * ROW_H + 40)
  else
    for _, row in ipairs(f.rows) do row:Hide() end
    f.step:Show(); f.info:Show()
    f.step:SetText(j.done and "You have arrived." or (current and current.text or ""))
    f.hint:SetShown(st.hint and not j.done)
    f.hint:SetText(current and J.Hint(current) or "")
    local nxt = j.steps[j.index + 1]
    f.next:SetShown(st.preview and nxt ~= nil and not j.done)
    f.next:SetText(nxt and ("Next: " .. nxt.text) or "")
    f.info:SetText("")
    f:SetHeight(140)
    H.RefreshInfo()
  end

  f.back:SetEnabled(not j.done and j.index > 1)
  f.nextBtn:SetEnabled(not j.done)
  f.nextBtn:SetText(last and "I have arrived" or "Next step")
  f.mark:SetEnabled(not j.done and current ~= nil and current.at ~= nil)
  local canSession = j.area and j.item and j.area.kind ~= "vendor"
  f.session:SetShown(canSession and true or false)
  f.session:SetText(j.done and "Session HUD" or "Start session")
  f.view:SetText(mode == "list" and "One step" or "List")

  if j.done then scheduleHide(j) end
end

-- Applies position, size and opacity from the settings.
function H.Apply(noRefresh)
  if not f then
    if not noRefresh then H.Refresh() end
    return
  end
  local st = s()
  f:SetScale(st.scale)
  f:SetAlpha(st.alpha)
  f:ClearAllPoints()
  local x, y = H.Anchor()
  f:SetPoint("TOP", UIParent, "TOP", x, y)
  if not noRefresh then H.Refresh() end
end

function H.ResetPosition()
  local st = s()
  st.x, st.top, st.scale, st.alpha = 0, 120, 1, 1
  H.Apply()
end

-- /farm journey: show or hide the on-screen journey, and list its steps in chat.
function H.Toggle()
  local st = s()
  st.enabled = not st.enabled
  H.Refresh()
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99FarmPlanner:|r the journey on screen is " .. (st.enabled and "on." or "off."))
  J.PrintSteps()
end

J.OnChange(H.Refresh)
