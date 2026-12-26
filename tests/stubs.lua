-- Minimal WoW UI API stand-ins for running addon logic tests outside the client.
local dummy
local blankMeta = {}
blankMeta.__index = function(_, key)
  if type(key) == "string" and key:match("^%u") then
    return function() return dummy end
  end
end
blankMeta.__call = function() return dummy end
blankMeta.__concat = function() return "" end
for _, metamethod in ipairs({ "__add", "__sub", "__mul", "__div", "__mod" }) do
  blankMeta[metamethod] = function() return 1 end
end
blankMeta.__lt = function() return false end
blankMeta.__le = function() return false end
dummy = setmetatable({}, blankMeta)

ALL_FRAMES = {}

local Frame = {}
local FrameMeta = {
  __index = function(_, key)
    local method = Frame[key]
    if method ~= nil then return method end
    if type(key) == "string" and key:match("^%u") then
      return function() return dummy end
    end
  end,
}

local function createStubFrame(parent, isRegion)
  local frame = setmetatable({
    _scripts = {},
    _hooks = {},
    _events = {},
    _shown = true,
    _text = "",
    _parent = parent,
  }, FrameMeta)

  if parent then
    local listKey = isRegion and "_regions" or "_children"
    parent[listKey] = parent[listKey] or {}
    table.insert(parent[listKey], frame)
  end
  if not isRegion then
    ALL_FRAMES[#ALL_FRAMES + 1] = frame
  end
  return frame
end

function Frame:SetScript(name, fn) self._scripts[name] = fn end
function Frame:GetScript(name) return self._scripts[name] end
function Frame:HookScript(name, fn)
  self._hooks[name] = self._hooks[name] or {}
  table.insert(self._hooks[name], fn)
end
function Frame:RegisterEvent(event) self._events[event] = true end
function Frame:UnregisterEvent(event) self._events[event] = nil end
function Frame:IsEventRegistered(event) return self._events[event] == true end
function Frame:SetText(text) self._text = text == nil and "" or tostring(text) end
function Frame:GetText() return self._text end

function Frame:Show()
  if not self._shown then
    self._shown = true
    if self._scripts.OnShow then self._scripts.OnShow(self) end
  end
end

function Frame:Hide()
  if self._shown then
    self._shown = false
    if self._scripts.OnHide then self._scripts.OnHide(self) end
  end
end

function Frame:SetShown(visible) if visible then self:Show() else self:Hide() end end
function Frame:IsShown() return self._shown end
function Frame:IsVisible() return self._shown end
function Frame:SetEnabled(enabled) self._enabled = enabled and true or false end
function Frame:IsEnabled() return self._enabled ~= false end
function Frame:SetChecked(checked) self._checked = checked and true or false end
function Frame:GetChecked() return self._checked or false end
function Frame:IsMouseOver() return false end
function Frame:HasFocus() return self._focus or false end
function Frame:SetFocus() self._focus = true end
function Frame:ClearFocus() self._focus = false end
function Frame:GetParent() return self._parent end
function Frame:GetVerticalScroll() return 0 end
function Frame:GetFrameLevel() return 1 end
function Frame:GetWidth() return 100 end
function Frame:GetHeight() return 20 end
function Frame:CreateTexture() return createStubFrame(self, true) end
function Frame:CreateFontString() return createStubFrame(self, true) end
function Frame:CreateLine() return createStubFrame(self, true) end
function Frame:GetChildren() return unpack(rawget(self, "_children") or {}) end
function Frame:GetRegions() return unpack(rawget(self, "_regions") or {}) end

function Frame:Click()
  if self._enabled ~= false and self._scripts.OnClick then
    self._scripts.OnClick(self, "LeftButton")
  end
end

function CreateFrame(kind, name, parent)
  local frame = createStubFrame(parent, false)
  frame._type = kind
  if name then _G[name] = frame end
  return frame
end

function FIRE_EVENT(event, ...)
  for i = 1, #ALL_FRAMES do
    local frame = ALL_FRAMES[i]
    if frame._events[event] and frame._scripts.OnEvent then
      frame._scripts.OnEvent(frame, event, ...)
    end
  end
end

function TYPE_INTO(box, text)
  box._text = text
  if box._scripts.OnTextChanged then box._scripts.OnTextChanged(box, true) end
  for _, hook in ipairs(box._hooks.OnTextChanged or {}) do hook(box, true) end
end

UIParent = createStubFrame()
GameTooltip = createStubFrame()
Minimap = createStubFrame()
UISpecialFrames = {}
SlashCmdList = {}
CHAT = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) CHAT[#CHAT + 1] = message end }

NOW = 0
local timers = {}
C_Timer = {
  After = function(delay, fn)
    timers[#timers + 1] = { due = NOW + delay, fn = fn }
  end,
  NewTicker = function(interval, fn)
    local ticker = { due = NOW + interval, fn = fn, every = interval }
    ticker.Cancel = function() ticker.dead = true end
    timers[#timers + 1] = ticker
    return ticker
  end,
}

function ADVANCE(seconds)
  NOW = NOW + seconds
  for _, timer in ipairs(timers) do
    if not timer.dead and timer.due <= NOW then
      if timer.every then timer.due = timer.due + timer.every else timer.dead = true end
      timer.fn(timer)
    end
  end
end

GetTime = function() return NOW end
debugprofilestop = function() return 0 end

date = os.date
IsMouseButtonDown = function() return false end
IsShiftKeyDown = function() return false end
GetCursorPosition = function() return 0, 0 end

LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
