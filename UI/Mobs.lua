local _, FP = ...

-- 3D mob preview cards displayed at the top of the details panel for drop, skinning, and NPC results.
local Layout, Planner, Format, Theme = FP.Layout, FP.Planner, FP.UIFormat, FP.Theme
local Mobs = {}
FP.Mobs = Mobs

local MAX_SHOWN_CARDS = 6
local GRID_COLS = 3
local CARD_W = 94
local CARD_GAP = 7
local MODEL_H = 105
local NAME_Y = MODEL_H + 4
local CARD_H = NAME_Y + 54
local STATS_H = 68
local HEAD_H = STATS_H + 28
local NPC_HEAD_H = 20
local BIG_CARD_W, BIG_CARD_H = 260, 190

local DANGER_WIDTH_FRAC = { green = 0.25, yellow = 0.5, orange = 0.75, red = 1 }
local UNKNOWN_COLOR = { 0.5, 0.5, 0.5 }
local ATTACK_ANIM_IDS = { melee = 16, caster = 33, ranged = 109 }
local STAND_ANIM_ID = 0
local ATTACK_EFFECTS = {
  melee = { model = "Spells\\Strike_Impact_Chest.m2", color = { 1, 0.2, 0.15 } },
  caster = { model = "Spells\\Fireball_Missile_Low.m2", color = { 0.6, 0.3, 1 } },
  ranged = { model = "Spells\\Arrow_Missile.m2", color = { 1, 0.85, 0.3 } },
}
local FALLBACK_ICONS = {
  Beast = "Ability_Hunter_BeastCall",
  Undead = "Spell_Shadow_RaiseDead",
  Demon = "Spell_Shadow_SummonFelHunter",
  Elemental = "Spell_Frost_SummonWaterElemental",
  Dragonkin = "INV_Misc_Head_Dragon_01",
  Mechanical = "INV_Misc_Gear_01",
  Humanoid = "INV_Misc_Head_Human_01",
}
local MODEL_MAX_RETRIES = 10
local MODEL_RETRY_SEC = 0.4

Mobs.COLORS = {
  green = { 0.25, 1, 0.25 },
  yellow = { 1, 0.82, 0 },
  orange = { 1, 0.5, 0 },
  red = { 1, 0.15, 0.15 },
}

local rememberedDisplays = {}

local function formatMobRateText(area, npc)
  if area.discoverMode == "gold" then
    return string.format("~%s/kill", FP.Session.FormatMoney(npc.p * 10000))
  elseif area.discoverMode == "xp" then
    return string.format("~%.0f XP/kill", npc.p)
  elseif npc.label == "skin" then
    return "|cff40ff40" .. Format.Chance(npc.p or 1) .. "|r |cff9d9d9dskinning|r"
  elseif npc.basis == "unverified" then
    return "|cffff8040unverified|r"
  elseif npc.basis == "database" then
    return "|cff40ff40~" .. Format.Chance(npc.p) .. "|r"
  end
  return "|cff40ff40" .. Format.Chance(npc.p) .. "|r"
end

local function isSyntheticGroup(npc)
  return type(npc.id) == "number" and npc.id >= 800000000
end

local function updateDungeonCaption(card, npc)
  local dungeonName = npc and npc.id and FP.Data.NpcDungeon(npc.id)
  if not dungeonName then
    card.where:SetText("")
    if card.whereBg then card.whereBg:Hide() end
    return
  end
  card.where:SetText("|cff66ccff" .. dungeonName .. "|r")
  if card.whereBg then card.whereBg:Show() end
end

