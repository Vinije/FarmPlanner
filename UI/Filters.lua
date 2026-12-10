local ADDON, FP = ...

-- The filter controls in the right column of the farm window: area size, creature type, caster style,
-- mob level range and the elite / unknown-level switches. Changing any of them recomputes the results.
local UI, L, W = FP.UI, FP.Layout, FP.Widgets
local Data, Planner = FP.Data, FP.Planner
local state = UI.state

local function db() return FP.DB.Get() end

-- Shows the current filter values on the widgets.
function UI.RefreshFilterWidgets()
  local f, flt = UI.frame, state.filter
  f.typeButton:SetText(flt.type or "Any type")
  local styles = { NOCASTER = "No casters", MELEE = "Melee only" }
  f.styleButton:SetText(styles[flt.style or ""] or "Any style")
  f.minBox:SetText(flt.minLevel and tostring(flt.minLevel) or "")
  f.maxBox:SetText(flt.maxLevel and tostring(flt.maxLevel) or "")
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

  f.radiusButton = W.Button(f, "", x, y, 96, 22, function()
    state.radiusIdx = state.radiusIdx % #Planner.RADII + 1
    db().radiusIdx = state.radiusIdx
    UI.Recompute()
  end, "Size of the farming area (S / M / L). Click to cycle.")

  f.typeButton = W.Button(f, "", x + 100, y, 96, 22, function()
    local cur = state.filter.type
    local idx = 0
    for i, t in ipairs(Data.TYPES) do if t == cur then idx = i end end
    state.filter.type = Data.TYPES[idx + 1]
    UI.FiltersChanged()
  end, "Creature type of the mobs to farm. Click to cycle.\nType comes from what you have targeted or moused over, otherwise it is guessed from the mob's name.")

  f.styleButton = W.Button(f, "", x + 196, y, 104, 22, function()
    local order = { [""] = "NOCASTER", NOCASTER = "MELEE", MELEE = "" }
    local nxt = order[state.filter.style or ""]
    state.filter.style = nxt ~= "" and nxt or nil
    UI.FiltersChanged()
  end, "Any: all mobs.\nNo casters: skip spellcasters.\nMelee only: skip casters and ranged attackers.\nBased on mana seen on your target and on name keywords.")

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

  W.Button(f, "My level -3 / +2", x + 170, y - 27, 130, 22, function()
    local lvl = FP.Compat.PlayerLevel() or 1
    state.filter.minLevel, state.filter.maxLevel = math.max(1, lvl - 3), lvl + 2
    UI.FiltersChanged()
  end, "Set the level range around your own level.\nClear both boxes to turn level filtering off.")

  local function check(cx, text, key, tooltip)
    return W.Check(f, cx, y - 52, text, tooltip, function(checked)
      state.filter[key] = checked or nil
      UI.FiltersChanged()
    end)
  end
  f.eliteCheck = check(x - 4, "Hide elites", "noElite", "Skip elite mobs.")
  f.unknownCheck = check(x + 110, "Hide unknown level", "skipUnknown",
    "LootInsight only knows the level of mobs somebody has met. Tick this to skip mobs with unknown level.")
end
