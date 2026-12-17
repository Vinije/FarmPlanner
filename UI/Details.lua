local ADDON, FP = ...

-- The text of the Details panel and the summary line above it. Pure functions of the UI state: they build
-- strings and touch no widgets, so they are easy to change (and to test).
local D = {}
FP.Details = D

local Planner, F = FP.Planner, FP.UIFormat

local function npcLines(a)
  local n = a.npc
  local roles = {}
  if n.vendor then roles[#roles + 1] = "Vendor" end
  if n.trainer then roles[#roles + 1] = "Trainer" end
  if n.quest then roles[#roles + 1] = "Quest giver" end
  local lines = { "|cffffd100" .. n.name .. "|r" .. (n.title and ("  |cff9d9d9d<" .. n.title .. ">|r") or "") }
  if #roles > 0 then lines[#lines + 1] = "|cff4db3ff" .. table.concat(roles, ", ") .. "|r" end
  lines[#lines + 1] = string.format("%s  (%.1f, %.1f)", F.ZoneName(a), a.x * 100, a.y * 100)
  if n.mob then
    local lvl = n.lmin and n.lmax and n.lmin ~= n.lmax and string.format("%d-%d", n.lmin, n.lmax) or tostring(n.level or "?")
    lines[#lines + 1] = "Level " .. lvl .. (n.elite and " elite" or "") .. (n.ctype and (", " .. n.ctype) or "")
  end
  if a.distance then lines[#lines + 1] = "Distance: " .. F.Distance(a.distance) end
  if #n.quests > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Quests|r"
    for _, q in ipairs(n.quests) do lines[#lines + 1] = string.format("[%d] %s", q.level, q.name) end
  end
  return lines
end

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

-- A drop area is mostly shown by the mob cards (their header has the yield and the drop rate); this is the rest.
local function dropLines(state, a)
  local lines = {}
  local measured, n = Planner.Measured(state.item and state.item.id, a.mapId)
  if measured then
    lines[#lines + 1] = string.format("|cff40c0ffYou measured ~%.0f/h here|r (%d session%s)", measured, n, n == 1 and "" or "s")
  end
  for _, w in ipairs(Planner.Danger(a, FP.Compat.PlayerLevel())) do
    lines[#lines + 1] = "|cffff6040Warning:|r " .. w
  end
  lines[#lines + 1] = a.trusted and "|cff9d9d9dBased on your recorded kills.|r"
    or (a.hasDatabase and "|cff9d9d9dBased on built-in database drop rates.|r"
    or "|cffff8040Estimate only - few or no recorded kills yet.|r")
  return lines
end

-- A skinning area is shown by the mob cards like a drop area; this is the rest.
local function skinLines(state, a)
  local lines = dropLines(state, a)
  lines[#lines] = "|cff9d9d9dBased on built-in skinning rates.|r"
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
    local extra = n.label == "skin" and (", " .. F.Level(n) .. (n.elite and ", elite" or "")
      .. (n.p and n.p < 1 and string.format(", %.1f%% per skin", n.p * 100) or "")) or ""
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

-- The travel estimate of an area ("about 4 min"), or nil when the way is not planned here; cached on the area.
function D.Eta(a)
  if FP.Nav.Precise() then return nil end
  if a.eta == nil then
    local res = plan(a)
    a.eta = res and FP.Travel.FormatTime(res.best.total) or false
  end
  return a.eta or nil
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
  local label = a.kind == "npc" and ("Go to " .. a.npc.name)
    or a.shopping and (a.kind == "vendor" and ("Buy at " .. a.vendor.name) or ("Farm " .. (function() local n = {} for _, it in ipairs(a.stopItems or a.items) do n[#n + 1] = it.name end return table.concat(n, ", ") end)() .. " in " .. (a.zoneName or F.ZoneName(a))))
    or a.kind == "vendor" and ("Buy " .. (item and item.name or "the item") .. " from " .. (a.vendor and a.vendor.name or "the vendor"))
    or ("Farm " .. (item and item.name or "here") .. " in " .. (a.zoneName or F.ZoneName(a)))
  local lines = {
    "|cff40ff40Navigating|r",
    "|cffffd100" .. label .. "|r",
    "",
    N.ProviderName() .. " is guiding you." .. (a.kind ~= "vendor" and a.kind ~= "npc" and " The session starts when you arrive." or ""),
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
  if a.shopping then
    lines[#lines + 1] = "|cff40ff40Farm list plan:|r when this stop is done (everything for it is in your bags, or you closed the vendor window) the next stop is planned from where you are and navigation starts by itself."
    lines[#lines + 1] = ""
  end
  lines[#lines + 1] = "|cff9d9d9dPress the red cross to stop navigating and go back to the details.|r"
  return table.concat(lines, "\n")
end

function D.Summary(state)
  local zoneName = state.zone and state.zone.name or "-"
  local itemName = state.item and state.item.name or nil
  if state.mode == "npcs" and not itemName then
    return "Search a vendor, trainer, quest giver or creature by name."
  elseif not state.zone and not itemName then
    return "Search an item above, or pick a zone, to see where to go."
  elseif not itemName then
    return zoneName .. "\nNow pick the item you want."
  elseif state.mode == "npcs" then
    return string.format("|cffffd100%s|r\n%s", itemName, state.item.npcInfo or "")
  elseif state.mode == "lists" and state.item.list then
    -- the list's icon and name, then its items, what is missing and the stops of the plan
    local n = FP.Plan.GetList(state.item.list)
    local size = n and FP.Plan.ListSize(n) or 0
    local missing = n and #FP.Plan.Needs(true, n) or 0
    local parts = { string.format("%d item%s", size, size == 1 and "" or "s") }
    parts[#parts + 1] = missing == 0 and "|cff40ff40nothing missing|r" or string.format("|cffff8040%d missing|r", missing)
    local line3 = ""
    local r = state.result
    if r and r.shopping and #r.stops > 0 then
      line3 = string.format("\n%d stop%s, ~%s", #r.stops, #r.stops == 1 and "" or "s", F.Hours(r.totalHours))
    end
    local shown = #itemName > 24 and (itemName:sub(1, 23) .. "...") or itemName
    return string.format("|TInterface\\Icons\\INV_Scroll_03:18:18:0:0:64:64:5:59:5:59|t |cffffd100%s|r\n%s%s",
      shown, table.concat(parts, "  |cff9d9d9d·|r  "), line3)
  elseif state.mode == "gold" or state.mode == "xp" then
    return string.format("|cffffd100%s|r\n%s", itemName, state.zone and state.zone.id ~= 0 and ("in " .. state.zone.name) or "the best zones, all of them")
  elseif state.result and state.result.shopping then
    local r = state.result
    return string.format("|cffffd100%s|r\n%d stop%s, about %s in total", itemName, #r.stops, #r.stops == 1 and "" or "s", F.Hours(r.totalHours))
  elseif state.zone and state.zone.id == 0 or not state.zone then
    return string.format("|cffffd100%s|r - vendors, drops and gathering", itemName)
  end
  return string.format("|cffffd100%s|r in |cffffd100%s|r", itemName, zoneName)
end

-- The shopping list view: every item with what is missing, the plan across places, and what to farm at the selected stop.
-- The small icon of an item, as text for the details.
local function itemIcon(id)
  local _, _, icon = FP.Data.GetItemInfo(id)
  return string.format("|T%s:14:14:0:0:64:64:5:59:5:59|t ", icon or 134400)
end

local function timeText(res)
  if (res.travelHours or 0) <= 0 then return F.Hours(res.totalHours) end
  return string.format("%s (%s farming, %s travelling)", F.Hours(res.totalHours), F.Hours(res.farmHours or 0), F.Hours(res.travelHours))
end
local function shoppingLines(state, a)
  local res = state.result
  local lines = {}
  -- bags change while farming: bring the counts up to date without replanning
  local fresh = {}
  for _, n in ipairs(FP.Plan.Needs(false)) do fresh[n.id] = n end
  for _, it in ipairs(res.needs or {}) do
    local n = fresh[it.id]
    if n then it.owned, it.remaining, it.banked, it.target = n.owned, n.remaining, n.banked, n.target end
  end
  local function itemLine(it)
    local state = (it.remaining or 0) <= 0 and "  |cff40ff40done|r"
      or (it.banked or 0) > 0 and string.format("  |cff40c0ff%d in bank|r", it.banked) or ""
    return string.format("%s%s  %d/%d%s", itemIcon(it.id), it.name, it.owned or 0, it.target or 0, state)
  end

  if a then
    local where = a.kind == "vendor" and string.format("%s, %s", a.vendor.name, F.ZoneName(a)) or (a.zoneName or F.ZoneName(a))
    local heading = a.stop and string.format("|cff40ff40Stop %d of %d|r  %s", a.stop, #res.stops, where)
      or string.format("|cffffd100Alternative place|r  %s", where)
    lines[#lines + 1] = heading
    if a.leg then lines[#lines + 1] = "Distance from the previous stop (or from you): " .. F.Distance(a.leg) end
    if a.kind == "vendor" then
      lines[#lines + 1] = "|cff4db3ffBuy here:|r"
      for _, it in ipairs(a.items) do
        lines[#lines + 1] = string.format("|cffffffff%s|r: buy %d", it.name, it.remaining)
      end
      lines[#lines + 1] = F.StockLine(a)
      lines[#lines + 1] = ""
    else
    lines[#lines + 1] = "|cffffd100Farm here:|r"
    for _, it in ipairs(a.stopItems or a.items) do
      local how = it.kind == "gather" and "gather" or "kill"
      lines[#lines + 1] = string.format("|cffffffff%s|r: %d needed, ~%.0f/h, about |cff40ff40%s|r (%s %s)",
        it.name, it.remaining, it.perHour, F.Hours(it.hours), how, table.concat(it.sources, ", "))
    end
    if a.stopHours then
      lines[#lines + 1] = string.format("Time at this stop: about |cffffffff%s|r (all of these drop together)", F.Hours(a.stopHours))
    end
    if a.stop then
      local later = {}
      for _, it in ipairs(a.items) do
        local here = false
        for _, s in ipairs(a.stopItems) do here = here or s.id == it.id end
        if not here then later[#later + 1] = it.name end
      end
      if #later > 0 then
        lines[#lines + 1] = "|cff9d9d9dAlso drops here, but is farmed at an earlier stop: " .. table.concat(later, ", ") .. ".|r"
      end
    end
    for _, w in ipairs(Planner.Danger(a, FP.Compat.PlayerLevel())) do
      lines[#lines + 1] = "|cffff6040Warning:|r " .. w
    end
    if #a.npcs > 0 then
      lines[#lines + 1] = ""
      lines[#lines + 1] = "|cffffd100Mobs and nodes here:|r"
      for i = 1, math.min(#a.npcs, 4) do
        local n = a.npcs[i]
        lines[#lines + 1] = string.format("%s x%d  |cff7f9fbf(%s)|r", n.name, n.count, n.label or F.Level(n))
      end
      if #a.npcs > 4 then lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #a.npcs - 4) end
    end
    if a.buy then
      lines[#lines + 1] = ""
      lines[#lines + 1] = "|cff4db3ffAlso buy near here:|r"
      for _, vs in ipairs(a.buy) do
        local names = {}
        for _, it in ipairs(vs.items) do names[#names + 1] = string.format("%s x%d", it.name, it.remaining) end
        lines[#lines + 1] = string.format("%s: %s", vs.vendor.name, table.concat(names, ", "))
      end
    end
    lines[#lines + 1] = ""
    end
  end

  lines[#lines + 1] = "|cffffd100Farm list: " .. (res.listName or "") .. "|r"
  for _, it in ipairs(res.needs or {}) do lines[#lines + 1] = itemLine(it) end

  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cffffd100Plan|r"
  if #res.stops == 0 then
    lines[#lines + 1] = "No farmable place is known for these items."
  else
    lines[#lines + 1] = string.format("%d stop%s, about |cffffffff%s|r in total:", #res.stops, #res.stops == 1 and "" or "s", timeText(res))
    for i, s in ipairs(res.stops) do
      local names = {}
      for _, it in ipairs(s.items) do names[#names + 1] = it.name end
      local line
      if s.vendor then
        line = string.format("%d. Buy at %s (%s): %s", i, s.area.vendor.name, F.ZoneName(s.area), table.concat(names, ", "))
      else
        line = string.format("%d. %s: %s (%s)", i, s.area.zoneName or F.ZoneName(s.area), table.concat(names, ", "), F.Hours(s.hours))
        for _, vs in ipairs(s.area.buy or {}) do
          line = line .. string.format(", buy at %s", vs.vendor.name)
        end
      end
      lines[#lines + 1] = line
    end
  end
  for _, n in ipairs(res.noSource or {}) do
    lines[#lines + 1] = string.format("|cff9d9d9d%s: %s|r", n.name, n.vendor
      and ("buy it from " .. n.vendor.vendor.name .. " in " .. F.ZoneName(n.vendor))
      or "no farmable source known")
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dThe buttons above are the stops in the order to visit, then other places. Press Navigate for the selected one.|r"
  return lines
end

function D.Text(state, a)
  if not (state.item and state.item.name) then return "" end
  if state.mode == "npcs" then
    if not a then return "|cff9d9d9dType at least two letters of a name (vendor, trainer, quest giver or creature).|r" end
    local lines = npcLines(a)
    return table.concat(lines, "\n")
  end
  if state.mode == "lists" and not (state.result and state.result.shopping) then
    local list = state.item.list and FP.Plan.GetList(state.item.list)
    local lines = { "|cffffd100Farm list: " .. state.item.name .. "|r" }
    local needs = list and FP.Plan.Needs(false, list) or {}
    if #needs == 0 then
      lines[#lines + 1] = "This list is empty. Press the pencil at the top to add items, or use Farm Mats in a profession window or /farm need."
    elseif #FP.Plan.Needs(true, list) > 0 then
      return "|cff9d9d9dPlanning the farm list...|r"
    else
      for _, n in ipairs(needs) do
        lines[#lines + 1] = string.format("%s%s  %d/%d  |cff40ff40done|r", itemIcon(n.id), n.name, n.owned, n.target)
      end
      lines[#lines + 1] = ""
      lines[#lines + 1] = "You have everything on this list. Press the pencil to change it."
    end
    return table.concat(lines, "\n")
  end
  if state.result and state.result.shopping then
    if not a then
      return table.concat(shoppingLines(state, nil), "\n")
    end
    local lines = shoppingLines(state, a)
    return table.concat(lines, "\n")
  end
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
  elseif a.kind == "gather" then
    lines = FP.Mobs.Eligible(a) and skinLines(state, a) or gatherLines(state, a)
  elseif a.kind == "session" then lines = sessionLines(a)
  else lines = dropLines(state, a) end
  local drop = a.kind ~= "vendor" and a.kind ~= "gather" and a.kind ~= "session" or (a.kind == "gather" and FP.Mobs.Eligible(a))
  if drop then return table.concat(lines, "\n") end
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