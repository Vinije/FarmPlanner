local ADDON, FP = ...

-- Thin wrappers around game APIs that differ between clients or may be missing. Code elsewhere calls these
-- instead of the raw globals, so a client difference is fixed here once.
local C = {}
FP.Compat = C

-- C_Timer.After with a fallback that runs the function at once when timers are not available.
function C.After(delay, fn)
  if _G.C_Timer and _G.C_Timer.After then
    _G.C_Timer.After(delay, fn)
  else
    fn()
  end
end

-- "A" (Alliance), "H" (Horde) or nil.
function C.Faction()
  local f = _G.UnitFactionGroup and _G.UnitFactionGroup("player")
  return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

function C.PlayerLevel()
  return _G.UnitLevel and _G.UnitLevel("player") or nil
end

-- Name of the place the hearthstone is bound to, or nil.
function C.BindLocation()
  local name = _G.GetBindLocation and _G.GetBindLocation()
  if name and name ~= "" then return name end
  return nil
end

function C.ItemCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then return _G.C_Item.GetItemCount(itemId) or 0 end
  if _G.GetItemCount then return _G.GetItemCount(itemId) or 0 end
  return 0
end

-- Seconds left on an item's cooldown (0 when ready or unknown).
function C.ItemCooldownLeft(itemId)
  local start, duration
  if _G.C_Container and _G.C_Container.GetItemCooldown then
    start, duration = _G.C_Container.GetItemCooldown(itemId)
  elseif _G.GetItemCooldown then
    start, duration = _G.GetItemCooldown(itemId)
  end
  if start and start > 0 and duration and _G.GetTime then return math.max(0, start + duration - _G.GetTime()) end
  return 0
end

function C.SpellKnown(spellId)
  if not spellId or spellId == 0 then return false end
  local fn = (_G.C_SpellBook and _G.C_SpellBook.IsSpellKnown) or _G.IsSpellKnown
  if not fn then return false end
  local ok, known = pcall(fn, spellId)
  return ok and known == true
end
