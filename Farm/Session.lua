local _, FP = ...

local Session = {}
FP.Session = Session

local MAX_HISTORY_ENTRIES = 100
local ARRIVAL_POLL_SEC = 0.5
local LOW_BAG_SLOTS = 2
local LOW_DURABILITY_PCT = 0.20

-- activeSession.state: nil (inactive), "pending" (traveling to area), "running", "paused"
local activeSession
local lastXP, lastXPMax = 0, 0

local function getNow()
  return GetTime()
end

local function isSecretValue(value)
  return issecretvalue and issecretvalue(value)
end

local function getDb()
  return FP.DB.Get()
end

local function printChat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end

-- ---------------------------------------------------------------------------
-- Parsing localised chat messages for loot and money
-- ---------------------------------------------------------------------------
local function formatToPattern(fmt)
  fmt = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end

local lootPatterns
local function buildLootPatterns()
  lootPatterns = {}
  local function addPattern(globalName, hasCount)
    local fmt = _G[globalName]
    if type(fmt) == "string" then
      lootPatterns[#lootPatterns + 1] = { formatToPattern(fmt), hasCount }
    end
  end
  addPattern("LOOT_ITEM_SELF_MULTIPLE", true)
  addPattern("LOOT_ITEM_PUSHED_SELF_MULTIPLE", true)
  addPattern("LOOT_ITEM_SELF", false)
  addPattern("LOOT_ITEM_PUSHED_SELF", false)
end

-- Returns itemId, count for a player loot chat message, else nil.
function Session.ParseLoot(message)
  if type(message) ~= "string" or isSecretValue(message) then return nil end
  if not lootPatterns then buildLootPatterns() end
  for _, entry in ipairs(lootPatterns) do
    local link, count = message:match(entry[1])
    if link then
      local itemId = tonumber(link:match("item:(%d+)"))
      if itemId then
        return itemId, entry[2] and tonumber(count) or 1
      end
    end
  end
  return nil
end

-- Returns copper value parsed from a money loot message.
function Session.ParseMoney(message)
  if type(message) ~= "string" or isSecretValue(message) then return 0 end
  local total = 0
  local currencyMultipliers = { GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }
  for globalName, multiplier in pairs(currencyMultipliers) do
    local fmt = _G[globalName]
    if type(fmt) == "string" then
      local amount = message:match((fmt:gsub("%%d", "(%%d+)")))
      if amount then
        total = total + tonumber(amount) * multiplier
      end
    end
  end
  return total
end

function Session.SellPrice(itemId)
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, sellPrice = pcall(C_Item.GetItemInfo, itemId)
    if ok and type(sellPrice) == "number" then return sellPrice end
  end
  local meta = _G.LootTooltipRetailItemMeta and _G.LootTooltipRetailItemMeta[itemId]
  if type(meta) == "table" and tonumber(meta.sell) then
    return tonumber(meta.sell)
  end
  return 0
end

-- ---------------------------------------------------------------------------
-- Pit-stop detection (low bag space or low durability)
-- ---------------------------------------------------------------------------
local function getFreeBagSlots()
  local getFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not getFree then return nil end

  local total = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local freeSlots, bagType = getFree(bag)
    if type(freeSlots) == "number" and (not bagType or bagType == 0) then
      total = total + freeSlots
    end
  end
  return total
end

local function getMinDurability()
  if not GetInventoryItemDurability then return nil end
  local lowest = 1
  for slot = 1, 18 do
    local curDur, maxDur = GetInventoryItemDurability(slot)
    if type(curDur) == "number" and type(maxDur) == "number" and maxDur > 0 then
      lowest = math.min(lowest, curDur / maxDur)
    end
  end
  return lowest
end

local function findNearestFriendlyVendor()
  if not (FP.Vendors and FP.VendorData and FP.VendorData.npcs) then return nil end
  local playerMap, playerX, playerY = FP.Vendors.PlayerPosition()
  local faction = FP.Compat.GetFaction()
  local sideCode = faction == "A" and "a" or (faction == "H" and "h" or nil)

  local best
  for npcId in pairs(FP.VendorData.npcs) do
    local npc = FP.Vendors.GetNpc(npcId)
    if npc and #npc.pins > 0 and (not sideCode or not npc.side or npc.side == sideCode) then
      for _, pin in ipairs(npc.pins) do
        local dist
        if playerMap then
          dist = FP.Vendors.Distance(playerMap, playerX, playerY, pin.m, pin.x, pin.y)
          if not dist and pin.m == playerMap then
            dist = math.sqrt((pin.x - playerX) ^ 2 + (pin.y - playerY) ^ 2) * 1000
          end
        end
        if dist and (not best or dist < best.distance) then
          best = { npc = npc, pin = pin, distance = dist }
        end
      end
    end
  end
  return best
end

function Session.CheckPitStop()
  if not activeSession or activeSession.state ~= "running" then return end
  if activeSession.pitStop and activeSession.pitStop.phase ~= "ready" then return end

  local freeSlots = getFreeBagSlots()
  local durability = getMinDurability()
  local isLowBags = freeSlots ~= nil and freeSlots <= LOW_BAG_SLOTS
  local isLowDurability = durability ~= nil and durability <= LOW_DURABILITY_PCT

  if not (isLowBags or isLowDurability) then
    if activeSession.pitStop and activeSession.pitStop.phase == "ready" then
      activeSession.pitStop = nil
      Session.RefreshHUD()
    end
    return
  end

  local reason = (isLowBags and isLowDurability) and "Bags full & low durability"
    or (isLowBags and (freeSlots == 0 and "Bags full" or string.format("%d bag slot%s left", freeSlots, freeSlots == 1 and "" or "s")))
    or string.format("Durability %d%%", math.floor(durability * 100 + 0.5))

  local vendor = (activeSession.pitStop and activeSession.pitStop.vendor) or findNearestFriendlyVendor()
  if not vendor then return end

  local isNew = not activeSession.pitStop
  activeSession.pitStop = { phase = "ready", why = reason, vendor = vendor }
  if isNew then
    Session.Announce(string.format(
      "%s — nearest vendor: %s (%d yd). Use Pit Stop on the HUD to pause and go.",
      reason, vendor.npc.name, math.floor(vendor.distance + 0.5)
    ))
  end
  Session.RefreshHUD()
end

function Session.StartPitStop()
  if not (activeSession and activeSession.pitStop and activeSession.pitStop.phase == "ready") then return end
  local vendor = activeSession.pitStop.vendor
  activeSession.pitStop.phase = "traveling"
  Session.Pause()
  if FP.Nav then
    local destination = {
      mapId = vendor.pin.m, x = vendor.pin.x, y = vendor.pin.y,
      tx = vendor.pin.x, ty = vendor.pin.y, kind = "vendor", vendor = vendor.npc,
    }
    FP.Nav.Go(destination, "Pit stop: " .. vendor.npc.name)
  end
  Session.RefreshHUD()
end

function Session.ReturnFromPitStop()
  if not (activeSession and activeSession.pitStop) then return end
  activeSession.pitStop.phase = "returning"
  if FP.Nav and activeSession.area then
    FP.Nav.Go(activeSession.area, string.format("Return to %s farm", activeSession.itemName or "area"))
  end
  Session.StartArrivalWatch()
  Session.RefreshHUD()
end

function Session.OnMerchantClosed()
  if activeSession and activeSession.pitStop and activeSession.pitStop.phase == "traveling" then
    activeSession.pitStop.phase = "returning"
    Session.RefreshHUD()
  end
end

-- ---------------------------------------------------------------------------
-- Session lifecycle
-- ---------------------------------------------------------------------------
local function createEmptyStats()
  return { xp = 0, money = 0, itemValue = 0, items = 0, target = 0, loot = {} }
end

function Session.Prepare(area, itemId, itemName)
  if activeSession and activeSession.state == "running" then
    Session.Stop(true, true)
  end
  local activeList = FP.Plan and FP.Plan.ActiveList and FP.Plan.ActiveList()
  activeSession = {
    state = "pending",
    area = area,
    itemId = itemId,
    itemName = itemName,
    mapId = area.mapId,
    stats = createEmptyStats(),
    questId = activeList and activeList.questId or nil,
    objectives = activeList and activeList.objectives or nil,
    elapsed = 0,
    startedAt = nil,
  }
  Session.AutoShowHUD()
  Session.StartArrivalWatch()
end

function Session.Start()
  if not activeSession or activeSession.state ~= "pending" then return end
  activeSession.state = "running"
  activeSession.startedAt = getNow()
  activeSession.wallStart = time and time() or 0
  Session.StopArrivalWatch()
  if UnitXP then
    lastXP, lastXPMax = UnitXP("player"), UnitXPMax("player")
  end
  Session.CheckPitStop()
  if FP.UI and FP.UI.frame then FP.UI.RenderDetails() end
end

function Session.StartNow(area, itemId, itemName)
  Session.Prepare(area, itemId, itemName)
  Session.Start()
  Session.RefreshHUD()
end

function Session.Elapsed()
  if not activeSession then return 0 end
  local elapsed = activeSession.elapsed
  if activeSession.state == "running" then
    elapsed = elapsed + (getNow() - activeSession.startedAt)
  end
  return elapsed
end

function Session.Pause()
  if activeSession and activeSession.state == "running" then
    activeSession.elapsed = Session.Elapsed()
    activeSession.state = "paused"
  end
end

function Session.Resume()
  if activeSession and activeSession.state == "paused" then
    activeSession.state = "running"
    activeSession.startedAt = getNow()
    if activeSession.pitStop and activeSession.pitStop.phase == "returning" then
      activeSession.pitStop = nil
      Session.StopArrivalWatch()
    end
    if UnitXP then
      lastXP, lastXPMax = UnitXP("player"), UnitXPMax("player")
    end
  end
end

function Session.State()
  return activeSession and activeSession.state or nil
end

function Session.Snapshot()
  if not activeSession then return nil end
  local secs = Session.Elapsed()
  local stats = activeSession.stats
  local totalGold = stats.money + stats.itemValue
  local hours = secs / 3600
  return {
    state = activeSession.state,
    itemName = activeSession.itemName,
    itemId = activeSession.itemId,
    mapId = activeSession.mapId,
    secs = secs,
    xp = stats.xp,
    money = stats.money,
    itemValue = stats.itemValue,
    gold = totalGold,
    items = stats.items,
    target = stats.target,
    xpPerHour = hours > 0 and stats.xp / hours or 0,
    goldPerHour = hours > 0 and totalGold / hours or 0,
    targetPerHour = hours > 0 and stats.target / hours or 0,
  }
end

function Session.PackArea(area)
  if not area then return nil end
  local packed = {
    mapId = area.mapId, x = area.x, y = area.y, rx = area.rx, ry = area.ry,
    tx = area.tx, ty = area.ty, kind = area.kind, route = {},
  }
  for i, point in ipairs(area.route or {}) do
    packed.route[i] = { x = point.x, y = point.y }
  end
  return packed
end

function Session.Stop(silent, keepNav)
  if not activeSession then return nil end
  local snapshot = Session.Snapshot()
  local wasStarted = activeSession.startedAt ~= nil or activeSession.elapsed > 0
  local area = activeSession.area
  Session.StopArrivalWatch()
  activeSession = nil

  if not keepNav then
    if FP.Follow then FP.Follow.Stop() end
    if FP.Nav then FP.Nav.Cancel() end
    if FP.Map then FP.Map.ClearWaypoint() end
  end

  if wasStarted and snapshot.secs > 0 then
    local db = getDb()
    db.sessions = db.sessions or {}
    db.sessions[#db.sessions + 1] = {
      at = time and time() or 0,
      secs = math.floor(snapshot.secs),
      xp = snapshot.xp,
      money = snapshot.money,
      itemValue = snapshot.itemValue,
      items = snapshot.items,
      target = snapshot.target,
      itemId = snapshot.itemId,
      itemName = snapshot.itemName,
      mapId = snapshot.mapId,
      area = Session.PackArea(area),
    }
    while #db.sessions > MAX_HISTORY_ENTRIES do
      table.remove(db.sessions, 1)
    end
    if FP.History then FP.History.Refresh() end
    if not silent then Session.PrintSummary(snapshot) end
  end

  Session.RefreshHUD()
  if FP.UI and FP.UI.frame then FP.UI.RenderDetails() end
  return snapshot
end

-- ---------------------------------------------------------------------------
-- Data collection events
-- ---------------------------------------------------------------------------
function Session.OnLoot(message)
  if not activeSession or activeSession.state ~= "running" then return end
  local itemId, count = Session.ParseLoot(message)
  if not itemId then return end

  local stats = activeSession.stats
  stats.items = stats.items + count
  stats.loot[itemId] = (stats.loot[itemId] or 0) + count
  stats.itemValue = stats.itemValue + Session.SellPrice(itemId) * count
  if itemId == activeSession.itemId then
    stats.target = stats.target + count
  end

  local targetGoal = FP.Plan and FP.Plan.NeedTarget(itemId)
  if targetGoal then
    local owned = FP.Plan.OwnedCount(itemId)
    if owned >= targetGoal and (owned - count) < targetGoal then
      local name = (itemId == activeSession.itemId and activeSession.itemName)
        or FP.Data.GetItemInfo(itemId, true)
        or ("item " .. itemId)
      Session.Announce(string.format(
        "Farm list goal reached: %s (%d/%d)! Use /farm list to check remaining items.",
        name, owned, targetGoal
      ))
    end
  end
end

function Session.OnMoney(message)
  if not activeSession or activeSession.state ~= "running" then return end
  activeSession.stats.money = activeSession.stats.money + Session.ParseMoney(message)
end

local pendingQuestXP, pendingQuestXPTime = 0, 0
function Session.OnQuestTurnedIn(xpReward)
  if type(xpReward) ~= "number" or xpReward <= 0 or getDb().countQuestXP then return end
  pendingQuestXP = xpReward
  pendingQuestXPTime = GetTime and GetTime() or 0
end

function Session.OnXP(xp, xpMax)
  if not xp or not xpMax or isSecretValue(xp) or isSecretValue(xpMax) then return end
  if activeSession and activeSession.state == "running" then
    local gained = xp - lastXP
    if gained < 0 then
      gained = (lastXPMax - lastXP) + xp
    end
    if pendingQuestXP > 0 then
      if (GetTime and GetTime() or 0) - pendingQuestXPTime <= 10 then
        local skipped = math.min(gained, pendingQuestXP)
        gained, pendingQuestXP = gained - skipped, pendingQuestXP - skipped
      else
        pendingQuestXP = 0
      end
    end
    if gained > 0 then
      activeSession.stats.xp = activeSession.stats.xp + gained
    end
  end
  lastXP, lastXPMax = xp, xpMax
end

-- ---------------------------------------------------------------------------
-- Arrival detection
-- ---------------------------------------------------------------------------
local AUTO_START_YARDS = 70

local function distanceYardsToArea(area)
  if not (area and FP.Vendors and FP.Vendors.PlayerPosition) then return nil end
  local mapId, px, py = FP.Vendors.PlayerPosition()
  if not mapId or mapId ~= area.mapId then return nil end

  local tx = area.tx or area.x
  local ty = area.ty or area.y
  if not (tx and ty) then return nil end

  if FP.Vendors.Distance then
    local dist = FP.Vendors.Distance(mapId, px, py, area.mapId, tx, ty)
    if dist then return dist end
  end

  -- Fallback approximation in yards when world distance helper is unavailable
  local ZONE_ASPECT = 1.5
  return math.sqrt(((px - tx) * ZONE_ASPECT) ^ 2 + (py - ty) ^ 2) * 1000
end

function Session.HasArrived(area, maxYards)
  if not (area and FP.Vendors) then return false end
  local mapId, x, y = FP.Vendors.PlayerPosition()
  if not mapId or mapId ~= area.mapId then return false end

  local dist = distanceYardsToArea(area)
  if dist and dist <= (maxYards or AUTO_START_YARDS) then
    return true
  end

  if area.rx and area.ry and area.rx > 0 and area.ry > 0 then
    local dx, dy = (x - area.x) / area.rx, (y - area.y) / area.ry
    return dx * dx + dy * dy <= 1
  end
  return false
end

local arrivalTicker
function Session.StartArrivalWatch()
  Session.StopArrivalWatch()
  if not (C_Timer and C_Timer.NewTicker) then return end
  arrivalTicker = C_Timer.NewTicker(ARRIVAL_POLL_SEC, function()
    if not activeSession then return end
    local area = activeSession.area
    local isVendor = area and area.kind == "vendor"
    local autoStart = getDb().autoStartSession ~= false -- default ON

    if activeSession.state == "pending" and not isVendor and autoStart and Session.HasArrived(area, AUTO_START_YARDS) then
      Session.Start()
      Session.Announce("arrived within 70 yd, timer started.")
    elseif activeSession.state == "paused"
      and activeSession.pitStop
      and activeSession.pitStop.phase == "returning"
      and Session.HasArrived(activeSession.area)
    then
      Session.Resume()
      Session.Announce("back at farming area, timer resumed.")
      Session.RefreshHUD()
    end
  end)
end

function Session.StopArrivalWatch()
  if arrivalTicker then
    arrivalTicker:Cancel()
    arrivalTicker = nil
  end
end

-- ---------------------------------------------------------------------------
-- Formatting & Announcements
-- ---------------------------------------------------------------------------
function Session.FormatMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local isNegative = copper < 0
  if isNegative then copper = -copper end
  local gold = math.floor(copper / 10000)
  local silver = math.floor(copper / 100) % 100
  local remCopper = copper % 100
  local formatted = string.format("|cffffd700%dg|r |cffc7c7cf%02ds|r |cffeda55f%02dc|r", gold, silver, remCopper)
  return isNegative and ("-" .. formatted) or formatted
end

function Session.FormatTime(seconds)
  seconds = math.floor(seconds or 0)
  local hours = math.floor(seconds / 3600)
  local minutes = math.floor(seconds / 60) % 60
  local remSeconds = seconds % 60
  if hours > 0 then
    return string.format("%d:%02d:%02d", hours, minutes, remSeconds)
  end
  return string.format("%02d:%02d", minutes, remSeconds)
end

function Session.Announce(message)
  printChat(message)
end

function Session.PrintSummary(snapshot)
  printChat(string.format(
    "session over: %s, %s xp, %s (loot %s + items %s), %d items (%d x %s).",
    Session.FormatTime(snapshot.secs),
    BreakUpLargeNumbers and BreakUpLargeNumbers(snapshot.xp) or snapshot.xp,
    Session.FormatMoney(snapshot.gold),
    Session.FormatMoney(snapshot.money),
    Session.FormatMoney(snapshot.itemValue),
    snapshot.items,
    snapshot.target,
    snapshot.itemName or "target"
  ))
end

function Session.PrintHistory(limit)
  local history = getDb().sessions or {}
  if #history == 0 then
    printChat("no sessions recorded yet.")
    return
  end
  for i = math.max(1, #history - (limit or 5) + 1), #history do
    local entry = history[i]
    printChat(string.format(
      "%s - %s: %s, %d xp, %s, %d x %s",
      entry.at and entry.at > 0 and date("%Y-%m-%d %H:%M", entry.at) or "?",
      entry.itemName or "?",
      Session.FormatTime(entry.secs),
      entry.xp,
      Session.FormatMoney(entry.money + entry.itemValue),
      entry.target or 0,
      entry.itemName or "?"
    ))
  end
end

-- ---------------------------------------------------------------------------
-- HUD Frame
-- ---------------------------------------------------------------------------
local hudFrame

local function buildHUD()
  local frame = CreateFrame("Frame", "FarmPlannerHUD", UIParent, "BackdropTemplate")
  hudFrame = frame
  frame:SetSize(250, 168)
  frame:SetFrameStrata("HIGH")
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    getDb().hudPos = { point, relPoint, x, y }
  end)
  frame:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    tile = true, tileSize = 16,
  })
  frame:SetBackdropColor(0.05, 0.05, 0.05, 0.85)
  FP.Widgets.GoldFrame(frame, true)

  local savedPos = getDb().hudPos
  frame:ClearAllPoints()
  if savedPos then
    frame:SetPoint(savedPos[1], UIParent, savedPos[2], savedPos[3], savedPos[4])
  else
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80)
  end

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 10, -8)
  frame.title:SetPoint("TOPRIGHT", -26, -8)
  frame.title:SetJustifyH("LEFT")

  frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.text:SetPoint("TOPLEFT", 10, -28)
  frame.text:SetSize(232, 100)
  frame.text:SetJustifyH("LEFT")
  frame.text:SetJustifyV("TOP")
  frame.text:SetSpacing(3)

  FP.Widgets.CloseButton(frame, -4, -4, 20, function() Session.ShowHUD(false) end, "Hide this window")

  local function createActionButton(label, offsetX, onClick)
    local button = FP.Widgets.NewButton(frame)
    button:SetSize(72, 22)
    button:SetPoint("BOTTOMLEFT", offsetX, 8)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
  end

  frame.primary = createActionButton("Pause", 8, function()
    local state = Session.State()
    if state == "running" then Session.Pause()
    elseif state == "paused" then Session.Resume()
    elseif state == "pending" then Session.Start() end
    Session.RefreshHUD()
  end)

  frame.stop = createActionButton("Stop", 90, function()
    local target = FP.Nav and FP.Nav.target
    if not Session.State() and target and target.free then
      FP.Nav.Cancel()
      FP.Map.ClearWaypoint()
      Session.RefreshHUD()
    else
      Session.Stop()
    end
  end)

  frame.hide = createActionButton("Hide", 172, function() Session.ShowHUD(false) end)

  frame.pitstop = FP.Widgets.NewButton(frame)
  frame.pitstop:SetSize(234, 22)
  frame.pitstop:SetPoint("BOTTOMLEFT", 8, 8)
  frame.pitstop:SetScript("OnClick", function()
    if not (activeSession and activeSession.pitStop) then return end
    if activeSession.pitStop.phase == "ready" then
      Session.StartPitStop()
    else
      Session.ReturnFromPitStop()
    end
  end)
  frame.pitstop:Hide()

  local elapsed = 0
  frame:SetScript("OnUpdate", function(_, deltaSeconds)
    elapsed = elapsed + deltaSeconds
    if elapsed < 0.5 then return end
    elapsed = 0
    Session.RefreshHUD()
  end)
  frame:Hide()
