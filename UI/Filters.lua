local _, FP = ...

-- Mob filter controls in the search row: level range, difficulty band, creature type,
-- fighting style, and Hide Elites. Changing any filter refreshes the item list and recomputes.
local UI, Layout, Widgets = FP.UI, FP.Layout, FP.Widgets
local Data, Planner = FP.Data, FP.Planner
local state = UI.state

local function getDb()
  return FP.DB.Get()
end

local DIFFICULTY_BANDS = {
  { key = "green", text = "|cff40ff40Green|r (easy)" },
  { key = "yellow", text = "|cffffd100Yellow|r (even)" },
  { key = "orange", text = "|cffff8000Orange|r (hard)" },
  { key = "red", text = "|cffff2626Red|r (very hard)" },
}

local function formatLevelChipText(filter)
  local rangeText
  if filter.minLevel and filter.maxLevel then
    rangeText = filter.minLevel .. "-" .. filter.maxLevel
  elseif filter.minLevel then
    rangeText = filter.minLevel .. "+"
  elseif filter.maxLevel then
    rangeText = "up to " .. filter.maxLevel
  else
    rangeText = "any"
  end
  return "Level: " .. rangeText .. ((filter.type or filter.style) and " +" or "")
end

function UI.RefreshFilterWidgets()
  local frame, filter = UI.frame, state.filter
  frame.typeDropdown:SetSelected(1)
  for i, creatureType in ipairs(Data.TYPES) do
    if creatureType == filter.type then frame.typeDropdown:SetSelected(i + 1) end
  end
  frame.styleDropdown:SetSelected(({ NOCASTER = 2, MELEE = 3 })[filter.style or ""] or 1)
  frame.minBox:SetText(filter.minLevel and tostring(filter.minLevel) or "")
  frame.maxBox:SetText(filter.maxLevel and tostring(filter.maxLevel) or "")

  local selectedBand = 1
  local playerLevel = FP.Compat.GetPlayerLevel() or 1
  for i, band in ipairs(DIFFICULTY_BANDS) do
    local lo, hi = Planner.BandRange(band.key, playerLevel)
    if filter.minLevel == lo and filter.maxLevel == hi then selectedBand = i + 1 end
  end
  frame.bandDropdown:SetSelected(selectedBand)
  frame.levelPill:SetText(formatLevelChipText(filter))
  frame.levelPill:SetChecked(filter.minLevel ~= nil or filter.maxLevel ~= nil or filter.type ~= nil or filter.style ~= nil)
  frame.eliteCheck:SetChecked(filter.noElite == true)
  filter.skipUnknown = nil
end

function UI.FiltersChanged()
  getDb().filter = state.filter
  UI.RefreshFilterWidgets()
  UI.RefreshItems()
  UI.Recompute()
end

function UI.BuildFilters(frame)
  local popup = Widgets.Popup(frame, Layout.FILTER_POP_W, Layout.FILTER_POP_H, Layout.LEVEL_X, Layout.DROPDOWN_Y)
  frame.filterPop = popup

  frame.levelPill = Widgets.Pill(frame, "Level: any", Layout.LEVEL_X, Layout.PILL_Y, Layout.LEVEL_W, Layout.PILL_H, false, function()
    if popup:IsShown() then
      popup:Hide()
    else
      UI.HideDropdown()
      popup:Show()
    end
  end, "Mob level, creature type and fighting style of the mobs to farm. Lit when one of them is set.")

  local dropdownWidth = 104
  local typeOptions = { { text = "Any type" } }
  for _, creatureType in ipairs(Data.TYPES) do typeOptions[#typeOptions + 1] = { text = creatureType } end
  frame.typeDropdown = Widgets.Dropdown(popup, 10, -70, dropdownWidth, typeOptions, function(index)
    state.filter.type = Data.TYPES[index - 1]
    UI.FiltersChanged()
  end, "Creature type of the mobs to farm.\nType comes from what you have targeted or moused over, otherwise it is guessed from the mob's name.")

  local styleKeys = { [1] = false, [2] = "NOCASTER", [3] = "MELEE" }
  frame.styleDropdown = Widgets.Dropdown(
    popup,
    10 + dropdownWidth + 4,
    -70,
    dropdownWidth,
    { { text = "Any style" }, { text = "No casters" }, { text = "Melee only" } },
    function(index)
      state.filter.style = styleKeys[index] or nil
      UI.FiltersChanged()
    end,
    "Any: all mobs.\nNo casters: skip spellcasters.\nMelee only: skip casters and ranged attackers.\nBased on mana seen on your target and on name keywords."
  )

  local levelLabel = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  levelLabel:SetPoint("TOPLEFT", 10, -16)
  levelLabel:SetText("Mob level:")

  local function createLevelBox(offsetX, filterKey)
    local box = CreateFrame("EditBox", nil, popup, "InputBoxTemplate")
    box:SetSize(34, 20)
    box:SetPoint("TOPLEFT", offsetX, -12)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetScript("OnTextChanged", function(self, isUserInput)
      if not isUserInput then return end
      state.filter[filterKey] = tonumber(self:GetText())
      UI.FiltersChanged()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
  end

  frame.minBox = createLevelBox(80, "minLevel")
  local dash = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  dash:SetPoint("TOPLEFT", 120, -16)
  dash:SetText("-")
  frame.maxBox = createLevelBox(132, "maxLevel")

  local bandOptions = { { text = "Custom" } }
  for _, band in ipairs(DIFFICULTY_BANDS) do bandOptions[#bandOptions + 1] = { text = band.text } end
  frame.bandDropdown = Widgets.Dropdown(popup, 10, -42, 2 * dropdownWidth + 4, bandOptions, function(index)
    if index == 1 then return end
    local lo, hi = Planner.BandRange(DIFFICULTY_BANDS[index - 1].key, FP.Compat.GetPlayerLevel() or 1)
    state.filter.minLevel, state.filter.maxLevel = lo, hi
    UI.FiltersChanged()
  end, "Pick the mob level range by difficulty for your level:\nGreen is easy, yellow even, orange hard, red very hard.\nShows Custom when you type your own levels.")

  local dropdowns = { frame.typeDropdown, frame.styleDropdown, frame.bandDropdown }
  for _, dropdown in ipairs(dropdowns) do
    dropdown.onOpen = function()
      for _, other in ipairs(dropdowns) do
        if other ~= dropdown then other:Close() end
      end
    end
  end

  frame.eliteCheck = Widgets.Pill(frame, "Hide Elites", Layout.ELITE_X, Layout.PILL_Y, Layout.ELITE_W, Layout.PILL_H, true, function(checked)
    state.filter.noElite = checked or nil
    UI.FiltersChanged()
  end, "Skip elite mobs.")
  frame.filterWidgets = { frame.levelPill, frame.eliteCheck }
end

function UI.ShowFilters(visible)
  local frame = UI.frame
  if not frame.filterWidgets then return end
  for _, widget in ipairs(frame.filterWidgets) do widget:SetShown(visible) end
  if not visible then frame.filterPop:Hide() end
end
