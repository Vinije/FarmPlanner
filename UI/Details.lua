local ADDON, FP = ...

-- The text of the Details panel and the summary line above it. Pure functions of the UI state: they build
-- strings and touch no widgets, so they are easy to change (and to test).
local D = {}
FP.Details = D

local Planner, F = FP.Planner, FP.UIFormat

local function vendorLines(a)
  local side = a.vendor.side == "a" and "Alliance only" or a.vendor.side == "h" and "Horde only" or nil
  local lines = {
    string.format("|cff4db3ffVendor|r  |cffffffff%s|r", a.vendor.name),
    string.format("%s  (%.1f, %.1f)", F.ZoneName(a), a.x * 100, a.y * 100),
    "Distance: " .. F.Distance(a.distance),
    F.StockLine(a),
  }
  if side then lines[#lines + 1] = "|cff9d9d9d" .. side .. "|r" end
  return lines
end

-- Estimated yield, route and warnings for a drop or gather area.
local function efficiencyLines(state, a)
  local yieldText
  if a.discoverMode == "gold" then
    yieldText = string.format("Estimated gold: |cffffd700%s per hour|r (about %.0f kills/h, %d spawns in the area)",
      FP.Session.FormatMoney(a.goldPerHour or 0), a.killsPerHour or 0, a.spawns or 0)
  elseif a.discoverMode == "xp" then
    yieldText = string.format("Estimated XP: |cff40c0ff~%.0f XP per hour|r (about %.0f kills/h, %d spawns in the area)",
      a.xpPerHour or 0, a.killsPerHour or 0, a.spawns or 0)
  else
    yieldText = string.format("Estimated yield: |cff40ff40~%.0f per hour|r (about %.0f kills/h, %d spawns in the area)",
      a.perHour or 0, a.killsPerHour or 0, a.spawns or 0)
  end
  local lines = { yieldText }
  local measured, n = Planner.Measured(state.item and state.item.id, a.mapId)
  if measured then
    lines[#lines + 1] = string.format("|cff40c0ffYou measured ~%.0f/h here|r (%d session%s)", measured, n, n == 1 and "" or "s")
  end
  if a.route and #a.route > 1 then
    lines[#lines + 1] = string.format("Route: loop of %d stops through the spawns (shown on the world map).", #a.route)
  end
  for _, w in ipairs(Planner.Danger(a, FP.Compat.PlayerLevel())) do
    lines[#lines + 1] = "|cffff6040Warning:|r " .. w
  end
  lines[#lines + 1] = ""
  return lines
end

local function dropLines(state, a)
  local lines = efficiencyLines(state, a)
  local sourceNote = a.trusted and "|cff9d9d9dBased on your recorded kills.|r"
    or (a.hasDatabase and "|cff9d9d9dBased on built-in database drop rates.|r"
    or "|cffff8040Estimate only - few or no recorded kills yet.|r")
  local more = {}
  if not a.discoverMode then
    more[#more + 1] = string.format("Chance per kill in this area: |cff40ff40%s|r", F.Chance(a.chance))
    more[#more + 1] = string.format("%d spawn points, about |cffffffff%.1f|r drops if each is killed once", a.spawns, a.score)
  else
    more[#more + 1] = string.format("%d spawn points in this grinding circuit", a.spawns)
  end
  more[#more + 1] = sourceNote
  more[#more + 1] = ""
  more[#more + 1] = "|cffffd100Mobs here:|r"
  for _, l in ipairs(more) do lines[#lines + 1] = l end
  for i = 1, math.min(#a.npcs, 4) do
    local n = a.npcs[i]
    local tags = { F.Level(n) }
    if n.elite then tags[#tags + 1] = "elite" end
    if n.ctype then tags[#tags + 1] = n.ctype end
    if n.caster then tags[#tags + 1] = "caster" elseif n.ranged then tags[#tags + 1] = "ranged" end
    local pct
    if a.discoverMode == "gold" then
      pct = string.format("~%s/kill", FP.Session.FormatMoney(n.p * 10000))
    elseif a.discoverMode == "xp" then
      pct = string.format("~%.0f XP/kill", n.p)
    elseif n.basis == "unverified" then
      pct = "|cffff8040unverified, likely a world drop|r"
    elseif n.basis == "database" then
      pct = "~" .. F.Chance(n.p) .. " |cff9d9d9d(database)|r"
    else
      pct = F.Chance(n.p)
    end
    local countTag = n.kills > 0 and string.format(" |cff9d9d9d(%d/%d)|r", n.hits, n.kills) or ""
    lines[#lines + 1] = string.format("%s x%d  %s%s\n   |cff7f9fbf%s|r",
      n.name, n.count, pct, countTag, table.concat(tags, ", "))
  end
  if #a.npcs > 4 then lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #a.npcs - 4) end
  return lines
end

local function gatherLines(state, a)
  local lines = efficiencyLines(state, a)
  local more = {
    string.format("|cffcc66ffGathering area|r  %s", a.zoneName or F.ZoneName(a)),
    string.format("%d points in this area (about %.1f expected yield)", a.spawns, a.score),
    "",
    "|cffffd100Sources here:|r",
  }
  for _, l in ipairs(more) do lines[#lines + 1] = l end
  for i = 1, math.min(#a.npcs, 4) do
    local n = a.npcs[i]
    local extra = n.label == "skin" and (", " .. F.Level(n) .. (n.elite and ", elite" or "")) or ""
    lines[#lines + 1] = string.format("%s x%d  |cff7f9fbf(%s%s)|r", n.name, n.count, n.label or "node", extra)
  end
  if #a.npcs > 4 then lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #a.npcs - 4) end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dNode positions come from the bundled data.|r"
  return lines
end

-- Details of a saved session shown as an area.
local function sessionLines(a)
  local s, S = a.session, FP.Session
  local gold = (s.money or 0) + (s.itemValue or 0)
  local hours = (s.secs or 0) / 3600
  local function rate(v) return hours > 0 and (v or 0) / hours or 0 end
  return {
    "|cffff8030Saved session|r  " .. (s.at and s.at > 0 and date("%Y-%m-%d %H:%M", s.at) or "?"),
    string.format("%s in %s", s.itemName or "?", F.ZoneName(a)),
    "Time: " .. S.FormatTime(s.secs),
    string.format("Drops: |cff40ff40%d|r  (%.1f/h)", s.target or 0, rate(s.target)),
    string.format("XP: %d  (%d/h)", s.xp or 0, rate(s.xp)),
    "Gold: " .. S.FormatMoney(gold) .. "  (" .. S.FormatMoney(rate(gold)) .. "/h)",
    "",
    "|cff9d9d9dThis is where you farmed. The other buttons are the current best areas for the same item.|r",
  }
end

local function plan(a, force)
  if (FP.Nav.Precise() and not force) or not a.mapId then return nil end
  local ok, res, why = pcall(FP.Travel.Plan, { name = "the area", m = a.mapId, x = a.tx or a.x, y = a.ty or a.y })
  if ok and res then return res end
  return nil, tostring(ok and why or res)
end

local function wayLine(a)
  local res = plan(a)
  if not res then return nil end
  return { "", string.format("Fastest way there: about |cffffffff%s|r  |cff9d9d9d(press Navigate for the steps)|r", FP.Travel.FormatTime(res.best.total)) }
end

function D.PointNavText(target)
  local N = FP.Nav
  local lines = {
    "|cffffd100" .. target.label .. "|r",
    N.ProviderName() .. " is guiding you." .. (not target.free and " The timer starts when you arrive." or ""),
  }
  if N.lastError then lines[#lines + 1] = "|cffff8040It did not take the destination: " .. N.lastError .. ".|r" end
  local failed = N.Precise() and N.GuideFailed()
  if failed then
    lines[#lines + 1] = "|cffff8040Shortest Path Forever found no walkable way (" .. failed .. "): this addon's own steps are shown instead.|r"
  end
  if N.Precise() and not failed then
    lines[#lines + 1] = "Follow its tracker and arrow."
  else
    local res, why = plan(target.area, true)
    lines[#lines + 1] = ""
    if res then
      local all = FP.Travel.Lines({ best = res.best, alternatives = {} })
      for i = 1, math.min(#all, 8) do lines[#lines + 1] = all[i] end
      if #all > 8 then lines[#lines + 1] = string.format("|cff9d9d9d... %d more steps|r", #all - 8) end
    else
      lines[#lines + 1] = "|cffff8080No route: " .. tostring(why) .. "|r"
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cff9d9d9dStraight-line steps, not walkable paths. Install Shortest Path Forever for precise navigation.|r"
  end
  return table.concat(lines, "\n")
end

function D.NavText(state, a)
  local N = FP.Nav
  local item = state.item
  local label = a.kind == "vendor" and ("Buy " .. (item and item.name or "the item") .. " from " .. (a.vendor and a.vendor.name or "the vendor"))
    or ("Farm " .. (item and item.name or "here") .. " in " .. (a.zoneName or F.ZoneName(a)))
  local lines = {
    "|cff40ff40Navigating|r",
    "|cffffd100" .. label .. "|r",
    "",
    N.ProviderName() .. " is guiding you." .. (a.kind ~= "vendor" and " The session starts when you arrive." or ""),
  }
  if N.lastError then lines[#lines + 1] = "|cffff8040Shortest Path Forever did not take it: " .. N.lastError .. ".|r" end
  local failed = N.Precise() and N.GuideFailed()
  if failed then
    lines[#lines + 1] = "|cffff8040Shortest Path Forever found no walkable way (" .. failed .. "): this addon's own steps are shown instead.|r"
  end
  if N.Precise() and not failed then
    lines[#lines + 1] = "Follow its tracker and arrow."
  else
    local res, why = plan(a, true)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Suggested way there|r"
    if res then
      for _, l in ipairs(FP.Travel.Lines(res)) do lines[#lines + 1] = l end
    else
      lines[#lines + 1] = "|cffff8080No route: " .. tostring(why) .. "|r"
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cff9d9d9dThese steps use straight lines between known points, not walkable paths. For precise navigation install Shortest Path Forever (or a similar addon) and select it in Settings > General > Navigation addon.|r"
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dPress the red cross to stop navigating and go back to the details.|r"
  return table.concat(lines, "\n")
end

local function suggestionLines(state, a)
  if a and a.discoverMode then return {} end
  local lines = { "", "|cffffd100Suggestion|r" }
  if a and a.kind == "drop" or (a and not a.kind) then
    local lo, hi = Planner.LevelRange(a)
    lines[#lines + 1] = "This area: " .. F.LevelAdvice(lo, hi) .. "."
  elseif a and a.kind == "gather" then
    lines[#lines + 1] = "Nodes do not scale with level; go there when the area is safe for you."
  end
  local radius = Planner.RADII[state.radiusIdx].value
  local best = state.item and state.item.id and state.item.id > 0 and Planner.SuggestCached(state.item.id, radius)
  if state.item and state.item.id and state.item.id > 0 and best == nil then
    lines[#lines + 1] = "|cff9d9d9dLooking for the best drop spot...|r"
  elseif best then
    local top = best.area.npcs[1]
    lines[#lines + 1] = string.format("Best drop spot overall: %s (%s per kill, mostly %s), %s.",
      best.zone.name, F.Chance(best.area.chance), top and top.name or "?", F.LevelAdvice(best.lo, best.hi))
  end
  return lines
end

function D.Summary(state)
  local zoneName = state.zone and state.zone.name or "-"
  local itemName = state.item and state.item.name or nil
  if not state.zone and not itemName then
    return "Search an item above, or pick a zone, to see where to go."
  elseif not itemName then
    return zoneName .. "\nNow pick the item you want."
  elseif state.zone and state.zone.id == 0 or not state.zone then
    return string.format("|cffffd100%s|r - vendors, drops and gathering", itemName)
  end
  return string.format("|cffffd100%s|r in |cffffd100%s|r", itemName, zoneName)
end

function D.Text(state, a)
  if not (state.item and state.item.name) then return "" end
  local anywhere = state.zone ~= nil and state.zone.id == 0
  if not a and state.result and state.result.pending then
    return "|cff9d9d9dSearching drops and gathering spots...|r"
  end
  if not a then
    return anywhere and "|cffff8080No known vendor, drop or gathering source for this item.|r"
      or "|cffff8080Nothing in this zone matches: no mob drop, node or vendor for this item (check your filters).|r"
  end

  local lines
  if a.kind == "vendor" then lines = vendorLines(a)
  elseif a.kind == "gather" then lines = gatherLines(state, a)
  elseif a.kind == "session" then lines = sessionLines(a)
  else lines = dropLines(state, a) end
  for _, l in ipairs(wayLine(a) or {}) do lines[#lines + 1] = l end
  for _, l in ipairs(suggestionLines(state, a)) do lines[#lines + 1] = l end
  if a.kind ~= "vendor" and not a.discoverMode and state.item.id and state.item.id > 0 then
    lines[#lines + 1] = ""
    for _, l in ipairs(FP.Plan.CompareLines(state.item.id, a)) do lines[#lines + 1] = l end
  end
  lines[#lines + 1] = ""
  if state.result.pending then
    lines[#lines + 1] = "|cff9d9d9dStill searching drops and gathering spots...|r"
  else
    lines[#lines + 1] = string.format("|cff9d9d9d%d vendor(s), %d drop, %d gathering area(s). Click a button above.|r",
      state.result.vendors or 0, state.result.drops or 0, state.result.gathers or 0)
  end
  return table.concat(lines, "\n")
end