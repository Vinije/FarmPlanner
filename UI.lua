local ADDON, FP = ...

local UI = {}
FP.UI = UI

local Data, Planner, Map, Jobs = FP.Data, FP.Planner, FP.Map, FP.Jobs

local ROW_H = 20
local QUESTION_MARK = 134400
local frame
local BLOB = "Interface\\AddOns\\FarmPlanner\\Media\\Blob.tga"
local refreshArt
local lastReset
local state = { zone = nil, item = nil, result = nil, areaIdx = 1, radiusIdx = 2, filter = {}, catIdx = 1 }
local filtersChanged
local ANYWHERE = { id = 0, name = "* Anywhere (all zones)" }
local zones, zoneFilter, itemFilter = {}, "", ""

local function db()
  _G.FarmPlannerDB = _G.FarmPlannerDB or {}
  return _G.FarmPlannerDB
end

local function matches(text, filter)
  return filter == "" or text:lower():find(filter, 1, true) ~= nil
end

-- ---------------------------------------------------------------------------
-- Virtual list: only visible rows exist, so thousands of items stay cheap.
-- ---------------------------------------------------------------------------
local function refreshList(list)
  local offset = list.scroll:GetVerticalScroll()
  local first = math.floor(offset / ROW_H) + 1
  for i, row in ipairs(list.rows) do
    local idx = first + i - 1
    local d = list.data[idx]
    if d then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(idx - 1) * ROW_H)
      row.index = idx
      row.data = d
      row.sel:SetShown(list.selected ~= nil and list.selected == d.id)
      list.render(row, d)
      row:Show()
    else
      row:Hide()
    end
  end
end