end

function Session.RefreshHUD()
  if not hudFrame or not hudFrame:IsShown() then return end
  local snapshot = Session.Snapshot()
  local navTarget = FP.Nav and FP.Nav.target

  if not snapshot and navTarget and navTarget.free then
    if Session.HasArrived({ mapId = navTarget.area.mapId, x = navTarget.area.x, y = navTarget.area.y, rx = 0.012, ry = 0.018 }) then
      FP.Nav.Cancel()
      FP.Map.ClearWaypoint()
      printChat("you have arrived at " .. navTarget.label .. ".")
    else
      hudFrame.title:SetText("Navigating")
      hudFrame.text:SetText(FP.Details.PointNavText(navTarget))
      hudFrame.primary:Hide()
      hudFrame.pitstop:Hide()
      hudFrame.stop:Show()
      hudFrame.stop:SetText("Stop")
      hudFrame:SetWidth(310)
      hudFrame.text:SetWidth(292)
      local height = hudFrame.text:GetStringHeight()
      hudFrame:SetHeight(type(height) == "number" and math.min(420, math.max(110, height + 74)) or 200)
      return
    end
  end

  hudFrame:SetWidth(250)
  hudFrame.text:SetWidth(232)
  hudFrame:SetHeight(168)

  if not snapshot then
    hudFrame.title:SetText("Farming session")
    hudFrame.text:SetText("No active session.\nPick an area and press Navigate (the session starts when you arrive), or press Start session in the window.")
    hudFrame.primary:Hide()
    hudFrame.pitstop:Hide()
    hudFrame.stop:Hide()
    return
  end

  hudFrame.primary:Show()
  hudFrame.stop:Show()
  hudFrame.title:SetText(snapshot.itemName or "Farming")

  if snapshot.state == "pending" then
    hudFrame.primary:SetText("Start now")
    hudFrame.stop:SetText("Cancel")
    if navTarget and not navTarget.free and navTarget.label and activeSession and navTarget.area == activeSession.area then
      hudFrame.text:SetText(FP.Details.PointNavText(navTarget))
      hudFrame:SetWidth(310)
      hudFrame.text:SetWidth(292)
      local height = hudFrame.text:GetStringHeight()
      hudFrame:SetHeight(type(height) == "number" and math.min(420, math.max(110, height + 74)) or 200)
    else
      hudFrame.text:SetText("Heading to the farming area.\nThe timer starts when you arrive.")
    end
    return
  end

  hudFrame.primary:SetText(snapshot.state == "paused" and "Resume" or "Pause")
  hudFrame.stop:SetText("Stop")

  local pitStop = activeSession and activeSession.pitStop
  if pitStop then
    hudFrame:SetHeight(196)
    hudFrame.primary:ClearAllPoints()
    hudFrame.primary:SetPoint("BOTTOMLEFT", 8, 34)
    hudFrame.stop:ClearAllPoints()
    hudFrame.stop:SetPoint("BOTTOMLEFT", 90, 34)
    hudFrame.hide:ClearAllPoints()
    hudFrame.hide:SetPoint("BOTTOMLEFT", 172, 34)
    hudFrame.pitstop:Show()
    if pitStop.phase == "ready" then
      hudFrame.pitstop:SetText(string.format("|cffffd700Pit Stop:|r %s (%d yd)", pitStop.vendor.npc.name, math.floor(pitStop.vendor.distance + 0.5)))
    elseif pitStop.phase == "traveling" then
      hudFrame.pitstop:SetText("|cff40ff40Return to Farm Loop|r")
    else
      hudFrame.pitstop:SetText("|cff80c0ffHeading back to farm...|r")
    end
  else
    hudFrame:SetHeight(168)
    hudFrame.primary:ClearAllPoints()
    hudFrame.primary:SetPoint("BOTTOMLEFT", 8, 8)
    hudFrame.stop:ClearAllPoints()
    hudFrame.stop:SetPoint("BOTTOMLEFT", 90, 8)
    hudFrame.hide:ClearAllPoints()
    hudFrame.hide:SetPoint("BOTTOMLEFT", 172, 8)
    hudFrame.pitstop:Hide()
  end

  local goal = snapshot.itemId and FP.Plan and FP.Plan.NeedTarget(snapshot.itemId)
  local targetLine = goal
    and string.format("%s: |cff40ff40%d / %d|r  (%.1f/h)", snapshot.itemName or "Target", FP.Plan.OwnedCount(snapshot.itemId), goal, snapshot.targetPerHour)
    or string.format("%s: |cff40ff40%d|r  (%.1f/h)", snapshot.itemName or "Target", snapshot.target, snapshot.targetPerHour)

  local lines = {
    string.format("Time: |cffffffff%s|r%s", Session.FormatTime(snapshot.secs), snapshot.state == "paused" and "  |cffff8040(paused)|r" or ""),
    targetLine,
    string.format("Items looted: |cffffffff%d|r", snapshot.items),
    string.format("XP: |cffffffff%d|r  (%d/h)", snapshot.xp, snapshot.xpPerHour),
    string.format("Gold: %s  (%s/h)", Session.FormatMoney(snapshot.gold), Session.FormatMoney(snapshot.goldPerHour)),
    string.format("|cff9d9d9dcoin %s + vendor value %s|r", Session.FormatMoney(snapshot.money), Session.FormatMoney(snapshot.itemValue)),
  }
  if activeSession and activeSession.objectives and #activeSession.objectives > 0 then
    lines[#lines + 1] = "|cffffd100Objectives:|r"
    for _, obj in ipairs(activeSession.objectives) do
      local status = obj.finished and "|cff40ff40done|r" or string.format("%d/%d", obj.cur or 0, obj.req or 1)
      lines[#lines + 1] = string.format("  %s (%s)", obj.text or "", status)
    end
  end
  if pitStop then
    lines[#lines + 1] = string.format("|cffff8040Alert: %s|r", pitStop.why)
  end
  hudFrame.text:SetText(table.concat(lines, "\n"))
end

function Session.ShowHUD(show)
  if not hudFrame then buildHUD() end
  getDb().hudHidden = not show
  if show then hudFrame:Show() else hudFrame:Hide() end
  Session.RefreshHUD()
end

Session.HUD_MODES = { "when a session starts", "always", "never" }

function Session.HudMode()
  return getDb().hudMode or 1
end

function Session.AutoShowHUD()
  if Session.HudMode() ~= 3 then Session.ShowHUD(true) end
end

function Session.ToggleHUD()
  if not hudFrame then buildHUD() end
  Session.ShowHUD(not hudFrame:IsShown())
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("CHAT_MSG_LOOT")
eventFrame:RegisterEvent("CHAT_MSG_MONEY")
eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_TURNED_IN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
eventFrame:RegisterEvent("MERCHANT_CLOSED")
pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_LOG_UPDATE")
eventFrame:SetScript("OnEvent", function(_, event, message, xpReward)
  if event == "QUEST_LOG_UPDATE" then
    if activeSession and activeSession.questId and _G.C_QuestLog and _G.C_QuestLog.GetQuestObjectives then
      local ok, list = pcall(_G.C_QuestLog.GetQuestObjectives, activeSession.questId)
      if ok and type(list) == "table" then
        local refreshed = {}
        for _, obj in ipairs(list) do
          refreshed[#refreshed + 1] = {
            text = obj.text or "",
            kind = obj.type or "event",
            cur = obj.numFulfilled or 0,
            req = obj.numRequired or 1,
            finished = obj.finished and true or false,
          }
        end
        activeSession.objectives = refreshed
        local activeList = FP.Plan and FP.Plan.ActiveList and FP.Plan.ActiveList()
        if activeList and activeList.questId == activeSession.questId then
          activeList.objectives = refreshed
        end
        Session.RefreshHUD()
        if FP.UI and FP.UI.RefreshProgress then FP.UI.RefreshProgress() end
      end
    end
  elseif event == "QUEST_TURNED_IN" then
    Session.OnQuestTurnedIn(xpReward)
  elseif event == "CHAT_MSG_LOOT" then
    Session.OnLoot(message)
  elseif event == "CHAT_MSG_MONEY" then
    Session.OnMoney(message)
  elseif event == "BAG_UPDATE_DELAYED" or event == "UPDATE_INVENTORY_DURABILITY" then
    Session.CheckPitStop()
    if event == "BAG_UPDATE_DELAYED" and FP.Follow then FP.Follow.Check() end
    if event == "BAG_UPDATE_DELAYED" and FP.UI and FP.UI.RefreshProgress then FP.UI.RefreshProgress() end
  elseif event == "MERCHANT_CLOSED" then
    Session.OnMerchantClosed()
    if FP.Follow then FP.Follow.Check(true) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if Session.HudMode() == 2 then Session.ShowHUD(true) end
  elseif UnitXP then
    Session.OnXP(UnitXP("player"), UnitXPMax("player"))
  end
end)

function Session.SetObjectives(objectives)
  if activeSession then
    activeSession.objectives = objectives
    Session.RefreshHUD()
  end
end
