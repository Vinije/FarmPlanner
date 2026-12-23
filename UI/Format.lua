local _, FP = ...

-- Shared text formatting helpers for chances, durations, distances, levels, and cards.
local Format = {}
FP.UIFormat = Format

local Data = FP.Data

function Format.Chance(probability)
  return string.format("%.1f%%", probability * 100)
end

function Format.Hours(hours)
  if hours < 1 then return string.format("%d min", math.max(1, math.ceil(hours * 60))) end
  return string.format("%.1f h", hours)
end

function Format.DungeonOf(area)
  local firstNpc = (area.npcs and area.npcs[1]) or area.npc
  local zoneName = area.zoneName or Data.ZoneName(area.mapId) or ("map " .. area.mapId)
  return firstNpc and Data.NpcDungeon(firstNpc.id), zoneName
end

function Format.ZoneName(area)
  local dungeonName, zoneName = Format.DungeonOf(area)
  if dungeonName then return string.format("%s (%s dungeon entrance)", zoneName, dungeonName) end
  return zoneName
end

function Format.Distance(yards)
  if not yards then return "other continent or unknown" end
  return FP.Units.Distance(yards)
end

function Format.Level(npc)
  if npc.lmin and npc.lmax and npc.lmin ~= npc.lmax then
    return string.format("lvl %d-%d", npc.lmin, npc.lmax)
  end
  return npc.level and ("lvl " .. npc.level) or "lvl ?"
end

function Format.ButtonLabel(index, area)
  if area.btn then return area.btn end
  if not area.kind then return string.format("#%d  %s", index, Format.Chance(area.chance)) end
  if area.kind == "npc" then return area.label or area.npc.name end
  if area.kind == "vendor" then
    return string.format("Vendor: %s (%s)", area.vendor.name, area.distance and Format.Distance(area.distance) or "far")
  end
  return string.format("%s %.0f%%", area.zoneName, area.chance * 100)
end

function Format.Stock(area)
  if area.status == "confirmed" then
    if (area.count or -1) >= 0 then
      return string.format("  |cffffd100limited: %d left|r", area.count)
    end
    return "  |cff40ff40in stock|r"
  elseif area.status == "out" then
    return "  |cffff9040" .. (area.limited and "sold out" or "not in stock") .. "|r"
  end
  return "  |cff9d9d9dunverified|r"
end

function Format.StockLine(area)
  if area.status == "confirmed" then
    if (area.count or -1) >= 0 then
      return string.format("|cffffd100Limited stock: %d left when you looked. It sells out and comes back later.|r", area.count)
    end
    return "|cff40ff40You have seen this vendor sell it.|r"
  elseif area.status == "out" then
    return "|cffff9040Not in the vendor's window when you looked: " .. (area.limited
      and "limited stock, sold out for now." or "sold out, or no longer sold.") .. "|r"
  end
  return "|cff9d9d9dStock not checked yet. Some vendors stock only a few of an item; open the vendor window to see.|r"
end

function Format.CardLines(_, area)
  if area.shopping then
    local names = {}
    for _, item in ipairs(area.stopItems or area.items or {}) do names[#names + 1] = item.name end
    return area.label, "", table.concat(names, ", "), ""
  end

  local eta = FP.Details.Eta(area)
  local travelText = eta and ("Travel: " .. eta) or ""

  if area.kind == "npc" then
    local dungeonName, plainZone = Format.DungeonOf(area)
    if dungeonName then return dungeonName, plainZone, area.distance and Format.Distance(area.distance) or "", "" end
    return Format.ZoneName(area), area.npc and area.npc.name or "", area.distance and Format.Distance(area.distance) or "", ""
  end

  if area.kind == "vendor" then
    local stockText = Format.Stock(area):gsub("^%s+", "")
    return area.vendor.name, Format.ZoneName(area), stockText, area.distance and Format.Distance(area.distance) or "far away"
  end

  if area.btn and not area.chance and not area.discoverMode then return area.btn, "", "", "" end

  local dungeonName, plainZone = Format.DungeonOf(area)
  local zoneName = Format.ZoneName(area)
  local title = area.label or zoneName
  if dungeonName and not area.label then
    title, zoneName = dungeonName, plainZone
  end
  local place = title ~= zoneName and zoneName or ""

  if area.discoverMode then
    local rate = area.discoverMode == "gold"
      and (FP.Session.FormatMoney(area.goldPerHour or 0) .. "/h")
      or string.format("%.0f XP/h", area.xpPerHour or 0)
    return title, place, rate, travelText
  end

  local sourceLabel = area.kind == "gather" and (FP.Mobs.Eligible(area) and "skin" or "node") or "drop"
  local parts = {}
  if area.chance and sourceLabel ~= "node" then parts[#parts + 1] = Format.Chance(area.chance) .. " " .. sourceLabel end
  if area.perHour then parts[#parts + 1] = string.format("~%.0f/h", area.perHour) end
  return title, place, table.concat(parts, "  -  "), travelText
end

function Format.AreaTooltip(area)
  if area.shopping then return area.label end
  if area.kind == "npc" then return string.format("%s - %s", area.npc.name, Format.ZoneName(area)) end
  if area.kind == "vendor" then
    return string.format("%s - %s (%s)", area.vendor.name, Format.ZoneName(area), Format.Distance(area.distance))
  elseif area.kind == "gather" then
    return string.format("%s - %s", FP.Mobs.Eligible(area) and "Skinning" or "Gathering", Format.ZoneName(area))
  end
  if area.discoverMode then return string.format("%s - %s", Format.ZoneName(area), area.btn or "") end
  return string.format("%s - %s", Format.ZoneName(area), Format.Chance(area.chance))
end

function Format.LevelAdvice(minLevel, maxLevel)
  if not minLevel then return "mob levels are unknown for this spot" end
  local span = minLevel == maxLevel and tostring(minLevel) or (minLevel .. "-" .. maxLevel)
  return string.format(
    "level %s mobs: comfortable for characters of about level %d-%d (lower is risky, higher is faster but gives little XP)",
    span, maxLevel, maxLevel + 5
  )
end
