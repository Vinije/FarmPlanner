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
  f.eliteCheck:SetChecked(flt.noElite == true)
  f.unknownCheck:SetChecked(flt.skipUnknown == true)
end

-- Call after changing state.filter: saves it, refreshes the item list and recomputes the results.
function UI.FiltersChanged()
  db().filter = state.filter
  UI.RefreshFilterWidgets()
  UI.RefreshItems()
  UI.Recompute()
end

function UI.BuildFilters(f)
  local x, y = L.RIGHT, L.FILTER_Y

  local DD_W, DD_GAP = 120, 8
  local first = L.SECTION_SIDE.x + (L.SECTION_SIDE.w - (2 * DD_W + DD_GAP)) / 2
  local typeOptions = { { text = "Any type" } }
  for _, t in ipairs(Data.TYPES) do typeOptions[#typeOptions + 1] = { text = t } end
  f.typeDropdown = W.Dropdown(f, first, y, DD_W, typeOptions, function(i)
    state.filter.type = Data.TYPES[i - 1]
    UI.FiltersChanged()
  end, "Creature type of the mobs to farm.\nType comes from what you have targeted or moused over, otherwise it is guessed from the mob's name.")
  f.typeButton = f.typeDropdown.button

  local styleKeys = { [1] = false, [2] = "NOCASTER", [3] = "MELEE" }
  f.styleDropdown = W.Dropdown(f, first + DD_W + DD_GAP, y, DD_W,
    { { text = "Any style" }, { text = "No casters" }, { text = "Melee only" } }, function(i)
      state.filter.style = styleKeys[i] or nil
      UI.FiltersChanged()
    end, "Any: all mobs.\nNo casters: skip spellcasters.\nMelee only: skip casters and ranged attackers.\nBased on mana seen on your target and on name keywords.")
  f.styleButton = f.styleDropdown.button
  f.typeDropdown.onOpen = function() f.styleDropdown:Close() end
  f.styleDropdown.onOpen = function() f.typeDropdown:Close() end

  local lvlLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lvlLabel:SetPoint("TOPLEFT", x, y - 32)
  lvlLabel:SetText("Mob level:")

  local function levelBox(bx, key)
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(34, 20)
    box:SetPoint("TOPLEFT", bx, y - 28)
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
  f.minBox = levelBox(x + 68, "minLevel")
  local dash = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  dash:SetPoint("TOPLEFT", x + 108, y - 32)
  dash:SetText("-")
  f.maxBox = levelBox(x + 120, "maxLevel")

  local bandOptions = { { text = "Custom" } }
  for _, b in ipairs(BANDS) do bandOptions[#bandOptions + 1] = { text = b.text } end
  f.bandDropdown = W.Dropdown(f, x + 170, y - 27, 130, bandOptions, function(i)
    if i == 1 then return end
    local lo, hi = Planner.BandRange(BANDS[i - 1].key, FP.Compat.PlayerLevel() or 1)
    state.filter.minLevel, state.filter.maxLevel = lo, hi
    UI.FiltersChanged()
  end, "Pick the mob level range by difficulty for your level:\nGreen is easy, yellow even, orange hard, red very hard.\nShows Custom when you type your own levels.")
  f.myLevel = f.bandDropdown.button
  f.bandDropdown.onOpen = function()
    f.typeDropdown:Close()
    f.styleDropdown:Close()
  end
  f.typeDropdown.onOpen = function() f.styleDropdown:Close(); f.bandDropdown:Close() end
  f.styleDropdown.onOpen = function() f.typeDropdown:Close(); f.bandDropdown:Close() end

  local function check(cx, text, key, tooltip)
    return W.Check(f, cx, y - 52, text, tooltip, function(checked)
      state.filter[key] = checked or nil
      UI.FiltersChanged()
    end)
  end
  f.eliteCheck = check(x - 4, "Hide elites", "noElite", "Skip elite mobs.")
  f.unknownCheck = check(x + 110, "Hide unknown level", "skipUnknown",
    "The level of some mobs is unknown. Tick this to skip them.")
  f.filterWidgets = { f.typeDropdown.button, f.styleDropdown.button, lvlLabel, f.minBox, dash, f.maxBox, f.myLevel,
    f.eliteCheck, f.unknownCheck }
end

-- Shows or hides the mob filters (they do not apply to farm lists), and the divider under them.
function UI.ShowFilters(on)
  local f = UI.frame
  if not f.filterWidgets then return end
  for _, w in ipairs(f.filterWidgets) do
    w:SetShown(on)
    if w.label then w.label:SetShown(on) end
  end
  if not on then
    f.typeDropdown:Close()
    f.styleDropdown:Close()
    f.bandDropdown:Close()
  end
  if f.divider then f.divider:SetShown(on) end
end
