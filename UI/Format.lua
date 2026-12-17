local ADDON, FP = ...

-- Text helpers shared by the farm windows: how chances, distances, levels and result buttons are written.
local F = {}
FP.UIFormat = F

local Data = FP.Data

function F.Chance(p)
  return string.format("%.1f%%", p * 100)
end

-- A farming time such as "40 min" or "2.5 h".
function F.Hours(h)
  if h < 1 then return string.format("%d min", math.max(1, math.ceil(h * 60))) end
  return string.format("%.1f h", h)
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
  if a.kind == "npc" then return a.label or a.npc.name end
  if a.kind == "vendor" then
    return string.format("Vendor: %s (%s)", a.vendor.name, a.distance and F.Distance(a.distance) or "far")
  end
  return string.format("%s %.0f%%", a.zoneName, a.chance * 100)
end

-- Short stock note for a vendor card.
function F.Stock(a)
  if a.status == "confirmed" then
    if (a.count or -1) >= 0 then return string.format("  |cffffd100limited: %d left|r", a.count) end
    return "  |cff40ff40in stock|r"
  elseif a.status == "out" then
    return "  |cffff9040" .. (a.limited and "sold out" or "not in stock") .. "|r"
  end
  return "  |cff9d9d9dunverified|r"
end

-- The longer stock sentence for the Details panel.
function F.StockLine(a)
  if a.status == "confirmed" then
    if (a.count or -1) >= 0 then
      return string.format("|cffffd100Limited stock: %d left when you looked. It sells out and comes back later.|r", a.count)
    end
    return "|cff40ff40You have seen this vendor sell it.|r"
  elseif a.status == "out" then
    return "|cffff9040Not in the vendor's window when you looked: " .. (a.limited
      and "limited stock, sold out for now." or "sold out, or no longer sold.") .. "|r"
  end
  return "|cff9d9d9dStock not checked yet. Some vendors stock only a few of an item; open the vendor window to see.|r"
end

-- Two lines for a result card: the title (vendor or place) and what it yields.
function F.Card(i, a)
  if a.shopping then
    local names = {}
    for _, it in ipairs(a.stopItems or a.items or {}) do names[#names + 1] = it.name end
    return a.label, table.concat(names, ", ")
  end
  if a.kind == "npc" then
    return a.zoneName or F.ZoneName(a), a.distance and F.Distance(a.distance) or ""
  end
  if a.kind == "vendor" then
    return a.vendor.name, (a.distance and F.Distance(a.distance) or "far away") .. F.Stock(a)
  end
  local title = a.label or a.zoneName or F.ZoneName(a)
  local eta = FP.Details.Eta(a)
  local way = eta and ("about " .. eta .. " away")
  if a.discoverMode then
    local rate = a.discoverMode == "gold" and (FP.Session.FormatMoney(a.goldPerHour or 0) .. "/h")
      or string.format("%.0f XP/h", a.xpPerHour or 0)
    if way then return a.zoneName .. "  " .. rate, way end
    return a.zoneName, rate
  end
  if a.btn and not a.chance then return a.btn, "" end
  local source = a.kind == "gather" and (FP.Mobs.Eligible(a) and "skin" or "node") or "drop"
  local chanceText = a.chance and source ~= "node" and (F.Chance(a.chance) .. " " .. source) or nil
  local rateText = a.perHour and string.format("~%.0f/h", a.perHour) or nil
  if way then
    if source == "node" then return title .. (rateText and ("  " .. rateText) or ""), way end
    if chanceText then return title .. "  " .. chanceText, way end
  end
  local parts = {}
  if chanceText then parts[#parts + 1] = chanceText end
  if rateText then parts[#parts + 1] = rateText end
  return title, table.concat(parts, "  ?  ")
end

-- Tooltip title for a result button.
function F.AreaTooltip(a)
  if a.shopping then return a.label end
  if a.kind == "npc" then return string.format("%s - %s", a.npc.name, F.ZoneName(a)) end
  if a.kind == "vendor" then
    return string.format("%s - %s (%s)", a.vendor.name, F.ZoneName(a), F.Distance(a.distance))
  elseif a.kind == "gather" then
    return string.format("%s - %s", FP.Mobs.Eligible(a) and "Skinning" or "Gathering", F.ZoneName(a))
  end
  if a.discoverMode then return string.format("%s - %s", F.ZoneName(a), a.btn or "") end
  return string.format("%s - %s", F.ZoneName(a), F.Chance(a.chance))
end

function F.LevelAdvice(lo, hi)
  if not lo then return "mob levels are unknown for this spot" end
  local span = lo == hi and tostring(lo) or (lo .. "-" .. hi)
  return string.format("level %s mobs: comfortable for characters of about level %d-%d (lower is risky, higher is faster but gives little XP)", span, hi, hi + 5)
end
