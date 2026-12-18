local ADDON, FP = ...

-- The filter controls in the right column of the farm window: area size, creature type, caster style,
-- mob level range and the elite / unknown-level switches. Changing any of them recomputes the results.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner = FP.Data, FP.Planner
local state = UI.state

local function db() return FP.DB.Get() end

local BANDS = {
  { key = "green", text = "|cff40ff40Green|r (easy)" },
  { key = "yellow", text = "|cffffd100Yellow|r (even)" },
  { key = "orange", text = "|cffff8000Orange|r (hard)" },
  { key = "red", text = "|cffff2626Red|r (very hard)" },
}

-- The text of the level chip: the range typed or picked, with a plus when a type or style filter is also on.
local function levelText(flt)
  local text
  if flt.minLevel and flt.maxLevel then text = flt.minLevel .. "-" .. flt.maxLevel
  elseif flt.minLevel then text = flt.minLevel .. "+"
  elseif flt.maxLevel then text = "up to " .. flt.maxLevel
  else text = "any" end
  return "Level: " .. text .. ((flt.type or flt.style) and " +" or "")
end

-- Shows the current filter values on the widgets.
function UI.RefreshFilterWidgets()
  local f, flt = UI.frame, state.filter
  f.typeDropdown:SetSelected(1)
  for i, t in ipairs(Data.TYPES) do if t == flt.type then f.typeDropdown:SetSelected(i + 1) end end
  f.styleDropdown:SetSelected(({ NOCASTER = 2, MELEE = 3 })[flt.style or ""] or 1)
  f.minBox:SetText(flt.minLevel and tostring(flt.minLevel) or "")
  f.maxBox:SetText(flt.maxLevel and tostring(flt.maxLevel) or "")
  -- show the band the range matches, otherwise Custom
  local sel, lvl = 1, FP.Compat.PlayerLevel() or 1
  for i, b in ipairs(BANDS) do
    local lo, hi = Planner.BandRange(b.key, lvl)
    if flt.minLevel == lo and flt.maxLevel == hi then sel = i + 1 end
  end
  f.bandDropdown:SetSelected(sel)
  f.levelPill:SetText(levelText(flt))
  f.levelPill:SetChecked(flt.minLevel ~= nil or flt.maxLevel ~= nil or flt.type ~= nil or flt.style ~= nil)
  f.eliteCheck:SetChecked(flt.noElite == true)
  flt.skipUnknown = nil
end

-- Call after changing state.filter: saves it, refreshes the item list and recomputes the results.
function UI.FiltersChanged()
  db().filter = state.filter
  UI.RefreshFilterWidgets()
  UI.RefreshItems()
  UI.Recompute()
end

-- The chips at the end of the search row: the mob level (which opens the rest of the mob filters below it), hide
-- mob level, hide elites. Mobs of unknown level are always hidden.
function UI.BuildFilters(f)
  local pop = W.Popup(f, L.FILTER_POP_W, L.FILTER_POP_H, L.LEVEL_X, L.DROPDOWN_Y)
  f.filterPop = pop

  f.levelPill = W.Pill(f, "Level: any", L.LEVEL_X, L.PILL_Y, L.LEVEL_W, L.PILL_H, false, function()
    if pop:IsShown() then
      pop:Hide()
    else
      UI.HideDropdown()
      pop:Show()
    end
  end, "Mob level, creature type and fighting style of the mobs to farm. Lit when one of them is set.")

  local typeOptions = { { text = "Any type" } }
  for _, t in ipairs(Data.TYPES) do typeOptions[#typeOptions + 1] = { text = t } end
  local DD_W = 104
  f.typeDropdown = W.Dropdown(pop, 10, -70, DD_W, typeOptions, function(i)
    state.filter.type = Data.TYPES[i - 1]
    UI.FiltersChanged()
  end, "Creature type of the mobs to farm.\nType comes from what you have targeted or moused over, otherwise it is guessed from the mob's name.")

  local styleKeys = { [1] = false, [2] = "NOCASTER", [3] = "MELEE" }
  f.styleDropdown = W.Dropdown(pop, 10 + DD_W + 4, -70, DD_W, 
    { { text = "Any style" }, { text = "No casters" }, { text = "Melee only" } }, function(i)
      state.filter.style = styleKeys[i] or nil
      UI.FiltersChanged()
    end, "Any: all mobs.\nNo casters: skip spellcasters.\nMelee only: skip casters and ranged attackers.\nBased on mana seen on your target and on name keywords.")

  local lvlLabel = pop:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lvlLabel:SetPoint("TOPLEFT", 10, -16)
  lvlLabel:SetText("Mob level:")

  local function levelBox(bx, key)
    local box = CreateFrame("EditBox", nil, pop, "InputBoxTemplate")
    box:SetSize(34, 20)
    box:SetPoint("TOPLEFT", bx, -12)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetScript("OnTextChanged", function(self, userInput)
      if not userInput then return end
      state.filter[key] = tonumber(self:GetText())
      UI.FiltersChanged()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
  end
  f.minBox = levelBox(80, "minLevel")
  local dash = pop:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  dash:SetPoint("TOPLEFT", 120, -16)
  dash:SetText("-")
  f.maxBox = levelBox(132, "maxLevel")

  local bandOptions = { { text = "Custom" } }
  for _, b in ipairs(BANDS) do bandOptions[#bandOptions + 1] = { text = b.text } end
  f.bandDropdown = W.Dropdown(pop, 10, -42, 2 * DD_W + 4, bandOptions, function(i)
    if i == 1 then return end
    local lo, hi = Planner.BandRange(BANDS[i - 1].key, FP.Compat.PlayerLevel() or 1)
    state.filter.minLevel, state.filter.maxLevel = lo, hi
    UI.FiltersChanged()
  end, "Pick the mob level range by difficulty for your level:\nGreen is easy, yellow even, orange hard, red very hard.\nShows Custom when you type your own levels.")
  -- one list open at a time
  local dropdowns = { f.typeDropdown, f.styleDropdown, f.bandDropdown }
  for _, d in ipairs(dropdowns) do
    d.onOpen = function()
      for _, other in ipairs(dropdowns) do if other ~= d then other:Close() end end
    end
  end

  f.eliteCheck = W.Pill(f, "Hide Elites", L.ELITE_X, L.PILL_Y, L.ELITE_W, L.PILL_H, true, function(checked)
    state.filter.noElite = checked or nil
    UI.FiltersChanged()
  end, "Skip elite mobs.")
  f.filterWidgets = { f.levelPill, f.eliteCheck }
end

-- Shows or hides the mob filters (they do not apply to farm lists or NPCs).
function UI.ShowFilters(on)
  local f = UI.frame
  if not f.filterWidgets then return end
  for _, w in ipairs(f.filterWidgets) do w:SetShown(on) end
  if not on then f.filterPop:Hide() end
end
