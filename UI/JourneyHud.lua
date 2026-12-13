local ADDON, FP = ...

-- The journey on screen: a small movable panel (top of the screen by default) that shows the current step, how far
-- away its waypoint is and in which direction, and buttons to move between steps. It can show one step at a time
-- or all steps as a list. Position, size, opacity and what it shows are settings (UI\Settings.lua, "Journey").
local H = {}
FP.JourneyHud = H

local W, J = FP.Widgets, FP.Journey

local WIDTH = 340
local MAX_ROWS = 10
local ROW_H = 22
local TOP = 52            -- where the rows start: below the header and the goal line
local DIRECTIONS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local ASPECT = 1.5   -- zone maps are about 3:2, so x is stretched for bearings

local f   -- the frame, built when first needed

local function s() return J.Settings() end

local GOLD = "|cffffd100"
local ICON = "Interface\\Icons\\"
local STEP_ICONS = {
  ride = ICON .. "Ability_Mount_RidingHorse", walk = ICON .. "Ability_Rogue_Sprint",
  fly = "Interface\\Minimap\\Tracking\\FlightMaster", boat = ICON .. "INV_Misc_Map_01", zeppelin = ICON .. "INV_Misc_Map_01",
  tram = ICON .. "INV_Misc_Gear_01", hearth = ICON .. "INV_Misc_Rune_01", teleport = ICON .. "Spell_Arcane_TeleportIronForge",
  arrive = "Interface\\AddOns\\FarmPlanner\\Media\\Icons\\Destination.tga",
}

-- The icon of a step: a flight path is the flight master, a ride is the horse (the walk icon when the riding speed chosen
-- in the Travel tab is walking); the final step shows how its last stretch is travelled.
function H.StepIcon(step)
  local kind = step.move or step.kind
  if kind == "ride" or kind == "walk" then
    local v = FP.Travel and FP.Travel.CurrentSpeed and FP.Travel.CurrentSpeed() or 11
    if kind == "walk" or v <= 7.5 then return STEP_ICONS.walk end
    return STEP_ICONS.ride
  end
  return STEP_ICONS[kind] or STEP_ICONS.walk
end

-- Puts the place names of a step's text in gold ("Walk from |cffffd100A|r to |cffffd100B|r").
function H.Colorize(text)
  local function gold(x) return GOLD .. x .. "|r" end
  local out = text
  local pre, place1, mid, place2 = out:match("^(.- from )(.-)( to )(.+)$")
  if pre then return pre .. gold(place1) .. mid .. gold(place2) end
  pre, place1 = out:match("^(.- to )(.+)$")
  if pre then return pre .. gold(place1) end
  pre, place1 = out:match("^(.- at )(.+)$")
  if pre then return pre .. gold(place1) end
  pre, place1 = out:match("^(.- from )(.+)$")
  if pre then return pre .. gold(place1) end
  return out
end