local function showMobTooltip(card)
  local npc = card.npc
  if not npc then return end
  card.bg:SetColorTexture(unpack(Theme.MOB_HOVER))
  GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
  GameTooltip:AddDoubleLine(npc.name or "?", (npc.level or npc.lmin) and Format.Level(npc) or "", 1, 0.82, 0, 1, 1, 1)

  local dungeonName = FP.Data.NpcDungeon(npc.id)
  if dungeonName then
    GameTooltip:AddLine(dungeonName, 0.4, 0.8, 1)
    if card.zone then GameTooltip:AddLine(card.zone, 0.7, 0.7, 0.7) end
  end

  if isSyntheticGroup(npc) then
    GameTooltip:AddLine("a group of dungeon mobs", 0.7, 0.7, 0.7)
    for member in (npc.name or ""):gsub("%b()", ""):gmatch("[^/]+") do
      GameTooltip:AddLine(" - " .. member:gsub("^%s+", ""):gsub("%s+$", ""), 0.9, 0.9, 0.9)
    end
  end

  if npc.count then
    GameTooltip:AddLine(string.format("%d spawn point%s", npc.count, npc.count == 1 and "" or "s"), 0.7, 0.7, 0.7)
  end

  local isSkin = npc.label == "skin"
  if isSkin then
    GameTooltip:AddDoubleLine("Skinning", Format.Chance(npc.p or 1), 0.7, 0.7, 0.7, 0.6, 1, 0.6)
  end

  local drops = (npc.id and not isSkin) and FP.Data.NpcItemList(npc.id, 10) or {}
  if #drops > 0 then
    GameTooltip:AddLine(" ")
    for _, drop in ipairs(drops) do
      local name, quality, icon = FP.Data.GetItemInfo(drop.id)
      local r, g, b = FP.Data.ItemColor(quality)
      local label = (icon and ("|T" .. icon .. ":14|t ") or "") .. (name or ("Item " .. drop.id))
      local chance = (drop.basis == "unverified" and "?" or Format.Chance(drop.p))
      GameTooltip:AddDoubleLine(label, chance, r, g, b, 0.6, 1, 0.6)
    end
  end
  GameTooltip:Show()
end

local function playAttackAnimation(card)
  local npc = card.npc
  if not npc or not card.fallback or card.fallback:IsShown() then return end

  local combatStyle = npc.caster and "caster" or (npc.ranged and "ranged" or "melee")
  local effect = ATTACK_EFFECTS[combatStyle]
  pcall(card.model.SetAnimation, card.model, ATTACK_ANIM_IDS[combatStyle])
  pcall(function()
    card.fx:ClearModel()
    card.fx:SetModel(effect.model)
    card.fx:Show()
  end)

  card.flash:SetColorTexture(effect.color[1], effect.color[2], effect.color[3], 0.35)
  card.flashFrame:Show()
  FP.Compat.After(0.3, function()
    if card.npc == npc then card.flashFrame:Hide() end
  end)
  FP.Compat.After(1.2, function()
    if card.npc ~= npc then return end
    pcall(card.model.SetAnimation, card.model, STAND_ANIM_ID)
    card.fx:Hide()
  end)
end

local function applyCardSize(card, width, modelHeight)
  local nameTopY = modelHeight + 4
  card:SetSize(width, nameTopY + 54)
  card.model:ClearAllPoints()
  card.model:SetPoint("TOPLEFT", 4, -4)
  card.model:SetSize(width - 8, modelHeight - 4)
  card.fallback:ClearAllPoints()
  card.fallback:SetPoint("TOP", card.model, "TOP", 0, -math.floor(modelHeight * 0.3))
  card.whereFrame:ClearAllPoints()
  card.whereFrame:SetPoint("BOTTOMLEFT", card.model, "BOTTOMLEFT", 2, 2)
  card.whereFrame:SetSize(width - 12, 26)
  card.where:ClearAllPoints()
  card.where:SetAllPoints(card.whereFrame)
  card.where:SetJustifyV("BOTTOM")
  card.name:ClearAllPoints()
  card.name:SetPoint("TOPLEFT", 2, -nameTopY)
  card.name:SetSize(width - 4, 24)
  card.rate:ClearAllPoints()
  card.rate:SetPoint("TOPLEFT", 2, -(nameTopY + 25))
  card.rate:SetSize(width - 4, 14)
  card.dangerLabel:ClearAllPoints()
  card.dangerLabel:SetPoint("TOPLEFT", 6, -(nameTopY + 40))
  card.track:ClearAllPoints()
  card.track:SetPoint("TOPLEFT", 46, -(nameTopY + 41))
  card.track:SetSize(width - 52, 10)
  card.bar:ClearAllPoints()
  card.bar:SetPoint("TOPLEFT", card.track, "TOPLEFT", 3, -3)
  card.barW = width - 52 - 6
  card.cardH = nameTopY + 54
  card.grad:ClearAllPoints()
  card.grad:SetPoint("TOPLEFT", 3, -3)
  card.grad:SetPoint("BOTTOMRIGHT", card, "TOPRIGHT", -3, -(nameTopY - 2))
  card.footer:ClearAllPoints()
  card.footer:SetPoint("TOPLEFT", 3, -(nameTopY - 2))
  card.footer:SetPoint("BOTTOMRIGHT", -3, 3)
  card.footerLine:ClearAllPoints()
  card.footerLine:SetPoint("TOPLEFT", 3, -(nameTopY - 2))
  card.footerLine:SetPoint("TOPRIGHT", -3, -(nameTopY - 2))
end

