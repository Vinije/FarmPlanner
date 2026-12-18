local ADDON, FP = ...

-- The mob cards at the top of the details of a drop area: a 3D preview of each mob, a bar under it in the colour
-- of how dangerous it is for you, and the searched item with its drop rate below.
local L, Planner, F, T = FP.Layout, FP.Planner, FP.UIFormat, FP.Theme
local M = {}
FP.Mobs = M

local SHOWN, COLS, CARD_W, GAP, MODEL_H = 6, 3, 94, 7, 105
local NAME_Y = MODEL_H + 4
local CARD_H = NAME_Y + 54
local STATS_H = 68
local HEAD_H = STATS_H + 28          -- the stats box and the "Target Mobs" line above the cards
local NPC_HEAD_H = 20
local BIG_W, BIG_H = 260, 190
local DANGER_W = { green = 0.25, yellow = 0.5, orange = 0.75, red = 1 }
local EDGE_DIM = FP.Theme.GOLD_DIM

M.COLORS = {
  green = { 0.25, 1, 0.25 }, yellow = { 1, 0.82, 0 }, orange = { 1, 0.5, 0 }, red = { 1, 0.15, 0.15 },
}
local UNKNOWN = { 0.5, 0.5, 0.5 }

-- The drop rate (or the yield in the ranking modes) of one mob entry as text.
local function rateText(a, n)
  if a.discoverMode == "gold" then
    return string.format("~%s/kill", FP.Session.FormatMoney(n.p * 10000))
  elseif a.discoverMode == "xp" then
    return string.format("~%.0f XP/kill", n.p)
  elseif n.label == "skin" then
    return "|cff40ff40" .. F.Chance(n.p or 1) .. "|r |cff9d9d9dskinning|r"
  elseif n.basis == "unverified" then
    return "|cffff8040unverified|r"
  elseif n.basis == "database" then
    return "|cff40ff40~" .. F.Chance(n.p) .. "|r"
  end
  return "|cff40ff40" .. F.Chance(n.p) .. "|r"
end

local function showTooltip(card)
  local n = card.npc
  if not n then return end
  card.bg:SetColorTexture(unpack(FP.Theme.MOB_HOVER))
  GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
  GameTooltip:AddDoubleLine(n.name or "?", (n.level or n.lmin) and F.Level(n) or "", 1, 0.82, 0, 1, 1, 1)
  if n.count then
    GameTooltip:AddLine(string.format("%d spawn point%s", n.count, n.count == 1 and "" or "s"), 0.7, 0.7, 0.7)
  end
  local skin = n.label == "skin"
  if skin then
    GameTooltip:AddDoubleLine("Skinning", F.Chance(n.p or 1), 0.7, 0.7, 0.7, 0.6, 1, 0.6)
  end
  local drops = n.id and not skin and FP.Data.NpcItemList(n.id, 10) or {}
  if #drops > 0 then
    GameTooltip:AddLine(" ")
    for _, d in ipairs(drops) do
      local name, quality, icon = FP.Data.GetItemInfo(d.id)
      local r, g, b = FP.Data.ItemColor(quality)
      local label = (icon and ("|T" .. icon .. ":14|t ") or "") .. (name or ("Item " .. d.id))
      local chance = (d.basis == "unverified" and "?" or F.Chance(d.p))
      GameTooltip:AddDoubleLine(label, chance, r, g, b, 0.6, 1, 0.6)
    end
  end
  GameTooltip:Show()
end

-- Animation ids of the model: casters cast, ranged mobs shoot, the rest swing. They are the usual client ids; a mob
-- whose model lacks one plays its default attack or stays still.
local ANIM = { melee = 16, caster = 33, ranged = 109 }
local STAND = 0
-- An effect over the mob while it attacks: a spell model (if the client has it) and a short colour flash that
-- always shows, so each way of fighting looks different even when a model or animation is missing.
local EFFECT = {
  melee = { model = "Spells\\Strike_Impact_Chest.m2", color = { 1, 0.2, 0.15 } },
  caster = { model = "Spells\\Fireball_Missile_Low.m2", color = { 0.6, 0.3, 1 } },
  ranged = { model = "Spells\\Arrow_Missile.m2", color = { 1, 0.85, 0.3 } },
}

