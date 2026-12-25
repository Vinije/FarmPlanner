local _, FP = ...

-- Pure string builders for the Details panel and summary header.
local Details = {}
FP.Details = Details

local Planner = FP.Planner
local Format = FP.UIFormat

local function buildNpcLines(area)
  local npc = area.npc
  local roles = {}
  if npc.vendor then roles[#roles + 1] = "Vendor" end
  if npc.trainer then roles[#roles + 1] = "Trainer" end
  if npc.quest then roles[#roles + 1] = "Quest giver" end

  local lines = {
    "|cffffd100" .. npc.name .. "|r" .. (npc.title and ("  |cff9d9d9d<" .. npc.title .. ">|r") or ""),
  }
  if #roles > 0 then lines[#lines + 1] = "|cff4db3ff" .. table.concat(roles, ", ") .. "|r" end
  lines[#lines + 1] = string.format("%s  (%.1f, %.1f)", Format.ZoneName(area), area.x * 100, area.y * 100)

  if npc.mob then
    local levelText = (npc.lmin and npc.lmax and npc.lmin ~= npc.lmax)
      and string.format("%d-%d", npc.lmin, npc.lmax)
      or tostring(npc.level or "?")
    lines[#lines + 1] = "Level " .. levelText .. (npc.elite and " elite" or "") .. (npc.ctype and (", " .. npc.ctype) or "")
  end
  if area.distance then lines[#lines + 1] = "Distance: " .. Format.Distance(area.distance) end

  if #npc.quests > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Quests|r"
    for _, quest in ipairs(npc.quests) do
      lines[#lines + 1] = string.format("[%d] %s", quest.level, quest.name)
    end
  end
  return lines
end

local function buildVendorLines(area)
  local factionNote = area.vendor.side == "a" and "Alliance only"
    or (area.vendor.side == "h" and "Horde only" or nil)
  local lines = {
    string.format("|cff4db3ffVendor|r  |cffffffff%s|r", area.vendor.name),
    string.format("%s  (%.1f, %.1f)", Format.ZoneName(area), area.x * 100, area.y * 100),
    "Distance: " .. Format.Distance(area.distance),
    Format.StockLine(area),
  }
  if factionNote then lines[#lines + 1] = "|cff9d9d9d" .. factionNote .. "|r" end
  return lines
end

local function buildEfficiencyLines(area)
  local yieldText
  if area.discoverMode == "gold" then
    yieldText = string.format(
      "Estimated gold: |cffffd700%s per hour|r (about %.0f kills/h, %d spawns in the area)",
      FP.Session.FormatMoney(area.goldPerHour or 0), area.killsPerHour or 0, area.spawns or 0
    )
  elseif area.discoverMode == "xp" then
    yieldText = string.format(
      "Estimated XP: |cff40c0ff~%.0f XP per hour|r (about %.0f kills/h, %d spawns in the area)",
      area.xpPerHour or 0, area.killsPerHour or 0, area.spawns or 0
    )
  else
    yieldText = string.format(
      "Estimated yield: |cff40ff40~%.0f per hour|r (about %.0f kills/h, %d spawns in the area)",
      area.perHour or 0, area.killsPerHour or 0, area.spawns or 0
    )
  end

  local lines = { yieldText }
  if area.route and #area.route > 1 then
    lines[#lines + 1] = string.format("Route: loop of %d stops through the spawns (shown on the world map).", #area.route)
  end
  for _, warning in ipairs(Planner.Danger(area, FP.Compat.GetPlayerLevel())) do
    lines[#lines + 1] = "|cffff6040Warning:|r " .. warning
  end
  lines[#lines + 1] = ""
  return lines
end

local function buildDropLines(area)
  local lines = {}
  for _, warning in ipairs(Planner.Danger(area, FP.Compat.GetPlayerLevel())) do
    lines[#lines + 1] = "|cffff6040Warning:|r " .. warning
  end
  lines[#lines + 1] = area.trusted and "|cff9d9d9dBased on your recorded kills.|r"
    or (area.hasDatabase and "|cff9d9d9dBased on built-in database drop rates.|r"
    or "|cffff8040Estimate only - few or no recorded kills yet.|r")
  return lines
end

local function buildSkinLines(area)
  local lines = buildDropLines(area)
  lines[#lines] = "|cff9d9d9dBased on built-in skinning rates.|r"
  return lines
end

local function buildGatherLines(area)
  local lines = buildEfficiencyLines(area)
  if area.nearbyHard and area.maxNearbyLevel then
    local playerLevel = FP.Compat and FP.Compat.GetPlayerLevel and FP.Compat.GetPlayerLevel()
    lines[#lines + 1] = string.format(
      "|cffff6040Warning:|r mobs up to level %d nearby%s",
      area.maxNearbyLevel,
      playerLevel and string.format(" (you are %d)", playerLevel) or ""
    )
  end
  lines[#lines + 1] = string.format("|cffcc66ffGathering area|r  %s", area.zoneName or Format.ZoneName(area))
  lines[#lines + 1] = string.format("%d points in this area (about %.1f expected yield)", area.spawns, area.score)
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cffffd100Sources here:|r"

  for i = 1, math.min(#area.npcs, 4) do
    local npc = area.npcs[i]
    local extra = npc.label == "skin"
      and (", " .. Format.Level(npc) .. (npc.elite and ", elite" or "")
        .. (npc.p and npc.p < 1 and string.format(", %.1f%% per skin", npc.p * 100) or ""))
      or ""
    lines[#lines + 1] = string.format("%s x%d  |cff7f9fbf(%s%s)|r", npc.name, npc.count, npc.label or "node", extra)
  end
  if #area.npcs > 4 then
    lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #area.npcs - 4)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dNode positions come from the bundled data.|r"
  return lines
end

local function buildSessionLines(area)
  local session = area.session
  local Session = FP.Session
  local totalGold = (session.money or 0) + (session.itemValue or 0)
  local hours = (session.secs or 0) / 3600
  local function perHour(value) return hours > 0 and (value or 0) / hours or 0 end

  return {
    "|cffff8030Saved session|r  " .. (session.at and session.at > 0 and date("%Y-%m-%d %H:%M", session.at) or "?"),
    string.format("%s in %s", session.itemName or "?", Format.ZoneName(area)),
    "Time: " .. Session.FormatTime(session.secs),
    string.format("Drops: |cff40ff40%d|r  (%.1f/h)", session.target or 0, perHour(session.target)),
    string.format("XP: %d  (%d/h)", session.xp or 0, perHour(session.xp)),
    "Gold: " .. Session.FormatMoney(totalGold) .. "  (" .. Session.FormatMoney(perHour(totalGold)) .. "/h)",
    "",
    "|cff9d9d9dThis is where you farmed. The other buttons are the current best areas for the same item.|r",
  }
end

local function planTravel(area, force)
  if (FP.Nav.Precise() and not force) or not area.mapId then return nil end
  local ok, result, reason = pcall(FP.Travel.Plan, {
    name = "the area", m = area.mapId, x = area.tx or area.x, y = area.ty or area.y,
  })
  if ok and result then return result end
  return nil, tostring(ok and reason or result)
end

function Details.Eta(area)
  if FP.Nav.Precise() then return nil end
  if area.eta == nil then
    local result = planTravel(area)
    area.eta = result and FP.Travel.FormatTime(result.best.total) or false
  end
  return area.eta or nil
end

function Details.PointNavText(target)
  local Nav = FP.Nav
  local lines = {
    "|cffffd100" .. target.label .. "|r",
    Nav.ProviderName() .. " is guiding you." .. (not target.free and " The timer starts when you arrive." or ""),
  }
  if Nav.lastError then
    lines[#lines + 1] = "|cffff8040It did not take the destination: " .. Nav.lastError .. ".|r"
  end

  local failed = Nav.Precise() and Nav.GuideFailed()
  if failed then
    lines[#lines + 1] = "|cffff8040Shortest Path Forever found no walkable way (" .. failed .. "): this addon's own steps are shown instead.|r"
  end

  if Nav.Precise() and not failed then
    lines[#lines + 1] = "Follow its tracker and arrow."
  else
    local result, reason = planTravel(target.area, true)
    lines[#lines + 1] = ""
    if result then
      local allLines = FP.Travel.Lines({ best = result.best, alternatives = {} })
      for i = 1, math.min(#allLines, 8) do lines[#lines + 1] = allLines[i] end
      if #allLines > 8 then
        lines[#lines + 1] = string.format("|cff9d9d9d... %d more steps|r", #allLines - 8)
      end
    else
      lines[#lines + 1] = "|cffff8080No route: " .. tostring(reason) .. "|r"
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cff9d9d9dStraight-line steps, not walkable paths. Install Shortest Path Forever for precise navigation.|r"
  end
  return table.concat(lines, "\n")
end

function Details.NavText(state, area)
  local Nav = FP.Nav
  local item = state.item
  local stopLabel
  if area.kind == "npc" then
    stopLabel = "Go to " .. area.npc.name
  elseif area.shopping then
    if area.kind == "vendor" then
      stopLabel = "Buy at " .. area.vendor.name
    else
      local names = {}
      for _, it in ipairs(area.stopItems or area.items) do names[#names + 1] = it.name end
      stopLabel = "Farm " .. table.concat(names, ", ") .. " in " .. (area.zoneName or Format.ZoneName(area))
    end
  elseif area.kind == "vendor" then
    stopLabel = "Buy " .. (item and item.name or "the item") .. " from " .. (area.vendor and area.vendor.name or "the vendor")
  else
    stopLabel = "Farm " .. (item and item.name or "here") .. " in " .. (area.zoneName or Format.ZoneName(area))
  end

  local lines = {
    "|cff40ff40Navigating|r",
    "|cffffd100" .. stopLabel .. "|r",
    "",
    Nav.ProviderName() .. " is guiding you." .. (area.kind ~= "vendor" and area.kind ~= "npc" and " The session starts when you arrive." or ""),
  }
  if Nav.lastError then
    lines[#lines + 1] = "|cffff8040Shortest Path Forever did not take it: " .. Nav.lastError .. ".|r"
  end

  local failed = Nav.Precise() and Nav.GuideFailed()
  if failed then
    lines[#lines + 1] = "|cffff8040Shortest Path Forever found no walkable way (" .. failed .. "): this addon's own steps are shown instead.|r"
  end

  if Nav.Precise() and not failed then
    lines[#lines + 1] = "Follow its tracker and arrow."
  else
    local result, reason = planTravel(area, true)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Suggested way there|r"
    if result then
      for _, line in ipairs(FP.Travel.Lines(result)) do lines[#lines + 1] = line end
    else
      lines[#lines + 1] = "|cffff8080No route: " .. tostring(reason) .. "|r"
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cff9d9d9dThese steps use straight lines between known points, not walkable paths. For precise navigation install Shortest Path Forever (or a similar addon) and select it in Settings > General > Navigation addon.|r"
  end

  lines[#lines + 1] = ""
  if area.shopping then
    lines[#lines + 1] = "|cff40ff40Farm list plan:|r when this stop is done (everything for it is in your bags, or you closed the vendor window) the next stop is planned from where you are and navigation starts by itself."
    lines[#lines + 1] = ""
  end
  lines[#lines + 1] = "|cff9d9d9dPress the red cross to stop navigating and go back to the details.|r"
  return table.concat(lines, "\n")
end

local function formatItemIcon(itemId)
  local _, _, icon = FP.Data.GetItemInfo(itemId)
  return string.format("|T%s:14:14:0:0:64:64:5:59:5:59|t ", icon or 134400)
end

function Details.Summary(state)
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
    local list = FP.Plan.GetList(state.item.list)
    local size = list and FP.Plan.ListSize(list) or 0
    local missingCount = list and #FP.Plan.Needs(true, list) or 0
    local parts = { string.format("%d item%s", size, size == 1 and "" or "s") }
    parts[#parts + 1] = missingCount == 0 and "|cff40ff40nothing missing|r" or string.format("|cffff8040%d missing|r", missingCount)
    local extraLine = ""
    local result = state.result
    if result and result.shopping and #result.stops > 0 then
      extraLine = string.format("\n%d stop%s, ~%s\n", #result.stops, #result.stops == 1 and "" or "s", Format.Hours(result.totalHours))
    end
    local displayName = #itemName > 24 and (itemName:sub(1, 23) .. "...") or itemName
    return string.format(
      "|TInterface\\Icons\\INV_Scroll_03:18:18:0:0:64:64:5:59:5:59|t |cffffd100%s|r\n%s%s",
      displayName, table.concat(parts, "  |cff9d9d9d·|r  "), extraLine
    )
  elseif state.mode == "gold" or state.mode == "xp" then
    local scope = (state.zone and state.zone.id ~= 0) and ("in " .. state.zone.name) or "the best zones, all of them"
    return string.format("|cffffd100%s|r\n%s", itemName, scope)
  elseif state.result and state.result.shopping then
    local result = state.result
    return string.format("|cffffd100%s|r\n%d stop%s, about %s in total\n", itemName, #result.stops, #result.stops == 1 and "" or "s", Format.Hours(result.totalHours))
  elseif (state.zone and state.zone.id == 0) or not state.zone then
    local icon = (state.item and state.item.id and state.item.id > 0) and formatItemIcon(state.item.id) or ""
    local count = state.result and state.result.areas and #state.result.areas or 0
    local suffix = count > 0 and string.format(" (%d spot%s)", count, count == 1 and "" or "s") or ""
    return string.format("%s|cffffd100%s|r%s", icon, itemName, suffix)
  end
  return string.format("|cffffd100%s|r in |cffffd100%s|r", itemName, zoneName)
end

local function formatPlanTotalTime(result)
  if (result.travelHours or 0) <= 0 then return Format.Hours(result.totalHours) end
  return string.format(
    "%s (%s farming, %s travelling)",
    Format.Hours(result.totalHours),
    Format.Hours(result.farmHours or 0),
    Format.Hours(result.travelHours)
  )
end

local function buildShoppingLines(state, area)
  local result = state.result
  local lines = {}

  local freshNeeds = {}
  for _, need in ipairs(FP.Plan.Needs(false)) do freshNeeds[need.id] = need end
  for _, need in ipairs(result.needs or {}) do
    local updated = freshNeeds[need.id]
    if updated then
      need.owned, need.remaining, need.banked, need.target = updated.owned, updated.remaining, updated.banked, updated.target
    end
  end

  local function formatItemLine(item)
    local statusText = (item.remaining or 0) <= 0 and "  |cff40ff40done|r"
      or ((item.banked or 0) > 0 and string.format("  |cff40c0ff%d in bank|r", item.banked) or "")
    return string.format("%s%s  %d/%d%s", formatItemIcon(item.id), item.name, item.owned or 0, item.target or 0, statusText)
  end

  if area then
    local where = area.kind == "vendor"
      and string.format("\n%s, %s\n", area.vendor.name, Format.ZoneName(area))
      or (area.zoneName or Format.ZoneName(area))
    local heading = area.stop
      and string.format("\n|cff40ff40Stop %d of %d|r  %s\n", area.stop, #result.stops, where)
      or string.format("\n|cffffd100Alternative place|r  %s\n", where)
    lines[#lines + 1] = heading

    if area.leg then
      lines[#lines + 1] = "Distance from the previous stop (or from you): " .. Format.Distance(area.leg)
    end

    if area.kind == "vendor" then
      lines[#lines + 1] = "|cff4db3ffBuy here:|r"
      for _, item in ipairs(area.items) do
        lines[#lines + 1] = string.format("|cffffffff%s|r: buy %d", item.name, item.remaining)
      end
      lines[#lines + 1] = Format.StockLine(area)
      lines[#lines + 1] = ""
    else
      lines[#lines + 1] = "|cffffd100Farm here:|r"
      for _, item in ipairs(area.stopItems or area.items) do
        local actionVerb = item.kind == "gather" and "gather" or "kill"
        lines[#lines + 1] = string.format(
          "|cffffffff%s|r: %d needed, ~%.0f/h, about |cff40ff40%s|r (%s %s)",
          item.name, item.remaining, item.perHour, Format.Hours(item.hours), actionVerb, table.concat(item.sources, ", ")
        )
      end
      if area.stopHours then
        lines[#lines + 1] = string.format("Time at this stop: about |cffffffff%s|r (all of these drop together)", Format.Hours(area.stopHours))
      end
      if area.stop then
        local coveredEarlier = {}
        for _, item in ipairs(area.items) do
          local isAtThisStop = false
          for _, stopItem in ipairs(area.stopItems) do
            if stopItem.id == item.id then isAtThisStop = true break end
          end
          if not isAtThisStop then coveredEarlier[#coveredEarlier + 1] = item.name end
        end
        if #coveredEarlier > 0 then
          lines[#lines + 1] = "|cff9d9d9dAlso drops here, but is farmed at an earlier stop: " .. table.concat(coveredEarlier, ", ") .. ".|r"
        end
      end
      for _, warning in ipairs(Planner.Danger(area, FP.Compat.GetPlayerLevel())) do
        lines[#lines + 1] = "|cffff6040Warning:|r " .. warning
      end
      if #area.npcs > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100Mobs and nodes here:|r"
        for i = 1, math.min(#area.npcs, 4) do
          local npc = area.npcs[i]
          lines[#lines + 1] = string.format("%s x%d  |cff7f9fbf(%s)|r", npc.name, npc.count, npc.label or Format.Level(npc))
        end
        if #area.npcs > 4 then
          lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #area.npcs - 4)
        end
      end
      if area.buy then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff4db3ffAlso buy near here:|r"
        for _, vendorStop in ipairs(area.buy) do
          local names = {}
          for _, item in ipairs(vendorStop.items) do names[#names + 1] = string.format("%s x%d", item.name, item.remaining) end
          lines[#lines + 1] = string.format("%s: %s", vendorStop.vendor.name, table.concat(names, ", "))
        end
      end
      lines[#lines + 1] = ""
    end
  end

  lines[#lines + 1] = "|cffffd100TODO list: " .. (result.listName or "") .. "|r"
  for _, item in ipairs(result.needs or {}) do lines[#lines + 1] = formatItemLine(item) end

  local activeList = state.item and state.item.list and FP.Plan.GetList(state.item.list)
  local objectives = activeList and activeList.objectives or {}
  if #objectives > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Objectives:|r"
    for _, obj in ipairs(objectives) do
      local status = obj.finished and "|cff40ff40done|r" or string.format("%d/%d", obj.cur or 0, obj.req or 1)
      lines[#lines + 1] = string.format("  %s (%s)", obj.text or "", status)
    end
  end

  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cffffd100Plan|r"
  if #result.stops == 0 then
    lines[#lines + 1] = "No farmable place is known for these items."
  else
    lines[#lines + 1] = string.format("%d stop%s, about |cffffffff%s|r in total:", #result.stops, #result.stops == 1 and "" or "s", formatPlanTotalTime(result))
    for i, stop in ipairs(result.stops) do
      local names = {}
      for _, item in ipairs(stop.items) do names[#names + 1] = item.name end
      if stop.vendor then
        lines[#lines + 1] = string.format("%d. Buy at %s (%s): %s", i, stop.area.vendor.name, Format.ZoneName(stop.area), table.concat(names, ", "))
      else
        local line = string.format("%d. %s: %s (%s)", i, stop.area.zoneName or Format.ZoneName(stop.area), table.concat(names, ", "), Format.Hours(stop.hours))
        for _, vendorStop in ipairs(stop.area.buy or {}) do
          line = line .. string.format(", buy at %s", vendorStop.vendor.name)
        end
        lines[#lines + 1] = line
      end
    end
  end

  for _, missing in ipairs(result.noSource or {}) do
    local note = missing.vendor
      and ("buy it from " .. missing.vendor.vendor.name .. " in " .. Format.ZoneName(missing.vendor))
      or "no farmable source known"
    lines[#lines + 1] = string.format("|cff9d9d9d%s: %s|r", missing.name, note)

    -- If this item has no farmable drop/vendor source, check if it is craftable.
    if not missing.vendor and missing.id and FP.Plan and FP.Plan.Recipes then
      local recipes = FP.Plan.Recipes(missing.id)
      if recipes and #recipes > 0 then
        local recipe = recipes[1]
        local rNames = {}
        for _, rg in ipairs(recipe.reagents or {}) do
          local rName = FP.Data.GetItemInfo(rg.id, true) or ("item " .. rg.id)
          rNames[#rNames + 1] = string.format("%dx %s", rg.n, rName)
        end
        lines[#lines + 1] = string.format(
          "  |cffffd100Craftable (%s %d):|r %s",
          recipe.profession or "Craft", recipe.skill or 0, table.concat(rNames, ", ")
        )
        local qty = math.max(1, missing.remaining or missing.target or recipe.count or 1)
        lines[#lines + 1] = string.format(
          "  |cff00ff00/farm craft %d %s|r to add its reagents",
          qty, missing.name
        )
        if FP.Vendors and FP.Vendors.Nearest then
          local recItem = FP.Plan.FindItem("Recipe: " .. missing.name)
            or FP.Plan.FindItem("Pattern: " .. missing.name)
            or FP.Plan.FindItem("Plans: " .. missing.name)
            or FP.Plan.FindItem("Formula: " .. missing.name)
            or FP.Plan.FindItem("Schematic: " .. missing.name)
          if recItem then
            local rows = FP.Vendors.Nearest(recItem.id, 2)
            if rows and #rows > 0 then
              local vNames = {}
              for _, r in ipairs(rows) do vNames[#vNames + 1] = r.npc.name end
              lines[#lines + 1] = string.format(
                "  Buy |cffffffff%s|r from: %s",
                recItem.name, table.concat(vNames, ", ")
              )
            end
          end
        end
      end
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dThe buttons above are the stops in the order to visit, then other places. Press Navigate for the selected one.|r"
  return lines
end

local function findRecipeVendor(itemName)
  if not (FP.Vendors and FP.Vendors.Nearest and itemName) then return nil, nil end
  local recItem = FP.Plan.FindItem("Recipe: " .. itemName)
    or FP.Plan.FindItem("Pattern: " .. itemName)
    or FP.Plan.FindItem("Plans: " .. itemName)
    or FP.Plan.FindItem("Formula: " .. itemName)
    or FP.Plan.FindItem("Schematic: " .. itemName)
  if recItem then
    local rows = FP.Vendors.Nearest(recItem.id, 1)
    if rows and rows[1] then
      return recItem, rows[1]
    end
  end
  return recItem, nil
end

-- Returns an array of all craftable shortcut entries for the current view (single-item search or TODO list).
function Details.CraftInfos(state, area)
  if not (FP.Plan and FP.Plan.Recipes) then return {} end

  local infos = {}
  if state.result and state.result.shopping then
    for _, missing in ipairs(state.result.noSource or {}) do
      if not missing.vendor and missing.id then
        local recipes = FP.Plan.Recipes(missing.id)
        if recipes and #recipes > 0 then
          local recItem, bestVendor = findRecipeVendor(missing.name)
          infos[#infos + 1] = {
            itemId = missing.id,
            name = missing.name,
            qty = math.max(1, missing.remaining or missing.target or recipes[1].count or 1),
            recipe = recipes[1],
            recipeItem = recItem,
            vendor = bestVendor,
          }
        end
      end
    end
  elseif not area and state.item and state.item.id and state.item.id > 0 then
    local recipes = FP.Plan.Recipes(state.item.id)
    if recipes and #recipes > 0 then
      local recItem, bestVendor = findRecipeVendor(state.item.name)
      infos[#infos + 1] = {
        itemId = state.item.id,
        name = state.item.name,
        qty = math.max(1, recipes[1].count or 1),
        recipe = recipes[1],
        recipeItem = recItem,
        vendor = bestVendor,
      }
    end
  end
  return infos
end

-- Kept for backward compatibility: returns the first craftable shortcut entry (or nil).
function Details.CraftInfo(state, area)
  local infos = Details.CraftInfos(state, area)
  return infos[1]
end

function Details.Text(state, area)
  if not (state.item and state.item.name) then return "" end

  if state.mode == "npcs" then
    if not area then
      return "|cff9d9d9dType at least two letters of a name (vendor, trainer, quest giver or creature).|r"
    end
    return table.concat(buildNpcLines(area), "\n")
  end

  if state.mode == "lists" and not (state.result and state.result.shopping) then
    local list = state.item.list and FP.Plan.GetList(state.item.list)
    local lines = { "|cffffd100TODO list: " .. state.item.name .. "|r" }
    local needs = list and FP.Plan.Needs(false, list) or {}
    local objs = list and list.objectives or {}

    if #needs == 0 and #objs == 0 then
      lines[#lines + 1] = "This list is empty. Press the pencil at the top to add items, or Shift-click a quest/recipe."
    elseif #FP.Plan.Needs(true, list) > 0 then
      return "|cff9d9d9dPlanning the TODO list...|r"
    else
      for _, need in ipairs(needs) do
        lines[#lines + 1] = string.format("%s%s  %d/%d  |cff40ff40done|r", formatItemIcon(need.id), need.name, need.owned, need.target)
      end
      if #objs > 0 then
        if #needs > 0 then lines[#lines + 1] = "" end
        lines[#lines + 1] = "|cffffd100Objectives:|r"
        for _, obj in ipairs(objs) do
          local status = obj.finished and "|cff40ff40done|r" or string.format("%d/%d", obj.cur or 0, obj.req or 1)
          lines[#lines + 1] = string.format("  %s (%s)", obj.text or "", status)
        end
      else
        lines[#lines + 1] = ""
        lines[#lines + 1] = "You have everything on this list. Press the pencil to change it."
      end
    end
    return table.concat(lines, "\n")
  end

  if state.result and state.result.shopping then
    return table.concat(buildShoppingLines(state, area), "\n")
  end

  local isAnywhere = state.zone ~= nil and state.zone.id == 0
  if not area and state.result and state.result.pending then
    return "|cff9d9d9dSearching drops and gathering spots...|r"
  end
  if not area then
    local lines = {
      isAnywhere
        and "|cffff8080No known vendor, drop or gathering source for this item.|r"
        or "|cffff8080Nothing in this zone matches: no mob drop, node or vendor for this item (check your filters).|r"
    }
    if state.item and state.item.id and FP.Plan and FP.Plan.Recipes then
      local recipes = FP.Plan.Recipes(state.item.id)
      if recipes and #recipes > 0 then
        local recipe = recipes[1]
        local rNames = {}
        for _, rg in ipairs(recipe.reagents or {}) do
          local rName = FP.Data.GetItemInfo(rg.id, true) or ("item " .. rg.id)
          rNames[#rNames + 1] = string.format("%dx %s", rg.n, rName)
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = string.format(
          "|cffffd100Craftable (%s %d):|r %s",
          recipe.profession or "Craft", recipe.skill or 0, table.concat(rNames, ", ")
        )
        lines[#lines + 1] = string.format(
          "Use |cff00ff00/farm craft %d %s|r to add its reagents to your farm list.",
          math.max(1, recipe.count or 1), state.item.name
        )
        if FP.Vendors and FP.Vendors.Nearest then
          local recItem = FP.Plan.FindItem("Recipe: " .. state.item.name)
            or FP.Plan.FindItem("Pattern: " .. state.item.name)
            or FP.Plan.FindItem("Plans: " .. state.item.name)
            or FP.Plan.FindItem("Formula: " .. state.item.name)
            or FP.Plan.FindItem("Schematic: " .. state.item.name)
          if recItem then
            local rows = FP.Vendors.Nearest(recItem.id, 3)
            if rows and #rows > 0 then
              local vNames = {}
              for _, r in ipairs(rows) do vNames[#vNames + 1] = r.npc.name end
              lines[#lines + 1] = string.format(
                "Buy |cffffffff%s|r from: %s",
                recItem.name, table.concat(vNames, ", ")
              )
            end
          end
        end
      end
    end
    return table.concat(lines, "\n")
  end

  local lines
  if area.kind == "vendor" then
    lines = buildVendorLines(area)
  elseif area.kind == "gather" then
    lines = FP.Mobs.Eligible(area) and buildSkinLines(area) or buildGatherLines(area)
  elseif area.kind == "session" then
    lines = buildSessionLines(area)
  else
    lines = buildDropLines(area)
  end

  local isMobCardArea = (area.kind ~= "vendor" and area.kind ~= "gather" and area.kind ~= "session")
    or (area.kind == "gather" and FP.Mobs.Eligible(area))
  if isMobCardArea then
    if area.kind ~= "vendor" and not area.discoverMode and state.item.id and state.item.id > 0 then
      local compare = FP.Plan.CompareLines(state.item.id, area)
      if #compare > 0 then
        lines[#lines + 1] = ""
        for _, line in ipairs(compare) do lines[#lines + 1] = line end
      end
    end
    return table.concat(lines, "\n")
  end

  if area.kind ~= "vendor" and not area.discoverMode and state.item.id and state.item.id > 0 then
    lines[#lines + 1] = ""
    for _, line in ipairs(FP.Plan.CompareLines(state.item.id, area)) do lines[#lines + 1] = line end
  end
  lines[#lines + 1] = ""
  if state.result.pending then
    lines[#lines + 1] = "|cff9d9d9dStill searching drops and gathering spots...|r"
  else
    lines[#lines + 1] = string.format(
      "|cff9d9d9d%d vendor(s), %d drop, %d gathering area(s). Click a button above.|r",
      state.result.vendors or 0, state.result.drops or 0, state.result.gathers or 0
    )
  end
  return table.concat(lines, "\n")
end
