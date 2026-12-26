local _, FP = ...

-- Thin wrappers around WoW client APIs that may differ between versions or be absent in tests.
-- Call these instead of raw globals so client differences are handled in one place.
local Compat = {}
FP.Compat = Compat

-- Calls callback after delaySeconds, or immediately if C_Timer.After is unavailable.
function Compat.After(delaySeconds, callback)
  if _G.C_Timer and _G.C_Timer.After then
    _G.C_Timer.After(delaySeconds, callback)
  else
    callback()
  end
end

-- Returns "A" (Alliance), "H" (Horde), or nil.
function Compat.GetFaction()
  local faction = _G.UnitFactionGroup and _G.UnitFactionGroup("player")
  if faction == "Alliance" then return "A" end
  if faction == "Horde" then return "H" end
  return nil
end

function Compat.GetPlayerLevel()
  return _G.UnitLevel and _G.UnitLevel("player") or nil
end

-- Returns the hearthstone bind location name, or nil if unavailable.
function Compat.GetBindLocation()
  local locationName = _G.GetBindLocation and _G.GetBindLocation()
  if locationName and locationName ~= "" then
    return locationName
  end
  return nil
end

function Compat.GetItemCount(itemId)
  if _G.C_Item and _G.C_Item.GetItemCount then
    return _G.C_Item.GetItemCount(itemId) or 0
  end
  if _G.GetItemCount then
    return _G.GetItemCount(itemId) or 0
  end
  return 0
end

-- Returns remaining cooldown seconds on an item (0 when ready or unknown).
function Compat.GetItemCooldownLeft(itemId)
  local startTime, duration
  if _G.C_Container and _G.C_Container.GetItemCooldown then
    startTime, duration = _G.C_Container.GetItemCooldown(itemId)
  elseif _G.GetItemCooldown then
    startTime, duration = _G.GetItemCooldown(itemId)
  end

  if startTime and startTime > 0 and duration and _G.GetTime then
    return math.max(0, startTime + duration - _G.GetTime())
  end
  return 0
end

function Compat.IsSpellKnown(spellId)
  if not spellId or spellId == 0 then return false end
  local isKnownFn = (_G.C_SpellBook and _G.C_SpellBook.IsSpellKnown) or _G.IsSpellKnown
  if not isKnownFn then return false end
  local ok, isKnown = pcall(isKnownFn, spellId)
  return ok and isKnown == true
end

-- Backwards-compatible aliases until all callers are migrated
Compat.Faction = Compat.GetFaction
Compat.PlayerLevel = Compat.GetPlayerLevel
Compat.BindLocation = Compat.GetBindLocation
Compat.ItemCount = Compat.GetItemCount
Compat.ItemCooldownLeft = Compat.GetItemCooldownLeft
Compat.SpellKnown = Compat.IsSpellKnown
