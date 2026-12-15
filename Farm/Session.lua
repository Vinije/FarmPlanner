local ADDON, FP = ...

local S = {}
FP.Session = S

local MAX_HISTORY = 100
local ARRIVAL_POLL = 0.5

-- state: nil (nothing), "pending" (walking to the area), "running", "paused"
local cur
local lastXP, lastXPMax = 0, 0

local function now() return GetTime() end

local function secret(v)
  return issecretvalue and issecretvalue(v)
end

local function db()
  return FP.DB.Get()
end

-- ---------------------------------------------------------------------------
-- Parsing chat messages with the client's own (localised) format strings.
-- ---------------------------------------------------------------------------
local function toPattern(fmt)
  fmt = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end

local lootPatterns
local function buildPatterns()
  lootPatterns = {}
  local function add(name, hasCount)
    local fmt = _G[name]
    if type(fmt) == "string" then lootPatterns[#lootPatterns + 1] = { toPattern(fmt), hasCount } end
  end
  add("LOOT_ITEM_SELF_MULTIPLE", true)
  add("LOOT_ITEM_PUSHED_SELF_MULTIPLE", true)
  add("LOOT_ITEM_SELF", false)
  add("LOOT_ITEM_PUSHED_SELF", false)
end

-- Returns itemId, count for a message about the player's own loot, else nil.
function S.ParseLoot(msg)
  if type(msg) ~= "string" or secret(msg) then return nil end
  if not lootPatterns then buildPatterns() end
  for _, p in ipairs(lootPatterns) do
    local link, count = msg:match(p[1])
    if link then
      local id = tonumber(link:match("item:(%d+)"))
      if id then return id, p[2] and tonumber(count) or 1 end
    end
  end
  return nil
end

-- Copper in a "You loot 1 Gold 2 Silver" style message.
function S.ParseMoney(msg)
  if type(msg) ~= "string" or secret(msg) then return 0 end
  local total = 0
  for name, mult in pairs({ GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }) do
    local fmt = _G[name]
    if type(fmt) == "string" then
      local n = msg:match((fmt:gsub("%%d", "(%%d+)")))
      if n then total = total + tonumber(n) * mult end
    end
  end
  return total
end

function S.SellPrice(itemId)
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(C_Item.GetItemInfo, itemId)
    if ok and type(sell) == "number" then return sell end
  end
  local meta = _G.LootTooltipRetailItemMeta and _G.LootTooltipRetailItemMeta[itemId]
  if type(meta) == "table" and tonumber(meta.sell) then return tonumber(meta.sell) end
  return 0
end

-- ---------------------------------------------------------------------------
-- Pit-stop detection (low bag space or low gear durability during a session)
-- ---------------------------------------------------------------------------
local LOW_BAG_SLOTS = 2
local LOW_DURABILITY = 0.20

local function freeBagSlots()
  local getFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not getFree then return nil end
  local total = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local free, bagType = getFree(bag)
    -- bagType == 0 (or nil) is a normal general-purpose bag, ignoring quivers/ammo/herb bags
    if type(free) == "number" and (not bagType or bagType == 0) then
      total = total + free
    end
  end
  return total
end

local function minDurability()
  if not GetInventoryItemDurability then return nil end
  local lowest = 1
  for slot = 1, 18 do
    local curDur, maxDur = GetInventoryItemDurability(slot)
    if type(curDur) == "number" and type(maxDur) == "number" and maxDur > 0 then
      local pct = curDur / maxDur
      if pct < lowest then lowest = pct end
    end
  end
  return lowest
end

local function nearestFriendlyVendor()
  if not (FP.Vendors and FP.VendorData and FP.VendorData.npcs) then return nil end
  local pm, px, py = FP.Vendors.PlayerPosition()
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local mine = faction == "Alliance" and "a" or (faction == "Horde" and "h" or nil)

  local best
  for npcId in pairs(FP.VendorData.npcs) do
    local npc = FP.Vendors.GetNpc(npcId)
    if npc and #npc.pins > 0 and (not mine or not npc.side or npc.side == mine) then
      for _, pin in ipairs(npc.pins) do
        local d
        if pm then
          if pin.m == pm then
            d = FP.Vendors.Distance(pm, px, py, pin.m, pin.x, pin.y)
              or math.sqrt((pin.x - px) ^ 2 + (pin.y - py) ^ 2) * 1000
          else
            d = FP.Vendors.Distance(pm, px, py, pin.m, pin.x, pin.y)
          end
        end
        if d and (not best or d < best.distance) then
          best = { npc = npc, pin = pin, distance = d }
        end
      end
    end
  end
  return best
end

function S.CheckPitStop()
  if not cur or cur.state ~= "running" then return end
  if cur.pitStop and cur.pitStop.phase ~= "ready" then return end

  local slots = freeBagSlots()
  local dur = minDurability()
  local lowBags = slots ~= nil and slots <= LOW_BAG_SLOTS
  local lowGear = dur ~= nil and dur <= LOW_DURABILITY

  if not (lowBags or lowGear) then
    if cur.pitStop and cur.pitStop.phase == "ready" then
      cur.pitStop = nil
      S.RefreshHUD()
    end
    return
  end

  local why = (lowBags and lowGear) and "Bags full & low durability"
    or (lowBags and (slots == 0 and "Bags full" or string.format("%d bag slot%s left", slots, slots == 1 and "" or "s")))
    or string.format("Durability %d%%", math.floor(dur * 100 + 0.5))

  local v = (cur.pitStop and cur.pitStop.vendor) or nearestFriendlyVendor()
  if not v then return end

  local isNew = not cur.pitStop
  cur.pitStop = { phase = "ready", why = why, vendor = v }
  if isNew then
    S.Announce(string.format("%s — nearest vendor: %s (%d yd). Use Pit Stop on the HUD to pause and go.",
      why, v.npc.name, math.floor(v.distance + 0.5)))
  end
  S.RefreshHUD()
end

function S.StartPitStop()
  if not (cur and cur.pitStop and cur.pitStop.phase == "ready") then return end
  local v = cur.pitStop.vendor
  cur.pitStop.phase = "traveling"
  S.Pause()
  if FP.Nav then
    local dest = { mapId = v.pin.m, x = v.pin.x, y = v.pin.y, tx = v.pin.x, ty = v.pin.y, kind = "vendor", vendor = v.npc }
    FP.Nav.Go(dest, "Pit stop: " .. v.npc.name)
  end
  S.RefreshHUD()
end

function S.ReturnFromPitStop()
  if not (cur and cur.pitStop) then return end
  cur.pitStop.phase = "returning"
  if FP.Nav and cur.area then
    local title = string.format("Return to %s farm", cur.itemName or "area")
    FP.Nav.Go(cur.area, title)
  end
  S.StartArrivalWatch()
  S.RefreshHUD()
end

function S.OnMerchantClosed()
  if cur and cur.pitStop and cur.pitStop.phase == "traveling" then
    cur.pitStop.phase = "returning"
    S.RefreshHUD()
  end
end

-- ---------------------------------------------------------------------------
-- Session lifecycle
-- ---------------------------------------------------------------------------
local function newStats()
  return { xp = 0, money = 0, itemValue = 0, items = 0, target = 0, loot = {} }
end

-- Called when the player starts navigating to a farming area; the timer starts on arrival.
function S.Prepare(area, itemId, itemName)
  if cur and cur.state == "running" then S.Stop(true, true) end
  cur = {
    state = "pending", area = area, itemId = itemId, itemName = itemName, mapId = area.mapId,
    stats = newStats(), elapsed = 0, startedAt = nil,
  }
  S.AutoShowHUD()
  S.StartArrivalWatch()
end

function S.Start()
  if not cur or cur.state ~= "pending" then return end
  cur.state, cur.startedAt = "running", now()
  cur.wallStart = time and time() or 0
  S.StopArrivalWatch()
  if UnitXP then lastXP, lastXPMax = UnitXP("player"), UnitXPMax("player") end
  S.CheckPitStop()
  if FP.UI and FP.UI.frame then FP.UI.RenderDetails() end
end

-- Starts a session at once (the player is already at the area, or wants to count from now).
function S.StartNow(area, itemId, itemName)
  S.Prepare(area, itemId, itemName)
  S.Start()
  S.RefreshHUD()
end

function S.Elapsed()
  if not cur then return 0 end
  local e = cur.elapsed
  if cur.state == "running" then e = e + (now() - cur.startedAt) end
  return e
end

function S.Pause()
  if cur and cur.state == "running" then
    cur.elapsed = S.Elapsed()
    cur.state = "paused"
  end
end

function S.Resume()
  if cur and cur.state == "paused" then
    cur.state, cur.startedAt = "running", now()
    if cur.pitStop and cur.pitStop.phase == "returning" then
      cur.pitStop = nil
      S.StopArrivalWatch()
    end
    if UnitXP then lastXP, lastXPMax = UnitXP("player"), UnitXPMax("player") end
  end
end

function S.State()
  return cur and cur.state or nil
end

function S.Snapshot()
  if not cur then return nil end
  local secs = S.Elapsed()
  local st = cur.stats
  local gold = st.money + st.itemValue
  local hours = secs / 3600
  return {
    state = cur.state, itemName = cur.itemName, itemId = cur.itemId, mapId = cur.mapId, secs = secs,
    xp = st.xp, money = st.money, itemValue = st.itemValue, gold = gold, items = st.items, target = st.target,
    xpPerHour = hours > 0 and st.xp / hours or 0,
    goldPerHour = hours > 0 and gold / hours or 0,
    targetPerHour = hours > 0 and st.target / hours or 0,
  }
end

-- The part of an area worth keeping in the history: where it was, so it can be shown and navigated to again.
function S.PackArea(a)
  if not a then return nil end
  local out = { mapId = a.mapId, x = a.x, y = a.y, rx = a.rx, ry = a.ry, tx = a.tx, ty = a.ty, kind = a.kind, route = {} }
  for i, p in ipairs(a.route or {}) do out.route[i] = { x = p.x, y = p.y } end
  return out
end

-- Ends the session, stores it in the history and returns the final numbers. Unless keepNav is set, the navigation that
-- was guiding you to the area (Shortest Path Forever, TomTom or the map pin) is cancelled with it.
function S.Stop(silent, keepNav)
  if not cur then return nil end
  local snap = S.Snapshot()
  local wasStarted = cur.startedAt ~= nil or cur.elapsed > 0
  local area = cur.area
  S.StopArrivalWatch()
  cur = nil
  if not keepNav then
    if FP.Follow then FP.Follow.Stop() end
    if FP.Nav then FP.Nav.Cancel() end
    if FP.Map then FP.Map.ClearWaypoint() end
  end
  if wasStarted and snap.secs > 0 then
    local d = db()
    d.sessions = d.sessions or {}
    d.sessions[#d.sessions + 1] = {
      at = time and time() or 0, secs = math.floor(snap.secs), xp = snap.xp, money = snap.money,
      itemValue = snap.itemValue, items = snap.items, target = snap.target,
      itemId = snap.itemId, itemName = snap.itemName, mapId = snap.mapId, area = S.PackArea(area),
    }
    while #d.sessions > MAX_HISTORY do table.remove(d.sessions, 1) end
    if FP.History then FP.History.Refresh() end
    if not silent then S.PrintSummary(snap) end
  end
  S.RefreshHUD()
  if FP.UI and FP.UI.frame then FP.UI.RenderDetails() end
  return snap
end

-- ---------------------------------------------------------------------------
-- Collecting data
-- ---------------------------------------------------------------------------
function S.OnLoot(msg)
  if not cur or cur.state ~= "running" then return end
  local id, count = S.ParseLoot(msg)
  if not id then return end
  local st = cur.stats
  st.items = st.items + count
  st.loot[id] = (st.loot[id] or 0) + count
  st.itemValue = st.itemValue + S.SellPrice(id) * count
  if id == cur.itemId then st.target = st.target + count end
  local targetGoal = FP.Plan and FP.Plan.NeedTarget(id)
  if targetGoal then
    local owned = FP.Plan.OwnedCount(id)
    if owned >= targetGoal and (owned - count) < targetGoal then
      local name = (id == cur.itemId and cur.itemName) or FP.Data.GetItemInfo(id, true) or ("item " .. id)
      S.Announce(string.format("Farm list goal reached: %s (%d/%d)! Use /farm list to check remaining items.", name, owned, targetGoal))
    end
  end
end

function S.OnMoney(msg)
  if not cur or cur.state ~= "running" then return end
  cur.stats.money = cur.stats.money + S.ParseMoney(msg)
end

-- Quest turn-ins announce their XP reward; it is taken off the next XP bar change(s) unless the player wants it.
local questXP, questXPAt = 0, 0
function S.OnQuestTurnedIn(xpReward)
  if type(xpReward) ~= "number" or xpReward <= 0 or db().countQuestXP then return end
  questXP, questXPAt = xpReward, GetTime and GetTime() or 0
end

-- Experience is the change of the XP bar; a level-up wraps the bar around.
function S.OnXP(xp, xpMax)
  if not xp or not xpMax or secret(xp) or secret(xpMax) then return end
  if cur and cur.state == "running" then
    local gained = xp - lastXP
    if gained < 0 then gained = (lastXPMax - lastXP) + xp end
    if questXP > 0 then
      if (GetTime and GetTime() or 0) - questXPAt <= 10 then
        local skip = math.min(gained, questXP)
        gained, questXP = gained - skip, questXP - skip
      else
        questXP = 0
      end
    end
    if gained > 0 then cur.stats.xp = cur.stats.xp + gained end
  end
  lastXP, lastXPMax = xp, xpMax
end

-- ---------------------------------------------------------------------------
-- Arrival detection
-- ---------------------------------------------------------------------------
function S.HasArrived(area)
  if not FP.Vendors then return false end
  local m, x, y = FP.Vendors.PlayerPosition()
  if not m or m ~= area.mapId then return false end
  local dx, dy = (x - area.x) / area.rx, (y - area.y) / area.ry
  return dx * dx + dy * dy <= 1
end

local ticker
function S.StartArrivalWatch()
  S.StopArrivalWatch()
  if not (C_Timer and C_Timer.NewTicker) then return end
  ticker = C_Timer.NewTicker(ARRIVAL_POLL, function()
    if not cur then return end
    if cur.state == "pending" and S.HasArrived(cur.area) then
      S.Start()
      S.Announce("arrived, timer started.")
    elseif cur.state == "paused" and cur.pitStop and cur.pitStop.phase == "returning" and S.HasArrived(cur.area) then
      S.Resume()
      S.Announce("back at farming area, timer resumed.")
      S.RefreshHUD()
    end
  end)
end

function S.StopArrivalWatch()
  if ticker then ticker:Cancel(); ticker = nil end
end

-- ---------------------------------------------------------------------------
-- Text helpers
-- ---------------------------------------------------------------------------
function S.FormatMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local neg = copper < 0
  if neg then copper = -copper end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out = string.format("|cffffd700%dg|r |cffc7c7cf%02ds|r |cffeda55f%02dc|r", g, s, c)
  return neg and ("-" .. out) or out
end

function S.FormatTime(secs)
  secs = math.floor(secs or 0)
  local h, m, s = math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%02d:%02d", m, s)
end

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. msg)
end