-- The mob plays an attack matching how it fights when clicked, then goes back to standing.
local function attack(card)
  local n = card.npc
  if not n or not card.fallback or card.fallback:IsShown() then return end
  local kind = n.caster and "caster" or n.ranged and "ranged" or "melee"
  local fx = EFFECT[kind]
  pcall(card.model.SetAnimation, card.model, ANIM[kind])
  pcall(function()
    card.fx:ClearModel()
    card.fx:SetModel(fx.model)
    card.fx:Show()
  end)
  card.flash:SetColorTexture(fx.color[1], fx.color[2], fx.color[3], 0.35)
  card.flashFrame:Show()
  C_Timer.After(0.3, function() if card.npc == n then card.flashFrame:Hide() end end)
  C_Timer.After(1.2, function()
    if card.npc ~= n then return end
    pcall(card.model.SetAnimation, card.model, STAND)
    card.fx:Hide()
  end)
end

-- The default camera frames a mid-sized creature: pull back a little so big ones fit and look at the whole body. A
-- model resets its camera when it finishes loading (some a moment later), so this runs again from OnModelLoaded.
local function frameModel(model)
  local function apply()
    pcall(function()
      model:SetCamera(0)
      model:SetPortraitZoom(0)
      model:SetCamDistanceScale(1.35)
      model:SetPosition(0, 0, 0.15)
    end)
  end
  apply()
  -- -- how long the client takes to settle a model's camera varies from load to load, so keep setting it for a few seconds
  -- model.frameGen = (model.frameGen or 0) + 1
  -- local gen, ticks = model.frameGen, 0
  -- local function tick()
  --   if model.frameGen ~= gen then return end
  --   apply()
  --   ticks = ticks + 1
  --   if ticks < 24 then C_Timer.After(0.15, tick) end
  -- end
  -- C_Timer.After(0.05, tick)
end

-- Sizes a card: width w and a model of height mh (the name, rate and danger follow it).
local function sizeCard(c, w, mh)
  local nameY = mh + 4
  c:SetSize(w, nameY + 54)
  c.model:ClearAllPoints()
  c.model:SetPoint("TOPLEFT", 4, -4)
  c.model:SetSize(w - 8, mh - 4)
  c.fallback:ClearAllPoints()
  c.fallback:SetPoint("TOP", c.model, "TOP", 0, -math.floor(mh * 0.3))
  c.name:ClearAllPoints()
  c.name:SetPoint("TOPLEFT", 2, -nameY)
  c.name:SetSize(w - 4, 24)
  c.rate:ClearAllPoints()
  c.rate:SetPoint("TOPLEFT", 2, -(nameY + 25))
  c.rate:SetSize(w - 4, 14)
  c.dangerLabel:ClearAllPoints()
  c.dangerLabel:SetPoint("TOPLEFT", 6, -(nameY + 40))
  c.track:ClearAllPoints()
  c.track:SetPoint("TOPLEFT", 46, -(nameY + 41))
  c.track:SetSize(w - 52, 10)
  c.bar:ClearAllPoints()
  c.bar:SetPoint("TOPLEFT", c.track, "TOPLEFT", 3, -3)
  c.barW = w - 52 - 6
  c.cardH = nameY + 54
  c.grad:ClearAllPoints()
  c.grad:SetPoint("TOPLEFT", 3, -3)
  c.grad:SetPoint("BOTTOMRIGHT", c, "TOPRIGHT", -3, -(nameY - 2))
  c.footer:ClearAllPoints()
  c.footer:SetPoint("TOPLEFT", 3, -(nameY - 2))
  c.footer:SetPoint("BOTTOMRIGHT", -3, 3)
  c.footerLine:ClearAllPoints()
  c.footerLine:SetPoint("TOPLEFT", 3, -(nameY - 2))
  c.footerLine:SetPoint("TOPRIGHT", -3, -(nameY - 2))
end