-- ---------------------------------------------------------------------------
-- Pure helpers (also used by the tests)
-- ---------------------------------------------------------------------------
local function distanceText(yards)
  return FP.Units.Distance(yards)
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
  local byPath = FP.Paths and FP.Paths.YardsTo(step)
  if byPath then return distanceText(byPath) .. " by path, " .. dir end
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
  f:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background", tile = true, tileSize = 16 })
  f:SetBackdropColor(0.03, 0.04, 0.06, 0.82)
  FP.Widgets.GoldFrame(f, true)
  f:Hide()

  -- header: "Journey  8:14 ? 320 yd" and the step count; below it the goal with a pin
  f.header = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.header:SetPoint("TOPLEFT", 12, -10)
  f.header:SetJustifyH("LEFT")
  f.counter = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.counter:SetPoint("TOPRIGHT", -34, -12)
  f.counter:SetJustifyH("RIGHT")
  f.pin = f:CreateTexture(nil, "ARTWORK")
  f.pin:SetSize(14, 14)
  f.pin:SetTexture(STEP_ICONS.arrive)
  f.pin:SetPoint("TOPLEFT", 12, -31)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.title:SetPoint("LEFT", f.pin, "RIGHT", 5, 0)
  f.title:SetWidth(WIDTH - 50)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)

  f.close = W.CloseButton(f, -6, -6, 20, function() FP.UI.StopJourney() end, "Stop the journey")

  -- one-step view
  f.step = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  f.step:SetPoint("TOPLEFT", 12, -TOP)
  f.step:SetWidth(WIDTH - 24)
  f.step:SetJustifyH("LEFT")
  f.step:SetJustifyV("TOP")
  f.step:SetHeight(34)
  f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.info:SetPoint("TOPLEFT", 12, -TOP - 38)
  f.info:SetWidth(WIDTH - 24)
  f.info:SetJustifyH("LEFT")
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("TOPLEFT", 12, -TOP - 56)
  f.hint:SetWidth(WIDTH - 24)
  f.hint:SetJustifyH("LEFT")
  f.next = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.next:SetPoint("TOPLEFT", 12, -TOP - 70)
  f.next:SetWidth(WIDTH - 24)
  f.next:SetJustifyH("LEFT")

  -- list view: an icon, the step with its places in gold, and the time of the step
  f.rows = {}
  for i = 1, MAX_ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(WIDTH - 16, ROW_H)
    row:SetPoint("TOPLEFT", 8, -TOP - (i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = row:GetHighlightTexture()
    if hl then hl:SetAlpha(0.06) end
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 0.82, 0, 0.12)
    row.index = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.index:SetPoint("LEFT", 4, 0)
    row.index:SetWidth(16)
    row.index:SetJustifyH("RIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 24, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.time = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.time:SetPoint("RIGHT", -6, 0)
    row.time:SetJustifyH("RIGHT")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function() J.GoTo(i) end)
    row:Hide()
    f.rows[i] = row
  end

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
local function remainingSecs(j)
  local t = 0
  for i = j.index, #j.steps do t = t + (j.steps[i].secs or 0) end
  return t
end

-- "Journey  8:14 ? 320 yd": the time of the steps still to do and the way to the current waypoint.
local function headerText(j)
  local step = j.steps[j.index]
  local parts = {}
  local secs = remainingSecs(j)
  if secs >= 1 then
    parts[#parts + 1] = string.format("%d:%02d", math.floor(secs / 60), math.floor(secs % 60))
  end
  local where = step and H.Direction(step) or ""
  local dist = where:match("^([%d%.]+ [%a]+)")
  if dist then parts[#parts + 1] = dist end
  return "Journey" .. (#parts > 0 and ("  |cffffffff" .. table.concat(parts, " ? ") .. "|r") or "")
end

function H.RefreshInfo()
  local j = J.Get()
  if not (f and f:IsShown() and j) then return end
  f.header:SetText(j.done and "Journey  |cff40ff40arrived|r" or headerText(j))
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

local function secsText(step)
  if not (step.secs and step.secs >= 1) then return "" end
  return string.format("%d:%02d", math.floor(step.secs / 60), math.floor(step.secs % 60))
end

-- Redraws the panel for the current journey and settings (hidden when there is no journey or it is switched off).
function H.Refresh()
  local j, st = J.Get(), s()
  if not (j and st.enabled and not j.handed) then
    if f then f:Hide() end
    return
  end
  if not f then build() end
  H.Apply(true)
  f:Show()

  local mode = J.Mode()
  local current = j.steps[j.index]
  f.title:SetText(GOLD .. j.title .. "|r")
  f.counter:SetText(j.done and "" or string.format("%d / %d", j.index, #j.steps))
  f.header:SetText(j.done and "Journey  |cff40ff40arrived|r" or headerText(j))

  if mode == "list" then
    f.step:Hide(); f.info:Hide(); f.hint:Hide(); f.next:Hide()
    local shown = math.min(#j.steps, MAX_ROWS)
    for i, row in ipairs(f.rows) do
      local step = j.steps[i]
      if step and i <= shown then
        local done = j.done or i < j.index
        local isCurrent = not j.done and i == j.index
        row.bg:SetShown(isCurrent)
        row.index:SetText((done and "|cff808080" or isCurrent and "|cffffd100" or "|cffb0b0b0") .. i .. ".|r")
        row.icon:SetTexture(H.StepIcon(step))
        row.icon:SetDesaturated(done)
        row.icon:SetAlpha(done and 0.6 or 1)
        row.text:SetText(done and ("|cff808080" .. step.text .. "|r") or (isCurrent and "|cffffffff" or "|cffd8d8d8") .. H.Colorize(step.text))
        row.time:SetText(secsText(step))
        row:Show()
      else
        row:Hide()
      end
    end
    f:SetHeight(TOP + shown * ROW_H + 10)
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
    f:SetHeight(TOP + 84)
    H.RefreshInfo()
  end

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
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "the journey on screen is " .. (st.enabled and "on." or "off."))
  J.PrintSteps()
end

J.OnChange(H.Refresh)
