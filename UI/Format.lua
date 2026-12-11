local ADDON, FP = ...

-- Text helpers shared by the farm windows: how chances, distances, levels and result buttons are written.
local F = {}
FP.UIFormat = F

local Data = FP.Data

function F.Chance(p)
  return string.format("%.1f%%", p * 100)
end

function F.ZoneName(area)
  return Data.ZoneName(area.mapId) or ("map " .. area.mapId)
end

function F.Distance(d)
  if not d then return "other continent or unknown" end
  return FP.Units.Distance(d)
end

function F.Level(n)
  if n.lmin and n.lmax and n.lmin ~= n.lmax then return string.format("lvl %d-%d", n.lmin, n.lmax) end
  return n.level and ("lvl " .. n.level) or "lvl ?"
end

-- Text of the result button for area number i.
function F.ButtonLabel(i, a)
  if a.btn then return a.btn end
  if not a.kind then return string.format("#%d  %s", i, F.Chance(a.chance)) end
  if a.kind == "vendor" then
    return string.format("Vendor: %s (%s)", a.vendor.name, a.distance and F.Distance(a.distance) or "far")
  end
  return string.format("%s %.0f%%", a.zoneName, a.chance * 100)
end

-- Two lines for a result card: the title (vendor or place) and what it yields.
function F.Card(i, a)
  if a.kind == "vendor" then
    return a.vendor.name, a.distance and F.Distance(a.distance) or "far away"
  end
  local title = a.label or a.zoneName or F.ZoneName(a)
  if a.btn and not a.chance then return a.btn, "" end
  local parts = {}
  if a.chance then parts[#parts + 1] = F.Chance(a.chance) .. " drop" end
  if a.perHour then parts[#parts + 1] = string.format("~%.0f/h", a.perHour) end
  return title, table.concat(parts, "  ?  ")
end

-- Tooltip title for a result button.
function F.AreaTooltip(a)
  if a.kind == "vendor" then
    return string.format("%s - %s (%s)", a.vendor.name, F.ZoneName(a), F.Distance(a.distance))
  elseif a.kind == "gather" then
    return string.format("Gathering - %s", F.ZoneName(a))
  end
  return string.format("%s - %s", F.ZoneName(a), F.Chance(a.chance))
end

function F.LevelAdvice(lo, hi)
  if not lo then return "mob levels are unknown for this spot" end
  local span = lo == hi and tostring(lo) or (lo .. "-" .. hi)
  return string.format("level %s mobs: comfortable for characters of about level %d-%d (lower is risky, higher is faster but gives little XP)", span, hi, hi + 5)
end