local function createList(parent, x, y, width, height, withIcon, onSelect)
  local list = { data = {}, rows = {}, selected = nil }
  local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetSize(width - 26, height)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(width - 26, 1)
  scroll:SetScrollChild(content)
  list.scroll, list.content = scroll, content

  for i = 1, math.ceil(height / ROW_H) + 2 do
    local row = CreateFrame("Button", nil, content)
    row:SetSize(width - 26, ROW_H)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.2, 0.6, 1, 0.35)
    row.sel:Hide()
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    if withIcon then
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(ROW_H - 2, ROW_H - 2)
      row.icon:SetPoint("LEFT", 2, 0)
    end
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", withIcon and ROW_H + 4 or 6, 0)
    row.text:SetPoint("RIGHT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self) onSelect(self.data) end)
    list.rows[i] = row
  end

  scroll:HookScript("OnVerticalScroll", function() refreshList(list) end)

  function list:SetData(data)
    self.data = data
    content:SetHeight(math.max(#data * ROW_H, 1))
    scroll:SetVerticalScroll(0)
    refreshList(self)
  end
  function list:Refresh() refreshList(self) end
  return list
end

local function createSearchBox(parent, x, y, width, onChange)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width - 10, 20)
  box:SetPoint("TOPLEFT", x + 6, y)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Search...")
  box:SetScript("OnTextChanged", function(self)
    hint:SetShown(self:GetText() == "")
    onChange(self:GetText():lower())
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end

-- ---------------------------------------------------------------------------
-- Results panel
-- ---------------------------------------------------------------------------
local function colorChance(p)
  return string.format("%.1f%%", p * 100)
end

local function currentArea()
  return state.result and state.result.areas[state.areaIdx] or nil
end

local function isAnywhere()
  return state.zone ~= nil and state.zone.id == 0
end

local function areaZoneName(a)
  return Data.ZoneName(a.mapId) or ("map " .. a.mapId)
end

local function distanceText(d)
  if not d then return "other continent or unknown" end
  if d >= 1000 then return string.format("%.1f km", d / 1000) end
  return string.format("%.0f yd", d)
end

local function levelText(n)
  if n.lmin and n.lmax and n.lmin ~= n.lmax then return string.format("lvl %d-%d", n.lmin, n.lmax) end
  return n.level and ("lvl " .. n.level) or "lvl ?"
end

local function buttonLabel(i, a)
  if a.btn then return a.btn end
  if not a.kind then return string.format("#%d  %s", i, colorChance(a.chance)) end
  if a.kind == "vendor" then
    return string.format("Vendor: %s (%s)", a.vendor.name, a.distance and distanceText(a.distance) or "far")
  end
  return string.format("%s %.0f%%", a.zoneName, a.chance * 100)
end

local function vendorDetails(a)
  local side = a.vendor.side == "a" and "Alliance only" or a.vendor.side == "h" and "Horde only" or nil
  local lines = {
    string.format("|cff4db3ffVendor|r  |cffffffff%s|r", a.vendor.name),
    string.format("%s  (%.1f, %.1f)", areaZoneName(a), a.x * 100, a.y * 100),
    "Distance: " .. distanceText(a.distance),
  }
  if side then lines[#lines + 1] = "|cff9d9d9d" .. side .. "|r" end
  return lines
end

-- Estimated yield, route and warnings for a drop or gather area.
local function efficiencyLines(a)
  local lines = {
    string.format("Estimated yield: |cff40ff40~%.0f per hour|r (about %.0f kills/h, %d spawns in the area)",
      a.perHour or 0, a.killsPerHour or 0, a.spawns or 0),
  }
  local measured, n = Planner.Measured(state.item and state.item.id, a.mapId)
  if measured then
    lines[#lines + 1] = string.format("|cff40c0ffYou measured ~%.0f/h here|r (%d session%s)", measured, n, n == 1 and "" or "s")
  end
  if a.route and #a.route > 1 then
    lines[#lines + 1] = string.format("Route: loop of %d stops through the spawns (shown on the world map).", #a.route)
  end
  for _, w in ipairs(Planner.Danger(a, UnitLevel and UnitLevel("player"))) do
    lines[#lines + 1] = "|cffff6040Warning:|r " .. w
  end
  lines[#lines + 1] = ""
  return lines
end

local function dropLines(a)
  local lines = efficiencyLines(a)
  local more = {
    string.format("Chance per kill in this area: |cff40ff40%s|r", colorChance(a.chance)),
    string.format("%d spawn points, about |cffffffff%.1f|r drops if each is killed once", a.spawns, a.score),
    a.trusted and "|cff9d9d9dBased on kills recorded by LootInsight.|r"
      or "|cffff8040Estimate only - few or no recorded kills yet.|r",
    "",
    "|cffffd100Mobs here:|r",
  }
  for _, l in ipairs(more) do lines[#lines + 1] = l end
  for i = 1, math.min(#a.npcs, 4) do
    local n = a.npcs[i]
    local tags = { levelText(n) }
    if n.elite then tags[#tags + 1] = "elite" end
    if n.ctype then tags[#tags + 1] = n.ctype end
    if n.caster then tags[#tags + 1] = "caster" elseif n.ranged then tags[#tags + 1] = "ranged" end
    local pct
    if n.basis == "unverified" then
      pct = "|cffff8040unverified, likely a world drop|r"
    elseif n.basis == "database" then
      pct = "~" .. colorChance(n.p) .. " |cff9d9d9d(database)|r"
    else
      pct = colorChance(n.p)
    end
    lines[#lines + 1] = string.format("%s x%d  %s |cff9d9d9d(%d/%d)|r\n   |cff7f9fbf%s|r",
      n.name, n.count, pct, n.hits, n.kills, table.concat(tags, ", "))
  end
  if #a.npcs > 4 then lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #a.npcs - 4) end
  return lines
end

local function gatherLines(a)
  local lines = efficiencyLines(a)
  local more = {
    string.format("|cffcc66ffGathering area|r  %s", a.zoneName or areaZoneName(a)),
    string.format("%d points in this area (about %.1f expected yield)", a.spawns, a.score),
    "",
    "|cffffd100Sources here:|r",
  }
  for _, l in ipairs(more) do lines[#lines + 1] = l end
  for i = 1, math.min(#a.npcs, 4) do
    local n = a.npcs[i]
    local extra = n.label == "skin" and (", " .. levelText(n) .. (n.elite and ", elite" or "")) or ""
    lines[#lines + 1] = string.format("%s x%d  |cff7f9fbf(%s%s)|r", n.name, n.count, n.label or "node", extra)
  end
  if #a.npcs > 4 then lines[#lines + 1] = string.format("|cff9d9d9d... and %d more|r", #a.npcs - 4) end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "|cff9d9d9dNode positions come from Forever Item Finder data.|r"
  return lines
end

local function levelAdvice(lo, hi)
  if not lo then return "mob levels are unknown for this spot" end
  local span = lo == hi and tostring(lo) or (lo .. "-" .. hi)
  return string.format("level %s mobs: comfortable for characters of about level %d-%d (lower is risky, higher is faster but gives little XP)", span, hi, hi + 5)
end

-- A short written recommendation for the selected item.
local function suggestionLines(a)
  local lines = { "", "|cffffd100Suggestion|r" }
  if a and a.kind == "drop" or (a and not a.kind) then
    local lo, hi = Planner.LevelRange(a)
    lines[#lines + 1] = "This area: " .. levelAdvice(lo, hi) .. "."
  elseif a and a.kind == "gather" then
    lines[#lines + 1] = "Nodes do not scale with level; go there when the area is safe for you."
  end
  local radius = Planner.RADII[state.radiusIdx].value
  local best = state.item and Planner.SuggestCached(state.item.id, radius)
  if state.item and best == nil then
    lines[#lines + 1] = "|cff9d9d9dLooking for the best drop spot...|r"
  elseif best then
    local top = best.area.npcs[1]
    lines[#lines + 1] = string.format("Best drop spot overall: %s (%s per kill, mostly %s), %s.",
      best.zone.name, colorChance(best.area.chance), top and top.name or "?", levelAdvice(best.lo, best.hi))
  end
  return lines
end

local function renderDetails()
  local f = frame
  local a = currentArea()
  local anywhere = isAnywhere()
  local zoneName = state.zone and state.zone.name or "-"
  local itemName = state.item and state.item.name or nil

  if not state.zone then
    f.summary:SetText("Pick a zone on the left, or \"Anywhere\" to search vendors, drops and gathering across the world.")
  elseif not itemName then
    f.summary:SetText(zoneName .. "\nNow pick the item you want.")
  elseif anywhere then
    f.summary:SetText(string.format("|cffffd100%s|r - vendors, drops and gathering", itemName))
  else
    f.summary:SetText(string.format("|cffffd100%s|r in |cffffd100%s|r", itemName, zoneName))
  end

  for i, b in ipairs(f.areaButtons) do
    local area = state.result and state.result.areas[i]
    if area then
      b:SetText(buttonLabel(i, area))
      b:Show()
      if i == state.areaIdx then b:LockHighlight() else b:UnlockHighlight() end
    else
      b:Hide()
    end
  end

  local hasArea = a ~= nil
  f.mapButton:SetEnabled(hasArea)
  f.goButton:SetEnabled(hasArea)
  f.tripButton:SetEnabled(hasArea and a.kind ~= "vendor")
  f.routeButton:SetEnabled(hasArea)
  f.favButton:SetEnabled(state.item ~= nil)
  f.listButton:SetEnabled(state.item ~= nil)
  if state.item then
    f.favButton:SetText(FP.Plan.IsFavorite(state.item.id) and "Unfavourite" or "Favourite")
    f.listButton:SetText(FP.Plan.ListHas(state.item.id) and "Off list" or "Add to list")
  end

  if not itemName then
    f.details:SetText("")
    return
  end
  if not a and state.result and state.result.pending then
    f.details:SetText("|cff9d9d9dSearching drops and gathering spots...|r")
    return
  end
  if not a then
    f.details:SetText(anywhere and "|cffff8080No known vendor, drop or gathering source for this item.|r"
      or "|cffff8080Nothing in this zone matches: no mob drop, node or vendor for this item (check your filters).|r")
    return
  end

  local lines
  if a.kind == "vendor" then lines = vendorDetails(a)
  elseif a.kind == "gather" then lines = gatherLines(a)
  else lines = dropLines(a) end
  for _, l in ipairs(suggestionLines(a)) do lines[#lines + 1] = l end
  if a.kind ~= "vendor" then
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
  f.details:SetText(table.concat(lines, "\n"))
end

-- Preview: the zone map (or the map of the selected result) with every area of that map drawn on it.
local PREVIEW_W, PREVIEW_H = 792, 386

local function previewMarker(i)
  local art = frame.previewArt
  local m = art.markers[i]
  if m then return m end
  m = CreateFrame("Button", nil, art.map)
  m:SetFrameLevel(art.map:GetFrameLevel() + 2)
  m.edge = m:CreateTexture(nil, "ARTWORK")
  m.edge:SetTexture(BLOB)
  m.edge:SetAllPoints()
  m.fill = m:CreateTexture(nil, "ARTWORK", nil, 1)
  m.fill:SetTexture(BLOB)
  m.fill:SetPoint("TOPLEFT", 2, -2)
  m.fill:SetPoint("BOTTOMRIGHT", -2, 2)
  m.num = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  m.num:SetPoint("CENTER")
  m:SetScript("OnClick", function(self)
    if not self.index then return end
    state.areaIdx = self.index
    renderDetails()
    Map.Select(self.index)
    refreshArt()
  end)
  m:SetScript("OnEnter", function(self)
    local a = state.result and state.result.areas[self.index or 0]
    if not a then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(buttonLabel(self.index, a))
    GameTooltip:Show()
  end)
  m:SetScript("OnLeave", function() GameTooltip:Hide() end)
  art.markers[i] = m
  return m
end

local function updatePlayerDot()
  local art = frame and frame.previewArt
  if not art or not art.me then return end
  local m, x, y = FP.Vendors.PlayerPosition()
  if art.mapId and m == art.mapId and art.w then
    art.me:ClearAllPoints()
    art.me:SetPoint("CENTER", art.map, "TOPLEFT", x * art.w, -y * art.h)
    art.me:Show()
  else
    art.me:Hide()
  end
end

refreshArt = function()
  local f = frame
  if not f then return end
  local sel = state.result and state.result.areas[state.areaIdx]
  local mapId = state.zone and state.zone.id ~= 0 and state.zone.id or (sel and sel.mapId) or nil

  if not mapId then
    f.bgArt:Hide()
    f.previewArt:Hide()
    Map.DrawRoute(f.previewArt.map, nil, 0, 0, false)
    f.previewHint:SetText("Search an item above, or pick a zone, to see it on the map.")
    f.previewHint:Show()
    return
  end
  f.previewArt:Show()
  local okBg = f.bgArt:SetMap(mapId, f:GetWidth() - 8, f:GetHeight() - 8)
  if okBg then f.bgArt:Show() else f.bgArt:Hide() end
  local ok = f.previewArt:SetMap(mapId, PREVIEW_W, PREVIEW_H)
  -- the map keeps its proportions, so shrink the border and the clip to it and centre the result
  local art = f.previewArt
  local w, h = ok and art.w or PREVIEW_W, ok and art.h or PREVIEW_H
  f.preview:SetSize(w + 4, h + 4)
  f.preview:ClearAllPoints()
  f.preview:SetPoint("TOPLEFT", 12 + (PREVIEW_W - w) / 2, -92)
  art.clip:SetSize(w, h)
  if ok then
    art.map:ClearAllPoints()
    art.map:SetPoint("TOPLEFT", art.clip, "TOPLEFT", 0, 0)
  end
  f.previewHint:SetShown(not ok)
  if not ok then f.previewHint:SetText("No map art available for this zone.") end

  local n = 0
  if ok and state.result then
    local W, H = f.previewArt.w, f.previewArt.h
    for i, a in ipairs(state.result.areas) do
      if a.mapId == mapId then
        n = n + 1
        local m = previewMarker(n)
        m.index = i
        local w, h = math.max(2 * a.rx * W, 12), math.max(2 * a.ry * H, 12)
        m:SetSize(w, h)
        m:ClearAllPoints()
        m:SetPoint("CENTER", f.previewArt.map, "TOPLEFT", a.x * W, -a.y * H)
        local r1, g1, b1, r2, g2, b2
        if i == state.areaIdx then r1, g1, b1, r2, g2, b2 = 0.1, 1, 0.3, 0.1, 0.9, 0.3
        elseif a.kind == "gather" then r1, g1, b1, r2, g2, b2 = 0.8, 0.4, 1, 0.7, 0.3, 1
        elseif a.kind == "vendor" then r1, g1, b1, r2, g2, b2 = 0.3, 0.7, 1, 0.2, 0.5, 1
        else r1, g1, b1, r2, g2, b2 = 1, 0.8, 0.1, 1, 0.7, 0.1 end
        m.edge:SetVertexColor(r1, g1, b1, 0.8)
        m.fill:SetVertexColor(r2, g2, b2, 0.4)
        m.num:SetText(i)
        m:Show()
      end
    end
  end
  for i = n + 1, #f.previewArt.markers do f.previewArt.markers[i]:Hide() end
  Map.DrawRoute(f.previewArt.map, sel, f.previewArt.w or 0, f.previewArt.h or 0,
    ok and sel ~= nil and sel.mapId == mapId and sel.kind ~= "vendor")
  updatePlayerDot()
end

local function pushToMap()
  if state.result and #state.result.areas > 0 then
    Map.SetAreas(nil, state.result.areas, state.areaIdx)
  else
    Map.SetAreas(nil, {}, 1)
  end
  refreshArt()
end

local function recompute()
  if state.zone and state.item then
    local radius = Planner.RADII[state.radiusIdx].value
    Jobs.Cancel(state.searchJob)
    Jobs.Cancel(state.suggestJob)
    state.searchJob = nil
    state.areaIdx = 1
    if isAnywhere() then
      -- vendors show at once, the zone-by-zone search finishes over the next frames
      state.searchJob = Planner.FindAnywhereAsync(state.item.id, radius, state.filter, function(res)
        state.result = res
        if state.areaIdx > #res.areas then state.areaIdx = 1 end
        renderDetails()
        pushToMap()
      end)
    else
      state.result = Planner.FindInZone(state.zone.id, state.item.id, radius, state.filter)
    end
    if Planner.SuggestCached(state.item.id, radius) == nil then
      state.suggestJob = Planner.SuggestAsync(state.item.id, radius, renderDetails)
    end
  else
    state.result = nil
  end
  frame.radiusButton:SetText("Area size: " .. Planner.RADII[state.radiusIdx].key)
  renderDetails()
  pushToMap()
end

local suppressSearch, dropdownWanted = false, false

local function zoneItems(zone)
  if zone.id == 0 then return Data.GetAllItems() end
  return Data.GetZoneItems(zone.id, state.filter)
end

-- With no zone chosen the search covers every item in the world; when the chosen zone has no match,
-- the search widens to the world; picking such an item switches the zone to Anywhere.
local function filteredItems()
  local catKey = Data.CATEGORIES[state.catIdx].key
  local function collect(list)
    local out = {}
    for _, it in ipairs(list) do
      if matches(it.name, itemFilter) and Data.InCategory(it.id, catKey) then out[#out + 1] = it end
    end
    return out
  end
  local zone = state.zone or ANYWHERE
  local out = collect(zoneItems(zone))
  if #out == 0 and zone.id ~= 0 then
    out = collect(Data.GetAllItems())
    return out, #out > 0
  end
  return out, false
end

local function itemInZone(zone, itemId)
  if not zone or zone.id == 0 then return true end
  for _, it in ipairs(zoneItems(zone)) do
    if it.id == itemId then return true end
  end
  return false
end
-- The item list is only a drop-down under the search box: shown while typing or browsing a category.
local function refreshItems()
  local f = frame
  f.itemList.selected = state.item and state.item.id or nil
  local show = dropdownWanted and (itemFilter ~= "" or state.catIdx ~= 1)
  if show then
    local data = filteredItems()
    f.itemList:SetData(data)
    f.dropdownEmpty:SetShown(#data == 0)
    f.dropdown:Show()
  else
    f.dropdown:Hide()
  end
end

local zoneDropWanted = false

-- The zone list is a drop-down too: it opens when the zone box is clicked or typed in.
local function refreshZoneDrop()
  local f = frame
  if zoneDropWanted then
    local out = {}
    for _, z in ipairs(zones) do
      if matches(z.name, zoneFilter) then out[#out + 1] = z end
    end
    f.zoneList.selected = state.zone and state.zone.id or nil
    f.zoneList:SetData(out)
    f.zoneDrop:Show()
  else
    f.zoneDrop:Hide()
  end
end

local function setZoneText(zone)
  suppressSearch = true
  frame.zoneSearch:SetText(zone and zone.name or "")
  suppressSearch = false
end

local function hideDropdown()
  dropdownWanted = false
  zoneDropWanted = false
  if frame then
    frame.dropdown:Hide()
    frame.zoneDrop:Hide()
  end
end

local function selectItem(item)
  state.item = item
  if item and (not state.zone or not itemInZone(state.zone, item.id)) then
    state.zone = ANYWHERE
    setZoneText(ANYWHERE)
    db().lastZone = ANYWHERE.id
  end
  itemFilter = ""
  suppressSearch = true
  frame.itemSearch:SetText(item and item.name or "")
  suppressSearch = false
  hideDropdown()
  db().lastItem = item and item.id or nil
  if item then FP.Plan.AddRecent(item.id) end
  recompute()
end

local function refreshFilterWidgets()
  local f, flt = frame, state.filter
  f.typeButton:SetText(flt.type or "Any type")
  local styles = { NOCASTER = "No casters", MELEE = "Melee only" }
  f.styleButton:SetText(styles[flt.style or ""] or "Any style")
  f.minBox:SetText(flt.minLevel and tostring(flt.minLevel) or "")
  f.maxBox:SetText(flt.maxLevel and tostring(flt.maxLevel) or "")
  f.eliteCheck:SetChecked(flt.noElite == true)
  f.unknownCheck:SetChecked(flt.skipUnknown == true)
end

filtersChanged = function()
  db().filter = state.filter
  refreshFilterWidgets()
  refreshItems()
  recompute()
end

local function selectZone(zone)
  state.zone = zone
  state.item = nil
  zoneFilter = ""
  setZoneText(zone)
  hideDropdown()
  db().lastZone = zone and zone.id or nil
  suppressSearch = true
  frame.itemSearch:SetText("")
  suppressSearch = false
  itemFilter = ""
  refreshItems()
  recompute()
end

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99FarmPlanner:|r " .. msg)
end

-- The selected result as a destination for the travel planner.
local function selectedDestination()
  local a = currentArea()
  if not a then return nil end
  local label = a.kind == "vendor" and a.vendor.name
    or ((state.item and state.item.name or "Farm area") .. " - " .. (a.zoneName or areaZoneName(a)))
  return { name = label, m = a.mapId, x = a.tx, y = a.ty }
end

-- ---------------------------------------------------------------------------
-- Frame
-- ---------------------------------------------------------------------------
local function build()
  local f = CreateFrame("Frame", "FarmPlannerFrame", UIParent, "BackdropTemplate")
  frame = f
  f:SetSize(1146, 660)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(200)
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  f:SetBackdropColor(0.08, 0.08, 0.08, 0.96)
  f:Hide()
  table.insert(UISpecialFrames, "FarmPlannerFrame")

  -- the selected zone's map, dimmed, behind everything else
  f.bgArt = FP.MapArt.Create(f, "cover", 0.28)
  f.bgArt.clip:SetPoint("TOPLEFT", 4, -4)
  f.bgArt.clip:SetPoint("BOTTOMRIGHT", -4, 4)
  f.bgArt.clip:Hide()

  f.preview = CreateFrame("Frame", nil, f, "BackdropTemplate")
  f.preview:SetSize(PREVIEW_W + 4, PREVIEW_H + 4)
  f.preview:SetPoint("TOPLEFT", 12, -92)
  f.preview:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f.preview:SetBackdropColor(0, 0, 0, 0.7)
  f.previewArt = FP.MapArt.Create(f.preview, "fit")
  f.previewArt.markers = {}
  -- white dot: where you stand, to check the preview against the real world map
  local me = CreateFrame("Frame", nil, f.previewArt.map)
  me:SetSize(10, 10)
  me:SetFrameLevel(f.previewArt.map:GetFrameLevel() + 6)
  me.tex = me:CreateTexture(nil, "OVERLAY")
  me.tex:SetAllPoints()
  me.tex:SetTexture(BLOB)
  me.tex:SetVertexColor(1, 1, 1, 1)
  me:Hide()
  f.previewArt.me = me
  local acc = 0
  f.preview:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    updatePlayerDot()
  end)
  f.previewArt.clip:SetPoint("TOPLEFT", 2, -2)
  f.previewArt.clip:SetSize(PREVIEW_W, PREVIEW_H)
  f.previewHint = f.preview:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.previewHint:SetPoint("CENTER")
  f.previewHint:SetWidth(420)
  f.previewHint:SetText("Search an item above, or pick a zone, to see it on the map.")

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("Advisor")

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  -- two tabs: the farm planner and the travel planner (a panel that covers the farm widgets)
  f.travel = FP.TravelUI.Create(f, { destination = selectedDestination })
  local function tab(text, x, which)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(80, 22)
    b:SetPoint("TOPLEFT", x, -10)
    b:SetFrameLevel(f:GetFrameLevel() + 90)
    b:SetText(text)
    b:SetScript("OnClick", function() f.selectTab(which) end)
    return b
  end
  f.farmTab = tab("Farm", 140, "farm")
  f.travelTab = tab("Travel", 224, "travel")
  f.selectTab = function(which)
    local travel = which == "travel"
    f.travel:SetShown(travel)
    f.farmTab:SetEnabled(travel)
    f.travelTab:SetEnabled(not travel)
    hideDropdown()
  end
  f.farmTab:SetEnabled(false)

  local function header(text, x)
    local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetPoint("TOPLEFT", x, -44)
    h:SetText(text)
  end
  header("Zone (optional)", 16)
  header("Item or reagent: search, then see where to go", 214)
  header("Details", 830)

  f.zoneSearch = createSearchBox(f, 12, -62, 196, function(text)
    if suppressSearch then return end
    zoneFilter = text
    zoneDropWanted = true
    dropdownWanted = false
    f.dropdown:Hide()
    refreshZoneDrop()
  end)
  f.zoneSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    zoneFilter = ""
    zoneDropWanted = true
    f.dropdown:Hide()
    refreshZoneDrop()
  end)
  f.zoneSearch:HookScript("OnEditFocusLost", function()
    if C_Timer and C_Timer.After then
      C_Timer.After(0.3, function()
        if not f.zoneDrop:IsMouseOver() and not f.zoneSearch:HasFocus() then
          zoneDropWanted = false
          f.zoneDrop:Hide()
          setZoneText(state.zone)
        end
      end)
    end
  end)
  f.zoneSearch:HookScript("OnEscapePressed", function()
    zoneDropWanted = false
    f.zoneDrop:Hide()
    setZoneText(state.zone)
  end)
  f.zoneSearch:HookScript("OnEnterPressed", function()
    local first = f.zoneDrop:IsShown() and f.zoneList.data[1]
    if first then selectZone(first) end
  end)
  f.zoneDrop = CreateFrame("Frame", nil, f, "BackdropTemplate")
  f.zoneDrop:SetSize(200, 262)
  f.zoneDrop:SetPoint("TOPLEFT", 12, -86)
  f.zoneDrop:SetFrameStrata("TOOLTIP")
  f.zoneDrop:EnableMouse(true)
  f.zoneDrop:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f.zoneDrop:SetBackdropColor(0.03, 0.03, 0.03, 0.98)
  f.zoneDrop:Hide()
  f.zoneList = createList(f.zoneDrop, 4, -4, 200, 254, false, selectZone)
  f.zoneList.render = function(row, d)
    row.text:SetText(d.name)
    row.text:SetTextColor(1, 1, 1)
  end

  f.itemSearch = createSearchBox(f, 210, -62, 330, function(text)
    if suppressSearch then return end
    itemFilter = text
    dropdownWanted = true
    zoneDropWanted = false
    f.zoneDrop:Hide()
    refreshItems()
  end)
  f.itemSearch:HookScript("OnEditFocusGained", function(self)
    self:HighlightText()
    dropdownWanted = true
    zoneDropWanted = false
    f.zoneDrop:Hide()
    refreshItems()
  end)
  f.itemSearch:HookScript("OnEditFocusLost", function()
    if C_Timer and C_Timer.After then
      C_Timer.After(0.3, function()
        if not f.dropdown:IsMouseOver() and not f.itemSearch:HasFocus() then hideDropdown() end
      end)
    end
  end)
  f.itemSearch:HookScript("OnEscapePressed", hideDropdown)
  f.itemSearch:HookScript("OnEnterPressed", function()
    -- Enter picks the first match
    local first = f.dropdown:IsShown() and f.itemList.data[1]
    if first then selectItem(first) end
  end)
  f.catButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.catButton:SetSize(110, 22)
  f.catButton:SetPoint("TOPLEFT", 548, -61)
  f.catButton:SetText(Data.CATEGORIES[state.catIdx].text)
  f.catButton:SetScript("OnClick", function(self)
    state.catIdx = state.catIdx % #Data.CATEGORIES + 1
    db().catIdx = state.catIdx
    self:SetText(Data.CATEGORIES[state.catIdx].text)
    dropdownWanted = true
    refreshItems()
  end)
  f.catButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Only list items from one kind of source: herbs, ore, skinning or vendors. Click to cycle.\nFishing is not available (no data source).", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  f.catButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- the drop-down with the matches, drawn above everything else
  f.dropdown = CreateFrame("Frame", nil, f, "BackdropTemplate")
  f.dropdown:SetSize(340, 262)
  f.dropdown:SetPoint("TOPLEFT", 214, -86)
  f.dropdown:SetFrameStrata("TOOLTIP")
  f.dropdown:EnableMouse(true)
  f.dropdown:SetBackdrop({
    bgFile = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f.dropdown:SetBackdropColor(0.03, 0.03, 0.03, 0.98)
  f.dropdown:Hide()
  f.dropdownEmpty = f.dropdown:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.dropdownEmpty:SetPoint("TOP", 0, -12)
  f.dropdownEmpty:SetText("No item matches.")
  f.itemList = createList(f.dropdown, 4, -4, 340, 254, true, selectItem)
  f.itemList.render = function(row, d)
    local name, quality, icon = Data.GetItemInfo(d.id)
    row.icon:SetTexture(icon or QUESTION_MARK)
    row.text:SetText(d.name)
    row.text:SetTextColor(Data.ItemColor(quality or d.quality))
  end

  f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.summary:SetPoint("TOPLEFT", 830, -66)
  f.summary:SetSize(300, 34)
  f.summary:SetJustifyH("LEFT")
  f.summary:SetJustifyV("TOP")

  f.radiusButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.radiusButton:SetSize(96, 22)
  f.radiusButton:SetPoint("TOPLEFT", 830, -102)
  f.radiusButton:SetScript("OnClick", function()
    state.radiusIdx = state.radiusIdx % #Planner.RADII + 1
    db().radiusIdx = state.radiusIdx
    recompute()
  end)
  f.radiusButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Size of the farming area (S / M / L). Click to cycle.")
    GameTooltip:Show()
  end)
  f.radiusButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local function tip(btn, text)
    btn:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(text, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end

  f.typeButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.typeButton:SetSize(96, 22)
  f.typeButton:SetPoint("TOPLEFT", 930, -102)
  f.typeButton:SetScript("OnClick", function()
    local cur = state.filter.type
    local idx = 0
    for i, t in ipairs(Data.TYPES) do if t == cur then idx = i end end
    state.filter.type = Data.TYPES[idx + 1]
    filtersChanged()
  end)
  tip(f.typeButton, "Creature type of the mobs to farm. Click to cycle.\nType comes from what you have targeted or moused over, otherwise it is guessed from the mob's name.")

  f.styleButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.styleButton:SetSize(104, 22)
  f.styleButton:SetPoint("TOPLEFT", 1026, -102)
  f.styleButton:SetScript("OnClick", function()
    local order = { [""] = "NOCASTER", NOCASTER = "MELEE", MELEE = "" }
    local nxt = order[state.filter.style or ""]
    state.filter.style = nxt ~= "" and nxt or nil
    filtersChanged()
  end)
  tip(f.styleButton, "Any: all mobs.\nNo casters: skip spellcasters.\nMelee only: skip casters and ranged attackers.\nBased on mana seen on your target and on name keywords.")

  local lvlLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lvlLabel:SetPoint("TOPLEFT", 830, -134)
  lvlLabel:SetText("Mob level:")

  local function levelBox(x, key)
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(34, 20)
    box:SetPoint("TOPLEFT", x, -130)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetScript("OnTextChanged", function(self, userInput)
      if not userInput then return end
      state.filter[key] = tonumber(self:GetText())
      filtersChanged()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
  end
  f.minBox = levelBox(898, "minLevel")
  local dash = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  dash:SetPoint("TOPLEFT", 938, -134)
  dash:SetText("-")
  f.maxBox = levelBox(950, "maxLevel")

  local myLevel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  myLevel:SetSize(130, 22)
  myLevel:SetPoint("TOPLEFT", 1000, -129)
  myLevel:SetText("My level -3 / +2")
  myLevel:SetScript("OnClick", function()
    local lvl = UnitLevel("player") or 1
    state.filter.minLevel, state.filter.maxLevel = math.max(1, lvl - 3), lvl + 2
    filtersChanged()
  end)
  tip(myLevel, "Set the level range around your own level.\nClear both boxes to turn level filtering off.")

  local function check(x, y, text, key, tooltip)
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    label:SetText(text)
    cb:SetScript("OnClick", function(self)
      state.filter[key] = self:GetChecked() and true or nil
      filtersChanged()
    end)
    tip(cb, tooltip)
    return cb
  end
  f.eliteCheck = check(826, -154, "Hide elites", "noElite", "Skip elite mobs.")
  f.unknownCheck = check(940, -154, "Hide unknown level", "skipUnknown",
    "LootInsight only knows the level of mobs somebody has met. Tick this to skip mobs with unknown level.")

  f.areaButtons = {}
  for i = 1, 9 do
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(262, 20)
    b:SetPoint("TOPLEFT", 14 + ((i - 1) % 3) * 266, -490 - math.floor((i - 1) / 3) * 22)
    b:SetScript("OnClick", function()
      state.areaIdx = i
      renderDetails()
      Map.Select(i)
      refreshArt()
    end)
    b:SetScript("OnEnter", function(self)
      local a = state.result and state.result.areas[i]
      if not a then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if a.kind == "vendor" then
        GameTooltip:SetText(string.format("%s - %s (%s)", a.vendor.name, areaZoneName(a), distanceText(a.distance)))
      elseif a.kind == "gather" then
        GameTooltip:SetText(string.format("Gathering - %s", areaZoneName(a)))
      else
        GameTooltip:SetText(string.format("%s - %s", areaZoneName(a), colorChance(a.chance)))
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.areaButtons[i] = b
  end

  f.details = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.details:SetPoint("TOPLEFT", 830, -190)
  f.details:SetSize(300, 420)
  f.details:SetJustifyH("LEFT")
  f.details:SetJustifyV("TOP")
  f.details:SetSpacing(2)

  local function actionButton(text, x, onClick)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(96, 26)
    b:SetPoint("BOTTOMLEFT", x, 16)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end

  f.mapButton = actionButton("Show on map", 830, function()
    local a = currentArea()
    if not a then return end
    pushToMap()
    Map.OpenZone(a.mapId)
  end)
  f.goButton = actionButton("Navigate", 930, function()
    local a = currentArea()
    if not a then return end
    pushToMap()
    local title
    if a.kind == "vendor" then
      title = string.format("%s sells %s", a.vendor.name, state.item.name)
    elseif a.kind == "gather" then
      title = string.format("Gather %s", state.item.name)
    else
      title = string.format("Farm %s (%s)", state.item.name, colorChance(a.chance))
    end
    local method = Map.Navigate(a, title)
    if method and a.kind ~= "vendor" then
      FP.Session.Prepare(a, state.item.id, state.item.name)
    end
    Map.OpenZone(a.mapId)
    if method then
      chat(string.format("navigating to %s in %s via %s.",
        a.kind == "vendor" and a.vendor.name or ("area #" .. state.areaIdx), areaZoneName(a), method))
    else
      chat("could not set a waypoint (TomTom missing and map pin unavailable).")
    end
    f:Hide()
  end)
  actionButton("Clear", 1030, function() Map.Clear() end)

  local function smallButton(text, x, y, w, tooltip, onClick)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    tip(b, tooltip)
    return b
  end
  f.favButton = smallButton("Favourite", 14, -566, 96, "Mark this item as a favourite. Use the Favourites category next to the search box to find it quickly.", function()
    if not state.item then return end
    FP.Plan.ToggleFavorite(state.item.id)
    renderDetails()
    if Data.CATEGORIES[state.catIdx].key == "fav" then filtersChanged() end
  end)
  f.listButton = smallButton("Add to list", 112, -566, 96, "Add or remove this item on your shopping list. The Plan list button then finds the one zone that covers most of the list.", function()
    if not state.item then return end
    if FP.Plan.ListHas(state.item.id) then FP.Plan.ListRemove(state.item.id) else FP.Plan.ListAdd(state.item.id) end
    renderDetails()
    if Data.CATEGORIES[state.catIdx].key == "list" then filtersChanged() end
  end)
  f.planButton = smallButton("Plan list", 210, -566, 96, "Find the best zone for everything on your shopping list and walk you through the stops. Continue with /farm next.", function()
    f:Hide()
    FP.Plan.Run()
  end)
  f.tripButton = smallButton("Trip: farm + vendor", 308, -566, 150, "Navigate to this area, then on to the nearest vendor that sells the item. Type /farm next to go to the next stop.", function()
    local a = currentArea()
    if not a or not state.item then return end
    local stops = FP.Plan.TripFor(state.item.id, a)
    if #stops == 0 then return end
    FP.Plan.StartTrip(stops)
    if a.kind ~= "vendor" then FP.Session.Prepare(a, state.item.id, state.item.name) end
    Map.OpenZone(a.mapId)
    f:Hide()
  end)
  smallButton("Next stop", 460, -566, 90, "Go to the next stop of your trip (same as /farm next).", function() FP.Plan.Next() end)
  f.routeButton = smallButton("Route", 552, -566, 56, "How to get to the selected area fastest: hearthstone, flight points, boats or riding. Opens the Travel tab.", function()
    UI.ShowTravel(selectedDestination())
  end)

  local hudButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  hudButton:SetSize(120, 22)
  hudButton:SetPoint("TOPRIGHT", -34, -9)
  hudButton:SetText("Session HUD")
  hudButton:SetScript("OnClick", function() FP.Session.ToggleHUD() end)
  hudButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Show or hide the farming session window (time, xp, gold, items). The timer starts automatically when you reach the area you navigated to.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  hudButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local historyButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  historyButton:SetSize(110, 22)
  historyButton:SetPoint("RIGHT", hudButton, "LEFT", -6, 0)
  historyButton:SetText("Session history")
  historyButton:SetScript("OnClick", function() FP.History.Toggle() end)
  tip(historyButton, "Your saved farming sessions: time, drops, xp and gold, with the rate per hour. Also /farm history.")

  -- click anywhere else closes the drop-downs (edit boxes keep focus on clicks elsewhere, so poll the mouse)
  local closer = CreateFrame("Frame", nil, f)
  closer:SetScript("OnUpdate", function()
    if not (f.dropdown:IsShown() or f.zoneDrop:IsShown()) then return end
    if not IsMouseButtonDown("LeftButton") then return end
    if f.dropdown:IsMouseOver() or f.zoneDrop:IsMouseOver() or f.itemSearch:IsMouseOver()
      or f.zoneSearch:IsMouseOver() or f.catButton:IsMouseOver() then return end
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    hideDropdown()
    setZoneText(state.zone)
  end)
  f:SetScript("OnHide", function()
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    hideDropdown()
  end)

  f:SetScript("OnShow", function()
    f.itemSearch:ClearFocus()
    f.zoneSearch:ClearFocus()
    hideDropdown()
    -- the caches stay valid for a couple of minutes; reopening is instant
    if not lastReset or GetTime() - lastReset > 120 then
      lastReset = GetTime()
      Data.ResetCache()
      Planner.ResetSuggestions()
    end
    zones = Data.GetZones()
    table.insert(zones, 1, ANYWHERE)
    if #zones <= 1 then
      chat("no zones found. LootInsight must be installed and enabled (it provides the spawn data); run /farm debug for details.")
    end
    local want = state.zone and state.zone.id or db().lastZone
    if want then
      for _, z in ipairs(zones) do
        if z.id == want then
          local keep = state.item
          selectZone(z)
          if keep or db().lastItem then
            local id = keep and keep.id or db().lastItem
            for _, it in ipairs(zoneItems(z)) do
              if it.id == id then selectItem(it) break end
            end
          end
          break
        end
      end
    end
    setZoneText(state.zone)
    hideDropdown()
    renderDetails()
  end)

  state.radiusIdx = db().radiusIdx or 2
  state.filter = db().filter or {}
  state.catIdx = Data.CATEGORIES[db().catIdx or 1] and (db().catIdx or 1) or 1
  f.catButton:SetText(Data.CATEGORIES[state.catIdx].text)
  refreshFilterWidgets()
  if not Planner.RADII[state.radiusIdx] then state.radiusIdx = 2 end
  f.radiusButton:SetText("Area size: " .. Planner.RADII[state.radiusIdx].key)
  renderDetails()
end

local function ensureFrame()
  if frame then return true end
  local ok, err = pcall(build)
  if not ok then
    -- a half-built window would show up empty next time: throw it away and say why
    if frame then frame:Hide() end
    frame = nil
    chat("the window could not be built: " .. tostring(err))
    return false
  end
  return true
end

function UI.Toggle()
  if not Data.IsAvailable() then
    chat("LootInsight not found: drop areas are unavailable, only vendor search works. Install LootInsight for drops.")
  end
  if not ensureFrame() then return end
  if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- Opens the Travel tab, optionally with a destination { name, m, x, y }.
function UI.ShowTravel(dest)
  if not ensureFrame() then return end
  frame:Show()
  frame.selectTab("travel")
  if dest then frame.travel:SetDestination(dest) end
end

-- Opens the window on one item, searching the whole world ("Anywhere").
function UI.ShowItem(item)
  if not ensureFrame() then return end
  state.zone, state.item = nil, nil
  state.catIdx = 1
  db().catIdx, db().lastZone, db().lastItem = 1, ANYWHERE.id, item.id
  frame.catButton:SetText(Data.CATEGORIES[1].text)
  frame.itemSearch:SetText("")
  if frame:IsShown() then
    frame:GetScript("OnShow")(frame)
  else
    frame:Show()
  end
  if not state.item or state.item.id ~= item.id then selectItem(item) end
end