-- Shows how dangerous the mob is for the player: a short bar in the colour of the level band, longer when harder.
local function showDanger(c, band, shown)
  c.dangerLabel:SetShown(shown)
  c.track:SetShown(shown)
  if not shown then return end
  local col = M.COLORS[band] or UNKNOWN
  c.bar:SetColorTexture(col[1], col[2], col[3], 1)
  c.bar:SetSize(math.max(4, c.barW * (DANGER_W[band] or 0.1)), 4)
end

-- A card in the grid (index i) or, with i nil, the big card of an NPC (placed by M.Update); w and mh are its size.
local function newCard(parent, i, w, mh)
  local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  c:SetSize(w or CARD_W, CARD_H)
  if i then
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    c:SetPoint("TOPLEFT", col * (CARD_W + GAP), -(HEAD_H + row * (CARD_H + GAP)))
  end
  c:SetBackdrop({
    bgFile = T.TEX.FLAT, edgeFile = T.TEX.ROUND_EDGE,
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  c:SetBackdropBorderColor(unpack(T.MOB_BORDER))
  c.bg = { SetColorTexture = function(_, r, g, b, a) c:SetBackdropColor(r, g, b, a or 1) end }
  c.bg:SetColorTexture(unpack(T.MOB_CARD))
  -- a soft gradient behind the model, and a darker footer under a thin line for the name, rate and danger
  c.grad = c:CreateTexture(nil, "BACKGROUND", nil, 1)
  c.grad:SetColorTexture(unpack(T.MOB_GRAD_TOP))
  if c.grad.SetGradient and CreateColor then
    c.grad:SetGradient("VERTICAL", CreateColor(unpack(T.MOB_GRAD_BOTTOM)), CreateColor(unpack(T.MOB_GRAD_TOP)))
  end
  c.footer = c:CreateTexture(nil, "BACKGROUND", nil, 1)
  c.footer:SetColorTexture(unpack(T.MOB_FOOTER))
  c.footerLine = c:CreateTexture(nil, "BORDER")
  c.footerLine:SetHeight(1)
  c.footerLine:SetColorTexture(unpack(T.MOB_LINE))
  c.model = CreateFrame("PlayerModel", nil, c)
  c:SetClipsChildren(true)
  -- shown instead of the model when the client has none for this NPC (creatures it has not seen are not available)
  c.fallback = c:CreateTexture(nil, "ARTWORK")
  c.fallback:SetSize(48, 48)
  c.model:SetScript("OnModelLoaded", function()
    c.fallback:Hide()
    M.RememberDisplay(c)
    c.model:SetPosition(0, 0, -0.15)
  end)
  c.fx = CreateFrame("Model", nil, c)
  c.fx:SetAllPoints(c.model)
  c.fx:Hide()
  c.flashFrame = CreateFrame("Frame", nil, c)
  c.flashFrame:SetAllPoints(c.model)
  c.flash = c.flashFrame:CreateTexture(nil, "OVERLAY")
  c.flash:SetAllPoints()
  c.flashFrame:Hide()
  -- the level tag in the corner of the model, in the colour of the level band
  c.tag = CreateFrame("Frame", nil, c)
  c.tag:SetPoint("TOPRIGHT", -6, -6)
  c.tag:SetSize(44, 16)
  c.tag:SetFrameLevel(c.model:GetFrameLevel() + 3)
  c.tagBg = c.tag:CreateTexture(nil, "BACKGROUND")
  c.tagBg:SetAllPoints()
  c.tagBg:SetColorTexture(unpack(T.MOB_TAG))
  c.tagText = c.tag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.tagText:SetPoint("CENTER", 0, 0)
  c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  c.name:SetJustifyH("CENTER")
  c.name:SetJustifyV("TOP")
  c.rate = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.rate:SetJustifyH("CENTER")
  c.rate:SetJustifyV("TOP")
  c.dangerLabel = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  c.dangerLabel:SetText("Danger:")
  c.track = CreateFrame("Frame", nil, c, "BackdropTemplate")
  c.track:SetBackdrop({
    bgFile = T.TEX.FLAT, edgeFile = T.TEX.ROUND_EDGE,
    edgeSize = 8, insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  c.track:SetBackdropColor(unpack(T.TRACK))
  c.track:SetBackdropBorderColor(unpack(T.TRACK_BORDER))
  c.bar = c.track:CreateTexture(nil, "ARTWORK")
  c:EnableMouse(true)
  c:SetScript("OnEnter", showTooltip)
  c:SetScript("OnLeave", function() c.bg:SetColorTexture(unpack(T.MOB_CARD)) GameTooltip:Hide() end)
  c:SetScript("OnMouseUp", attack)
  sizeCard(c, w or CARD_W, mh or MODEL_H)
  return c
end

function M.Build(f)
  local p = CreateFrame("Frame", nil, f)
  p:SetSize(L.DETAILS_W, HEAD_H + CARD_H)
  p:SetPoint("TOPLEFT", L.RIGHT, L.DETAILS_Y)
  p.cards = {}

  -- the box with the estimated yield, the drop rate and the place of the selected area
  local box = CreateFrame("Frame", nil, p)
  box:SetPoint("TOPLEFT", 0, 0)
  box:SetSize(L.DETAILS_W, STATS_H)
  box.bg = box:CreateTexture(nil, "BACKGROUND")
  box.bg:SetAllPoints()
  box.bg:SetColorTexture(unpack(T.STATS_BOX))
  FP.Widgets.AddBorder(box, EDGE_DIM)
  p.statsBox, p.stats = box, {}
  for r, key in ipairs({ "yield", "second", "place" }) do
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", 10, -(8 + (r - 1) * 18))
    label:SetTextColor(unpack(T.TEXT_MUTED))
    local value = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("TOPLEFT", 104, -(8 + (r - 1) * 18))
    value:SetPoint("RIGHT", -8, 0)
    value:SetJustifyH("LEFT")
    value:SetWordWrap(false)
    p.stats[key], p.stats[key .. "Label"] = value, label
  end

  p.head = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.head:SetPoint("TOPLEFT", 0, -(STATS_H + 8))
  p.head:SetWidth(L.DETAILS_W - 60)
  p.head:SetJustifyH("LEFT")
  for i = 1, SHOWN do p.cards[i] = newCard(p, i) end
  p.npcCard = newCard(p, nil, BIG_W, BIG_H)
  p.npcCard:SetPoint("TOP", p, "TOP", 0, 0)
  p.npcCard:Hide()
  p.more = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.more:SetPoint("TOPRIGHT", 0, -(STATS_H + 10))
  p:Hide()
  f.mobPanel = p
end

-- What the box above the mobs says about the area: the yield per hour, the drop rate (or the spawns in the rankings)
-- and the place.
local function stats(a)
  local place = a.label or a.zoneName or F.ZoneName(a)
  if a.discoverMode == "gold" then
    return "|cffffd700~" .. FP.Session.FormatMoney(a.goldPerHour or 0) .. " / hour|r", "Spawns:", tostring(a.spawns or 0), place
  elseif a.discoverMode == "xp" then
    return string.format("|cff40c0ff~%.0f XP / hour|r", a.xpPerHour or 0), "Spawns:", tostring(a.spawns or 0), place
  end
  return string.format("|cff40ff40~%.0f / hour|r", a.perHour or 0), "Drop Rate:",
    string.format("%s per %s", F.Chance(a.chance or 0), a.kind == "gather" and "skin" or "kill"), place
end

-- Whether the area shows mob cards: a drop area or a skinning area (not a vendor, node, session or farm list stop).
function M.Eligible(a)
  if a == nil or a.shopping or a.npcs == nil or #a.npcs == 0 then return false end
  if a.kind == "gather" then return a.npcs[1].label == "skin" end
  return a.kind == nil or a.kind == "drop"
end

local function hasModel(model)
  local ok, id = pcall(model.GetModelFileID, model)
  return ok and id ~= nil and id ~= 0
end

local ICONS = {
  Beast = "Ability_Hunter_BeastCall", Undead = "Spell_Shadow_RaiseDead", Demon = "Spell_Shadow_SummonFelHunter",
  Elemental = "Spell_Frost_SummonWaterElemental", Dragonkin = "INV_Misc_Head_Dragon_01",
  Mechanical = "INV_Misc_Gear_01", Humanoid = "INV_Misc_Head_Human_01",
}

local RETRIES, RETRY_EVERY = 10, 0.4

-- SetCreature picks one of the creature's models at random each time it is called, so a card would show a different
-- model on every refresh. The first model a creature shows is remembered (by display id) and used from then on.
local displays = {}

function M.RememberDisplay(c)
  local n = c.npc
  if not (n and n.id) or displays[n.id] then return end
  local ok, id = pcall(c.model.GetDisplayInfo, c.model)
  if ok and type(id) == "number" and id > 0 then displays[n.id] = id end
end
local rememberDisplay = M.RememberDisplay

local function loadModel(c, n)
  if c.modelNpc == n.id and hasModel(c.model) then return end
  c.modelNpc = n.id
  pcall(function()
    c.model:ClearModel()
    if displays[n.id] and c.model.SetDisplayInfo then
      c.model:SetDisplayInfo(displays[n.id])
    else
      c.model:SetCreature(n.id)
    end
  end)
  --frameModel(c.model)
  c.model:SetPosition(-1.5, 0, -0.15)
end

-- The client often has no model the first time a creature is asked for. Ask again until it shows up (a few
-- seconds at most); the creature type icon is shown only while it is missing.
local function checkModel(c, n, attempt)
  if c.npc ~= n then return end
  attempt = attempt or 0
  if hasModel(c.model) then
    rememberDisplay(c)
    c.fallback:Hide()
    return
  end
  c.fallback:SetTexture(T.TEX.ICONS .. (ICONS[n.ctype] or "INV_Misc_QuestionMark"))
  c.fallback:Show()
  if attempt >= RETRIES then return end
  C_Timer.After(RETRY_EVERY, function()
    if c.npc ~= n then return end
    loadModel(c, n)
    checkModel(c, n, attempt + 1)
  end)
end

-- Fills the cards for the area and shows the panel; returns whether it is shown.
function M.Update(f, state, a)
  local p = f.mobPanel
  if p and a and a.kind == "npc" then
    for _, c in ipairs(p.cards) do
      c.npc = nil
      c:Hide()
    end
    local c, n = p.npcCard, a.npc
    c.npc = n
    showDanger(c, nil, false)
    c.tag:Hide()
    loadModel(c, n)
    checkModel(c, n)
    c.rate:SetText("")
    c.name:SetText("")
    c:Show()
    p.statsBox:Hide()
    p.height = NPC_HEAD_H + c.cardH
    p:SetHeight(p.height)
    p.head:SetText("")
    p.more:SetText("")
    p:Show()
    return true
  end
  if p then
    p.npcCard.npc = nil
    p.npcCard:Hide()
  end
  if not (p and M.Eligible(a)) then
    if p then p:Hide() end
    return false
  end
  local playerLevel = FP.Compat.PlayerLevel()
  for i, c in ipairs(p.cards) do
    local n = a.npcs[i]
    c.npc = n
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", col * (CARD_W + GAP), -(HEAD_H + row * (CARD_H + GAP)))
    if n then
      c.band = Planner.NpcBand(n, playerLevel)
      local color = M.COLORS[c.band] or UNKNOWN
      showDanger(c, c.band, true)
      c.tagText:SetText(F.Level(n))
      c.tagText:SetTextColor(color[1], color[2], color[3])
      c.tag:Show()
      loadModel(c, n)
      checkModel(c, n)
      c.name:SetText(n.name or "?")
      c.rate:SetText(rateText(a, n))
      c:Show()
    else
      c:Hide()
    end
  end
  local yield, secondLabel, second, place = stats(a)
  p.stats.yieldLabel:SetText("Est. Yield:")
  p.stats.yield:SetText(yield)
  p.stats.secondLabel:SetText(secondLabel)
  p.stats.second:SetText(second)
  p.stats.placeLabel:SetText("Location:")
  p.stats.place:SetText(place)
  p.statsBox:Show()
  local shown = math.min(#a.npcs, #p.cards)
  local rows = math.ceil(shown / COLS)
  p.height = HEAD_H + rows * CARD_H + (rows - 1) * GAP
  p:SetHeight(p.height)
  p.head:SetText("Target Mobs (3D Preview)")
  p.more:SetText(#a.npcs > #p.cards and string.format("+%d more", #a.npcs - #p.cards) or "")
  p:Show()
  return true
end