local function updateDangerBar(card, band, visible)
  card.dangerLabel:SetShown(visible)
  card.track:SetShown(visible)
  if not visible then return end
  local color = Mobs.COLORS[band] or UNKNOWN_COLOR
  card.bar:SetColorTexture(color[1], color[2], color[3], 1)
  card.bar:SetSize(math.max(4, card.barW * (DANGER_WIDTH_FRAC[band] or 0.1)), 4)
end

local function createMobCard(parent, gridIndex, width, modelHeight)
  local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  card:SetSize(width or CARD_W, CARD_H)
  if gridIndex then
    local col = (gridIndex - 1) % GRID_COLS
    local row = math.floor((gridIndex - 1) / GRID_COLS)
    card:SetPoint("TOPLEFT", col * (CARD_W + CARD_GAP), -(HEAD_H + row * (CARD_H + CARD_GAP)))
  end

  card:SetBackdrop({
    bgFile = Theme.TEX.FLAT,
    edgeFile = Theme.TEX.ROUND_EDGE,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  card:SetBackdropBorderColor(unpack(Theme.MOB_BORDER))
  card.bg = { SetColorTexture = function(_, r, g, b, a) card:SetBackdropColor(r, g, b, a or 1) end }
  card.bg:SetColorTexture(unpack(Theme.MOB_CARD))

  card.grad = card:CreateTexture(nil, "BACKGROUND", nil, 1)
  card.grad:SetColorTexture(unpack(Theme.MOB_GRAD_TOP))
  if card.grad.SetGradient and CreateColor then
    card.grad:SetGradient("VERTICAL", CreateColor(unpack(Theme.MOB_GRAD_BOTTOM)), CreateColor(unpack(Theme.MOB_GRAD_TOP)))
  end

  card.footer = card:CreateTexture(nil, "BACKGROUND", nil, 1)
  card.footer:SetColorTexture(unpack(Theme.MOB_FOOTER))
  card.footerLine = card:CreateTexture(nil, "BORDER")
  card.footerLine:SetHeight(1)
  card.footerLine:SetColorTexture(unpack(Theme.MOB_LINE))

  card.model = CreateFrame("PlayerModel", nil, card)
  card:SetClipsChildren(true)

  card.fallback = card:CreateTexture(nil, "ARTWORK")
  card.fallback:SetSize(48, 48)
  card.model:SetScript("OnModelLoaded", function()
    card.fallback:Hide()
    Mobs.RememberDisplay(card)
    card.model:SetPosition(0, 0, -0.15)
  end)

  card.fx = CreateFrame("Model", nil, card)
  card.fx:SetAllPoints(card.model)
  card.fx:Hide()

  card.flashFrame = CreateFrame("Frame", nil, card)
  card.flashFrame:SetAllPoints(card.model)
  card.flash = card.flashFrame:CreateTexture(nil, "OVERLAY")
  card.flash:SetAllPoints()
  card.flashFrame:Hide()

  card.tag = CreateFrame("Frame", nil, card)
  card.tag:SetPoint("TOPRIGHT", -6, -6)
  card.tag:SetSize(44, 16)
  card.tag:SetFrameLevel(card.model:GetFrameLevel() + 3)
  card.tagBg = card.tag:CreateTexture(nil, "BACKGROUND")
  card.tagBg:SetAllPoints()
  card.tagBg:SetColorTexture(unpack(Theme.MOB_TAG))
  card.tagText = card.tag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.tagText:SetPoint("CENTER", 0, 0)

  card.whereFrame = CreateFrame("Frame", nil, card)
  card.whereFrame:SetFrameLevel(card.model:GetFrameLevel() + 3)
  card.whereBg = card.whereFrame:CreateTexture(nil, "BACKGROUND")
  card.whereBg:SetAllPoints()
  card.whereBg:SetColorTexture(0, 0, 0, 0.72)
  card.whereBg:Hide()
  card.where = card.whereFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.where:SetJustifyH("CENTER")
  card.where:SetShadowOffset(1, -1)

  card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  card.name:SetJustifyH("CENTER")
  card.name:SetJustifyV("TOP")
  card.rate = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.rate:SetJustifyH("CENTER")
  card.rate:SetJustifyV("TOP")
  card.dangerLabel = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  card.dangerLabel:SetText("Danger:")

  card.track = CreateFrame("Frame", nil, card, "BackdropTemplate")
  card.track:SetBackdrop({
    bgFile = Theme.TEX.FLAT,
    edgeFile = Theme.TEX.ROUND_EDGE,
    edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  card.track:SetBackdropColor(unpack(Theme.TRACK))
  card.track:SetBackdropBorderColor(unpack(Theme.TRACK_BORDER))
  card.bar = card.track:CreateTexture(nil, "ARTWORK")

  card:EnableMouse(true)
  card:SetScript("OnEnter", showMobTooltip)
  card:SetScript("OnLeave", function()
    card.bg:SetColorTexture(unpack(Theme.MOB_CARD))
    GameTooltip:Hide()
  end)
  card:SetScript("OnMouseUp", playAttackAnimation)

  applyCardSize(card, width or CARD_W, modelHeight or MODEL_H)
  return card
end

function Mobs.Build(parentFrame)
  local panel = CreateFrame("Frame", nil, parentFrame)
  panel:SetSize(Layout.DETAILS_W, HEAD_H + CARD_H)
  panel:SetPoint("TOPLEFT", Layout.RIGHT, Layout.DETAILS_Y)
  panel.cards = {}

  local statsBox = CreateFrame("Frame", nil, panel)
  statsBox:SetPoint("TOPLEFT", 0, 0)
  statsBox:SetSize(Layout.DETAILS_W, STATS_H)
  statsBox.bg = statsBox:CreateTexture(nil, "BACKGROUND")
  statsBox.bg:SetAllPoints()
  statsBox.bg:SetColorTexture(unpack(Theme.STATS_BOX))
  FP.Widgets.AddBorder(statsBox, Theme.GOLD_DIM)
  panel.statsBox, panel.stats = statsBox, {}

  for rowIndex, key in ipairs({ "yield", "second", "place" }) do
    local label = statsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", 10, -(8 + (rowIndex - 1) * 18))
    label:SetTextColor(unpack(Theme.TEXT_MUTED))
    local value = statsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("TOPLEFT", 104, -(8 + (rowIndex - 1) * 18))
    value:SetPoint("RIGHT", -8, 0)
    value:SetJustifyH("LEFT")
    value:SetWordWrap(false)
    panel.stats[key] = value
    panel.stats[key .. "Label"] = label
  end

  panel.head = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  panel.head:SetPoint("TOPLEFT", 0, -(STATS_H + 8))
  panel.head:SetWidth(Layout.DETAILS_W - 60)
  panel.head:SetJustifyH("LEFT")

  for i = 1, MAX_SHOWN_CARDS do
    panel.cards[i] = createMobCard(panel, i)
  end

  panel.npcCard = createMobCard(panel, nil, BIG_CARD_W, BIG_CARD_H)
  panel.npcCard:SetPoint("TOP", panel, "TOP", 0, 0)
  panel.npcCard:Hide()

  panel.more = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  panel.more:SetPoint("TOPRIGHT", 0, -(STATS_H + 10))
  panel:Hide()
  parentFrame.mobPanel = panel
end

local function buildAreaStats(area)
  local place = area.kind == "npc" and Format.ZoneName(area) or area.label or Format.ZoneName(area)
  if area.discoverMode == "gold" then
    return "|cffffd700~" .. FP.Session.FormatMoney(area.goldPerHour or 0) .. " / hour|r", "Spawns:", tostring(area.spawns or 0), place
  elseif area.discoverMode == "xp" then
    return string.format("|cff40c0ff~%.0f XP / hour|r", area.xpPerHour or 0), "Spawns:", tostring(area.spawns or 0), place
  end
  return string.format("|cff40ff40~%.0f / hour|r", area.perHour or 0), "Drop Rate:",
    string.format("%s per %s", Format.Chance(area.chance or 0), area.kind == "gather" and "skin" or "kill"), place
end

function Mobs.Eligible(area)
  if area == nil or area.shopping or area.npcs == nil or #area.npcs == 0 then return false end
  if area.kind == "gather" then return area.npcs[1].label == "skin" end
  return area.kind == nil or area.kind == "drop"
end

local function modelHasGeometry(model)
  local ok, fileId = pcall(model.GetModelFileID, model)
  return ok and fileId ~= nil and fileId ~= 0
end

function Mobs.RememberDisplay(card)
  local npc = card.npc
  if not (npc and npc.id) or rememberedDisplays[npc.id] then return end
  local ok, displayId = pcall(card.model.GetDisplayInfo, card.model)
  if ok and type(displayId) == "number" and displayId > 0 then
    rememberedDisplays[npc.id] = displayId
  end
end

local function loadMobModel(card, npc)
  if isSyntheticGroup(npc) then
    card.modelNpc = npc.id
    pcall(card.model.ClearModel, card.model)
    return
  end
  if card.modelNpc == npc.id and modelHasGeometry(card.model) then return end
  card.modelNpc = npc.id
  pcall(function()
    card.model:ClearModel()
    if rememberedDisplays[npc.id] and card.model.SetDisplayInfo then
      card.model:SetDisplayInfo(rememberedDisplays[npc.id])
    else
      card.model:SetCreature(npc.id)
    end
  end)
  card.model:SetPosition(-1.5, 0, -0.15)
end

local function verifyOrRetryModel(card, npc, attempt)
  if card.npc ~= npc then return end
  attempt = attempt or 0
  if isSyntheticGroup(npc) then
    card.fallback:SetTexture(Theme.TEX.ICONS .. "INV_Misc_Group_01")
    card.fallback:Show()
    return
  end
  if modelHasGeometry(card.model) then
    Mobs.RememberDisplay(card)
    card.fallback:Hide()
    return
  end

  card.fallback:SetTexture(Theme.TEX.ICONS .. (FALLBACK_ICONS[npc.ctype] or "INV_Misc_QuestionMark"))
  card.fallback:Show()
  if attempt >= MODEL_MAX_RETRIES then return end

  FP.Compat.After(MODEL_RETRY_SEC, function()
    if card.npc ~= npc then return end
    loadMobModel(card, npc)
    verifyOrRetryModel(card, npc, attempt + 1)
  end)
end

function Mobs.Update(parentFrame, _, area)
  local panel = parentFrame.mobPanel
  if panel and area and area.kind == "npc" then
    for _, card in ipairs(panel.cards) do
      card.npc = nil
      card:Hide()
    end
    local npcCard, npc = panel.npcCard, area.npc
    npcCard.npc = npc
    npcCard.zone = area.zoneName or FP.Data.ZoneName(area.mapId)
    updateDangerBar(npcCard, nil, false)
    npcCard.tag:Hide()
    loadMobModel(npcCard, npc)
    verifyOrRetryModel(npcCard, npc)
    npcCard.rate:SetText("")
    npcCard.name:SetText("")
    updateDungeonCaption(npcCard, npc)
    npcCard:Show()
    panel.statsBox:Hide()
    panel.height = NPC_HEAD_H + npcCard.cardH
    panel:SetHeight(panel.height)
    panel.head:SetText("")
    panel.more:SetText("")
    panel:Show()
    return true
  end

  if panel then
    panel.npcCard.npc = nil
    panel.npcCard:Hide()
  end
  if not (panel and Mobs.Eligible(area)) then
    if panel then panel:Hide() end
    return false
  end

  local playerLevel = FP.Compat.GetPlayerLevel()
  for i, card in ipairs(panel.cards) do
    local npc = area.npcs[i]
    card.npc = npc
    card.zone = area.zoneName or FP.Data.ZoneName(area.mapId)
    local col = (i - 1) % GRID_COLS
    local row = math.floor((i - 1) / GRID_COLS)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", col * (CARD_W + CARD_GAP), -(HEAD_H + row * (CARD_H + CARD_GAP)))

    if npc then
      card.band = Planner.NpcBand(npc, playerLevel)
      local color = Mobs.COLORS[card.band] or UNKNOWN_COLOR
      updateDangerBar(card, card.band, true)
      card.tagText:SetText(Format.Level(npc))
      card.tagText:SetTextColor(color[1], color[2], color[3])
      card.tag:Show()
      loadMobModel(card, npc)
      verifyOrRetryModel(card, npc)
      card.name:SetText(npc.name or "?")
      updateDungeonCaption(card, npc)
      card.rate:SetText(formatMobRateText(area, npc))
      card:Show()
    else
      card:Hide()
    end
  end

  local yieldText, secondLabel, secondValue, placeText = buildAreaStats(area)
  panel.stats.yieldLabel:SetText("Est. Yield:")
  panel.stats.yield:SetText(yieldText)
  panel.stats.secondLabel:SetText(secondLabel)
  panel.stats.second:SetText(secondValue)
  panel.stats.placeLabel:SetText("Location:")
  panel.stats.place:SetText(placeText)
  panel.statsBox:Show()

  local shownCount = math.min(#area.npcs, #panel.cards)
  local rows = math.ceil(shownCount / GRID_COLS)
  panel.height = HEAD_H + rows * CARD_H + (rows - 1) * CARD_GAP
  panel:SetHeight(panel.height)
  panel.head:SetText("Target Mobs (3D Preview)")
  panel.more:SetText(#area.npcs > #panel.cards and string.format("+%d more", #area.npcs - #panel.cards) or "")
  panel:Show()
  return true
end