function S.Announce(msg) chat(msg) end

function S.PrintSummary(s)
  chat(string.format("session over: %s, %s xp, %s (loot %s + items %s), %d items (%d x %s).",
    S.FormatTime(s.secs), BreakUpLargeNumbers and BreakUpLargeNumbers(s.xp) or s.xp,
    S.FormatMoney(s.gold), S.FormatMoney(s.money), S.FormatMoney(s.itemValue), s.items, s.target, s.itemName or "target"))
end

function S.PrintHistory(n)
  local h = db().sessions or {}
  if #h == 0 then chat("no sessions recorded yet.") return end
  for i = math.max(1, #h - (n or 5) + 1), #h do
    local s = h[i]
    chat(string.format("%s - %s: %s, %d xp, %s, %d x %s",
      s.at and s.at > 0 and date("%Y-%m-%d %H:%M", s.at) or "?", s.itemName or "?", S.FormatTime(s.secs), s.xp,
      S.FormatMoney(s.money + s.itemValue), s.target or 0, s.itemName or "?"))
  end
end

-- ---------------------------------------------------------------------------
-- HUD
-- ---------------------------------------------------------------------------
local hud

local function buildHUD()
  local f = CreateFrame("Frame", "FarmPlannerHUD", UIParent, "BackdropTemplate")
  hud = f
  f:SetSize(250, 168)
  f:SetFrameStrata("HIGH")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db().hudPos = { p, rp, x, y }
  end)
  f:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    tile = true, tileSize = 16,
  })
  f:SetBackdropColor(0.05, 0.05, 0.05, 0.85)
  FP.Widgets.GoldFrame(f, true)

  local pos = db().hudPos
  f:ClearAllPoints()
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80) end

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 10, -8)
  f.title:SetPoint("TOPRIGHT", -26, -8)
  f.title:SetJustifyH("LEFT")

  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 10, -28)
  f.text:SetSize(232, 100)
  f.text:SetJustifyH("LEFT")
  f.text:SetJustifyV("TOP")
  f.text:SetSpacing(3)

  FP.Widgets.CloseButton(f, -4, -4, 20, function() S.ShowHUD(false) end, "Hide this window")

  local function button(text, x, onClick)
    local b = FP.Widgets.NewButton(f)
    b:SetSize(72, 22)
    b:SetPoint("BOTTOMLEFT", x, 8)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  f.primary = button("Pause", 8, function()
    local st = S.State()
    if st == "running" then S.Pause()
    elseif st == "paused" then S.Resume()
    elseif st == "pending" then S.Start() end
    S.RefreshHUD()
  end)
  f.stop = button("Stop", 90, function()
    local t = FP.Nav and FP.Nav.target
    if not S.State() and t and t.free then
      FP.Nav.Cancel()
      FP.Map.ClearWaypoint()
      S.RefreshHUD()
    else
      S.Stop()
    end
  end)
  f.hide = button("Hide", 172, function() S.ShowHUD(false) end)

  f.pitstop = FP.Widgets.NewButton(f)
  f.pitstop:SetSize(234, 22)
  f.pitstop:SetPoint("BOTTOMLEFT", 8, 8)
  f.pitstop:SetScript("OnClick", function()
    if not (cur and cur.pitStop) then return end
    if cur.pitStop.phase == "ready" then
      S.StartPitStop()
    else
      S.ReturnFromPitStop()
    end
  end)
  f.pitstop:Hide()

  local acc = 0
  f:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    S.RefreshHUD()
  end)
  f:Hide()
