-- Minimal stand-ins for the WoW UI API, enough to load the addon and drive its logic from tests.
-- Frames remember their scripts, text, shown state and children; every other method does nothing and returns a
-- harmless object that survives arithmetic. This is not a renderer: nothing is laid out or drawn.
local dummy
local blank = {}
blank.__index = function(_, k)
  if type(k) == "string" and k:match("^%u") then return function() return dummy end end
end
blank.__call = function() return dummy end
blank.__concat = function() return "" end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod" }) do blank[op] = function() return 1 end end
blank.__lt = function() return false end
blank.__le = function() return false end
dummy = setmetatable({}, blank)

ALL_FRAMES = {}

local Frame = {}
local FrameMT = { __index = function(t, k)
  local v = Frame[k]
  if v ~= nil then return v end
  if type(k) == "string" and k:match("^%u") then return function() return dummy end end
end }

local function newFrame(parent, region)
  local f = setmetatable({ _scripts = {}, _hooks = {}, _events = {}, _shown = true, _text = "", _parent = parent }, FrameMT)
  if parent then
    local list = region and "_regions" or "_children"
    parent[list] = parent[list] or {}
    table.insert(parent[list], f)
  end
  if not region then
    ALL_FRAMES[#ALL_FRAMES + 1] = f
  end
  return f
end

function Frame:SetScript(name, fn) self._scripts[name] = fn end
function Frame:GetScript(name) return self._scripts[name] end
function Frame:HookScript(name, fn)
  self._hooks[name] = self._hooks[name] or {}
  table.insert(self._hooks[name], fn)
end
function Frame:RegisterEvent(ev) self._events[ev] = true end
function Frame:UnregisterEvent(ev) self._events[ev] = nil end
function Frame:IsEventRegistered(ev) return self._events[ev] == true end
function Frame:SetText(t) self._text = t == nil and "" or tostring(t) end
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
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:IsShown() return self._shown end
function Frame:IsVisible() return self._shown end
function Frame:SetEnabled(v) self._enabled = v and true or false end
function Frame:IsEnabled() return self._enabled ~= false end
function Frame:SetChecked(v) self._checked = v and true or false end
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
function Frame:CreateTexture() return newFrame(self, true) end
function Frame:CreateFontString() return newFrame(self, true) end
function Frame:CreateLine() return newFrame(self, true) end
function Frame:GetChildren() return unpack(rawget(self, "_children") or {}) end
function Frame:GetRegions() return unpack(rawget(self, "_regions") or {}) end
function Frame:Click()
  if self._enabled ~= false and self._scripts.OnClick then self._scripts.OnClick(self, "LeftButton") end
end

function CreateFrame(kind, name, parent)
  local f = newFrame(parent)
  f._type = kind
  if name then _G[name] = f end
  return f
end

function FIRE_EVENT(ev, ...)
  for i = 1, #ALL_FRAMES do
    local f = ALL_FRAMES[i]
    if f._events[ev] and f._scripts.OnEvent then
      f._scripts.OnEvent(f, ev, ...)
    end
  end
end

-- typing into an edit box like a player would
function TYPE_INTO(box, text)
  box._text = text
  if box._scripts.OnTextChanged then box._scripts.OnTextChanged(box, true) end
  for _, fn in ipairs(box._hooks.OnTextChanged or {}) do fn(box, true) end
end

UIParent = newFrame()
GameTooltip = newFrame()
Minimap = newFrame()
UISpecialFrames = {}
SlashCmdList = {}
CHAT = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }

-- time and timers (tests call ADVANCE to run them)
NOW = 0
local timers = {}
C_Timer = {
  After = function(delay, fn) timers[#timers + 1] = { due = NOW + delay, fn = fn } end,
  NewTicker = function(interval, fn)
    local t = { due = NOW + interval, fn = fn, every = interval }
    t.Cancel = function() t.dead = true end
    timers[#timers + 1] = t
    return t
  end,
}
function ADVANCE(seconds)
  NOW = NOW + seconds
  for _, t in ipairs(timers) do
    if not t.dead and t.due <= NOW then
      if t.every then t.due = t.due + t.every else t.dead = true end
      t.fn(t)
    end
  end
end
GetTime = function() return NOW end
debugprofilestop = function() return 0 end   -- a job never runs out of its time slice

-- plain globals the game provides
date = os.date
IsMouseButtonDown = function() return false end
IsShiftKeyDown = function() return false end
GetCursorPosition = function() return 0, 0 end

LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."