end

function S.RefreshHUD()
  if not hud or not hud:IsShown() then return end
  local s = S.Snapshot()
  local target = FP.Nav and FP.Nav.target
  if not s and target and target.free then
    -- navigating to a point of the world map: the window explains the way, and ends when you arrive
    if S.HasArrived({ mapId = target.area.mapId, x = target.area.x, y = target.area.y, rx = 0.012, ry = 0.018 }) then
      FP.Nav.Cancel()
      FP.Map.ClearWaypoint()
      DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "you have arrived at " .. target.label .. ".")
    else
      hud.title:SetText("Navigating")
      hud.text:SetText(FP.Details.PointNavText(target))
      hud.primary:Hide()
      hud.pitstop:Hide()
      hud.stop:Show()
      hud.stop:SetText("Stop")
      hud:SetWidth(310)
      hud.text:SetWidth(292)
      local h = hud.text:GetStringHeight()
      hud:SetHeight(type(h) == "number" and math.min(420, math.max(110, h + 74)) or 200)
      return
    end
  end
  hud:SetWidth(250)
  hud.text:SetWidth(232)
  hud:SetHeight(168)
  if not s then
    hud.title:SetText("Farming session")
    hud.text:SetText("No active session.\nPick an area and press Navigate (the session starts when you arrive), or press Start session in the window.")
    hud.primary:Hide()
    hud.pitstop:Hide()
    hud.stop:Hide()
    return
  end
  hud.primary:Show()
  hud.stop:Show()
  hud.title:SetText(s.itemName or "Farming")
  if s.state == "pending" then
    hud.primary:SetText("Start now")
    hud.stop:SetText("Cancel")
    -- after Navigate: the way there (the guiding addon, or the suggested steps) until you arrive
    local t = FP.Nav and FP.Nav.target
    if t and not t.free and t.label and cur and t.area == cur.area then
      hud.text:SetText(FP.Details.PointNavText(t))
      hud:SetWidth(310)
      hud.text:SetWidth(292)
      local h = hud.text:GetStringHeight()
      hud:SetHeight(type(h) == "number" and math.min(420, math.max(110, h + 74)) or 200)
    else
      hud.text:SetText("Heading to the farming area.\nThe timer starts when you arrive.")
    end
    return
  end
  hud.primary:SetText(s.state == "paused" and "Resume" or "Pause")
  hud.stop:SetText("Stop")

  local ps = cur and cur.pitStop
  if ps then
    hud:SetHeight(196)
    hud.primary:ClearAllPoints()
    hud.primary:SetPoint("BOTTOMLEFT", 8, 34)
    hud.stop:ClearAllPoints()
    hud.stop:SetPoint("BOTTOMLEFT", 90, 34)
    hud.hide:ClearAllPoints()
    hud.hide:SetPoint("BOTTOMLEFT", 172, 34)
    hud.pitstop:Show()
    if ps.phase == "ready" then
      hud.pitstop:SetText(string.format("|cffffd700Pit Stop:|r %s (%d yd)", ps.vendor.npc.name, math.floor(ps.vendor.distance + 0.5)))
    elseif ps.phase == "traveling" then
      hud.pitstop:SetText("|cff40ff40Return to Farm Loop|r")
    else
      hud.pitstop:SetText("|cff80c0ffHeading back to farm...|r")
    end
  else
    hud:SetHeight(168)
    hud.primary:ClearAllPoints()
    hud.primary:SetPoint("BOTTOMLEFT", 8, 8)
    hud.stop:ClearAllPoints()
    hud.stop:SetPoint("BOTTOMLEFT", 90, 8)
    hud.hide:ClearAllPoints()
    hud.hide:SetPoint("BOTTOMLEFT", 172, 8)
    hud.pitstop:Hide()
  end

  local goal = s.itemId and FP.Plan and FP.Plan.NeedTarget(s.itemId)
  local targetLine = goal
    and string.format("%s: |cff40ff40%d / %d|r  (%.1f/h)", s.itemName or "Target", FP.Plan.OwnedCount(s.itemId), goal, s.targetPerHour)
    or string.format("%s: |cff40ff40%d|r  (%.1f/h)", s.itemName or "Target", s.target, s.targetPerHour)

  local lines = {
    string.format("Time: |cffffffff%s|r%s", S.FormatTime(s.secs), s.state == "paused" and "  |cffff8040(paused)|r" or ""),
    targetLine,
    string.format("Items looted: |cffffffff%d|r", s.items),
    string.format("XP: |cffffffff%d|r  (%d/h)", s.xp, s.xpPerHour),
    string.format("Gold: %s  (%s/h)", S.FormatMoney(s.gold), S.FormatMoney(s.goldPerHour)),
    string.format("|cff9d9d9dcoin %s + vendor value %s|r", S.FormatMoney(s.money), S.FormatMoney(s.itemValue)),
  }
  if ps then
    lines[#lines + 1] = string.format("|cffff8040Alert: %s|r", ps.why)
  end
  hud.text:SetText(table.concat(lines, "\n"))
end

function S.ShowHUD(show)
  if not hud then buildHUD() end
  db().hudHidden = not show
  if show then hud:Show() else hud:Hide() end
  S.RefreshHUD()
end

-- Settings > General: 1 = show the session window when a session starts (default), 2 = always show it, 3 = never
-- on its own (/farm hud still opens it).
S.HUD_MODES = { "when a session starts", "always", "never" }

function S.HudMode()
  return db().hudMode or 1
end

function S.AutoShowHUD()
  if S.HudMode() ~= 3 then S.ShowHUD(true) end
end

function S.ToggleHUD()
  if not hud then buildHUD() end
  S.ShowHUD(not hud:IsShown())
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_LOOT")
ev:RegisterEvent("CHAT_MSG_MONEY")
ev:RegisterEvent("PLAYER_XP_UPDATE")
pcall(ev.RegisterEvent, ev, "QUEST_TURNED_IN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:SetScript("OnEvent", function(_, event, msg, xpReward)
  if event == "QUEST_TURNED_IN" then S.OnQuestTurnedIn(xpReward)
  elseif event == "CHAT_MSG_LOOT" then S.OnLoot(msg)
  elseif event == "CHAT_MSG_MONEY" then S.OnMoney(msg)
  elseif event == "BAG_UPDATE_DELAYED" or event == "UPDATE_INVENTORY_DURABILITY" then
    S.CheckPitStop()
    if event == "BAG_UPDATE_DELAYED" and FP.Follow then FP.Follow.Check() end
    if event == "BAG_UPDATE_DELAYED" and FP.UI and FP.UI.RefreshProgress then FP.UI.RefreshProgress() end
  elseif event == "MERCHANT_CLOSED" then
    S.OnMerchantClosed()
    if FP.Follow then FP.Follow.Check(true) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if S.HudMode() == 2 then S.ShowHUD(true) end
  elseif UnitXP then S.OnXP(UnitXP("player"), UnitXPMax("player")) end
end)