local _, FP = ...

-- Settings page inside the main window: categories on the left, two-column controls on the right.
local Settings = {}
FP.Settings = Settings

local COL_WIDTH = 330
local ROW_HEIGHT = 24
local CATEGORY_LIST_WIDTH = 150

local function attachTooltip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function getRouteSettings()
  return FP.RouteView.Settings()
end

local function createCategory(parent, name, storeFn, applyFn)
  local category = {
    name = name,
    refreshers = {},
    col = 0,
    y = -4,
    store = storeFn or getRouteSettings,
    apply = applyFn or function() FP.RouteView.Apply() end,
  }

  local frame = CreateFrame("Frame", nil, parent)
  frame:SetPoint("TOPLEFT", CATEGORY_LIST_WIDTH + 24, -52)
  frame:SetPoint("BOTTOMRIGHT", -16, 12)
  frame:Hide()
  category.frame = frame

  local function placeWidget(widget, height, indent)
    widget:SetPoint("TOPLEFT", frame, "TOPLEFT", category.col * (COL_WIDTH + 24) + (indent or 0), category.y)
    category.y = category.y - height
  end

  function category:column()
    self.col = self.col + 1
    self.y = -4
  end

  function category:heading(text)
    if self.y < -4 then self.y = self.y - 8 end
    local label = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    placeWidget(label, 22)
    label:SetText(text)
  end

  function category:note(text, height)
    local label = self.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    label:SetWidth(COL_WIDTH)
    label:SetJustifyH("LEFT")
    placeWidget(label, height or 30)
    label:SetText(text)
  end

  function category:check(text, getValue, setValue, tooltip)
    local checkbox = CreateFrame("CheckButton", nil, self.frame, "UICheckButtonTemplate")
    checkbox:SetSize(22, 22)
    placeWidget(checkbox, ROW_HEIGHT - 2, 0)

    local label = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0)
    label:SetText(text)

    checkbox:SetScript("OnClick", function(box)
      setValue(box:GetChecked() and true or false)
      category.apply()
    end)
    if tooltip then attachTooltip(checkbox, tooltip) end

    self.refreshers[#self.refreshers + 1] = function()
      checkbox:SetChecked(getValue() and true or false)
    end
  end

  function category:cycle(label, key, options, formatFn, tooltip, customStore)
    local activeStore = customStore or category.store
    local button = FP.Widgets.NewButton(self.frame)
    button:SetSize(COL_WIDTH - 10, 22)
    placeWidget(button, ROW_HEIGHT + 2)
    button:SetScript("OnClick", function()
      local store = activeStore()
      store[key] = (store[key] or 1) % #options + 1
      category.apply()
      button:SetText(label .. ": " .. formatFn(store[key]))
    end)
    if tooltip then attachTooltip(button, tooltip) end

    self.refreshers[#self.refreshers + 1] = function()
      button:SetText(label .. ": " .. formatFn(activeStore()[key] or 1))
    end
  end

  function category:slider(label, key, minVal, maxVal, step, formatFn, tooltip)
    local slider = FP.Widgets.Slider(
      self.frame,
      self.col * (COL_WIDTH + 24),
      self.y,
      COL_WIDTH - 10,
      label,
      minVal,
      maxVal,
      step,
      function() return category.store()[key] end,
      function(value) category.store()[key] = value; category.apply() end,
      formatFn,
      tooltip
    )
    self.y = self.y - 44
    self.refreshers[#self.refreshers + 1] = function() slider:Refresh() end
  end

  function category:dropdown(label, options, getIndex, setIndex, tooltip)
    local heading = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    placeWidget(heading, 16)
    heading:SetText(label)

    local dropdown = FP.Widgets.Dropdown(
      self.frame,
      self.col * (COL_WIDTH + 24),
      self.y,
      COL_WIDTH - 10,
      options,
      function(index)
        setIndex(index)
        category.apply()
      end,
      tooltip
    )
    self.y = self.y - 30
    self.refreshers[#self.refreshers + 1] = function() dropdown:SetSelected(getIndex()) end
    return dropdown
  end

  function category:button(text, onClick, tooltip)
    local button = FP.Widgets.NewButton(self.frame)
    button:SetSize(COL_WIDTH - 10, 22)
    placeWidget(button, ROW_HEIGHT + 2)
    button:SetText(text)
    button:SetScript("OnClick", function()
      onClick()
      category:refresh()
    end)
    if tooltip then attachTooltip(button, tooltip) end
  end

  function category:refresh()
    for _, refreshFn in ipairs(self.refreshers) do refreshFn() end
  end

  return category
end

local function addRouteCheck(category, text, key, tooltip)
  category:check(
    text,
    function() return getRouteSettings()[key] end,
    function(value) getRouteSettings()[key] = value end,
    tooltip
  )
end

function Settings.Create(parent)
  local RouteView = FP.RouteView
  local page = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  page:SetPoint("TOPLEFT", 8, -(FP.Layout.HEADER_H + 2))
  page:SetPoint("BOTTOMRIGHT", -8, 8)
  page:SetFrameLevel(parent:GetFrameLevel() + 50)
  page:EnableMouse(true)
  page:Hide()

  local title = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -8)
  title:SetText("Settings")

  local backButton = FP.Widgets.NewButton(page)
  backButton:SetSize(120, 24)
  backButton:SetPoint("TOPRIGHT", -14, -8)
  backButton:SetText("Close settings")
  backButton:SetScript("OnClick", function() parent.selectTab("farm") end)

  local categories = {}
  local function registerCategory(name)
    local cat = createCategory(page, name)
    categories[#categories + 1] = cat
    return cat
  end

  -- Route
  local routeCat = registerCategory("Route")
  routeCat:heading("Minimap")
  addRouteCheck(routeCat, "Show the route on the minimap", "minimap",
    "Draws the walking loop of the selected area on your minimap. Select an area and press Navigate or Show on map first.")
  addRouteCheck(routeCat, "Walk the loops over real terrain", "walkLoops",
    "Orders the stops of a farm area by real walking cost and draws the loop along the walkable path, not straight lines. Needs the Shortest Path Forever addon.")
  routeCat:note(FP.Nav.Installed() and "Shortest Path Forever found." or "Install Shortest Path Forever to enable the real-terrain loops.")
  addRouteCheck(routeCat, "Mark the stops with dots", "dots",
    "A dot on every stop that is inside the minimap; the first stop is green.")
  routeCat:cycle("Minimap shape", "shape", RouteView.SHAPES, function(i) return RouteView.SHAPES[i] end,
    "Round or square, so the route is cut off at the edge of your minimap. Pick the one your minimap uses.")
  routeCat:note("The minimap scale is estimated from the zoom level; if the route looks off on a custom minimap, report which one.")
  routeCat:column()
  routeCat:heading("Line")
  routeCat:cycle("Colour", "color", RouteView.COLORS, function(i) return RouteView.COLORS[i].name end, "Colour of the route line.")
  routeCat:cycle("Thickness", "width", RouteView.WIDTHS, function(i) return RouteView.WIDTHS[i] .. " px" end, "Thickness of the route line.")
  routeCat:cycle("Opacity", "alpha", RouteView.ALPHAS, function(i) return string.format("%d%%", RouteView.ALPHAS[i] * 100) end, "How solid the route line is.")
  routeCat:heading("Also draw the route on")
  addRouteCheck(routeCat, "The world map", "world", "Off by default: the route is then only on the minimap.")

  -- Map areas
  local areaCat = registerCategory("Map areas")
  areaCat:heading("Farm areas (world map and preview)")
  areaCat:cycle("Fill colour", "fillColor", RouteView.AREA_COLORS, function(i) return RouteView.AREA_COLORS[i].name end,
    "Colour of the inside of the areas. Automatic follows the type of the area (see Colour mode).")
  areaCat:cycle("Fill opacity", "areaFill", RouteView.AREA_FILLS, function(i) return string.format("%d%%", RouteView.AREA_FILLS[i] * 100) end,
    "How strongly the inside of an area is coloured.")
  addRouteCheck(areaCat, "Draw the outline", "areaEdge", "The edge line of the areas.")
  areaCat:cycle("Border colour", "edgeColor", RouteView.AREA_COLORS, function(i) return RouteView.AREA_COLORS[i].name end,
    "Colour of the border line of the areas. Automatic follows the type of the area.")
  areaCat:cycle("Border thickness", "edgeWidth", RouteView.EDGE_WIDTHS, function(i) return RouteView.EDGE_WIDTHS[i] .. " px" end,
    "Thickness of the bright border line.")
  areaCat:cycle("Border glow", "edgeGlow", RouteView.GLOWS, function(i) return RouteView.GLOWS[i].name end,
    "The soft light around the border.")
  addRouteCheck(areaCat, "Show labels and numbers", "areaLabels", "Names on the world map and numbers on the preview.")
  areaCat:column()
  areaCat:heading("Colours")
  areaCat:cycle("Colour mode", "areaMode", RouteView.AREA_MODES, function(i) return RouteView.AREA_MODES[i] end,
    "By type: drops yellow, gathering purple, vendors blue. Single colour: every area uses the route colour (Route category). The selected area is always green.")
  areaCat:note("The selected area is always green.")

  -- General
  local generalCat = registerCategory("General")
  generalCat:heading("Units")
  generalCat:check("Show distances in meters (instead of yards)",
    function() return FP.Units.IsMetric() end,
    function(enabled)
      FP.Units.SetMetric(enabled)
      if FP.UI.frame then FP.UI.RenderDetails() end
    end,
    "The game works in yards. Turn this on to see meters (1 yard = 0.9144 m) in the results.")

  generalCat:heading("Minimap button")
  generalCat:check("Show the Farm & Travel Advisor button on the minimap",
    function()
      local minimap = FP.DB.Get().minimap
      return not (minimap and minimap.hide)
    end,
    function(visible)
      local db = FP.DB.Get()
      db.minimap = db.minimap or {}
      db.minimap.hide = not visible
      local icon = LibStub and LibStub("LibDBIcon-1.0", true)
      if icon then
        if visible then icon:Show("FarmPlanner") else icon:Hide("FarmPlanner") end
      end
    end,
    "Left-click the button to open the planner, right-click to clear the map marks. Drag it to move it around the minimap.")

  generalCat:heading("Session window")
  generalCat:check("Auto-start farm session on arrival (within 70 yd)",
    function() return FP.DB.Get().autoStartSession ~= false end,
    function(enabled) FP.DB.Get().autoStartSession = enabled end,
    "When on, reaching within 70 yards of any navigated farming destination (including stops in a farm list, excluding vendors) automatically starts the farming session.")
  generalCat:check("Count quest experience in sessions",
    function() return FP.DB.Get().countQuestXP == true end,
    function(enabled) FP.DB.Get().countQuestXP = enabled or nil end,
    "Off by default: experience from turning in quests is left out of the XP and XP/hour of a session, so only farming counts.")
  generalCat:cycle("Show the session window", "hudMode", FP.Session.HUD_MODES,
    function(i) return FP.Session.HUD_MODES[i] end,
    "When a session starts: shown when you navigate or start one (close it any time). Always: also shown at login. Never: only /farm hud opens it.",
    function() return FP.DB.Get() end)

  generalCat:heading("Navigation")
  local function formatAddonStatus(name, isInstalled)
    return isInstalled and name or (name .. " (not installed)")
  end
  generalCat:dropdown("Navigation addon", {
    { text = "Automatic" },
    { text = formatAddonStatus("Shortest Path Forever", FP.Nav.Installed() ~= nil) },
    { text = formatAddonStatus("TomTom", _G.TomTom ~= nil) },
    { text = "Map pin" },
  },
    function() return FP.Nav.Settings().mode end,
    function(index) FP.Nav.Settings().mode = index end,
    "Who guides you when you press Navigate. Automatic: Shortest Path Forever when it is installed (real terrain, its own tracker and arrow), else TomTom, else the game's map pin. Pick one to use it whenever it is installed.")
  generalCat:check("Navigate to every map pin I place",
    function() return FP.Nav.Settings().autoPin end,
    function(enabled) FP.Nav.Settings().autoPin = enabled end,
    "When on, placing a pin on the world map (Ctrl + click, or the game's own pin) starts navigating to it with the addon chosen above. The session window opens with the way.")
  generalCat:note("Without a pathfinding addon this addon only suggests steps (shown in the Details of the farm window) from straight lines between known points, not walkable paths. For precise navigation install Shortest Path Forever or a similar addon and select it here.", 64)

  generalCat:heading("Tooltips")
  generalCat:check("Show a \"farm here\" line on item tooltips",
    function() return not FP.DB.Get().noTooltip end,
    function(enabled) FP.DB.Get().noTooltip = (not enabled) or nil end,
    "Adds the best known farming spot to item tooltips (hold Shift on an item once to look it up).")

  local navButtons = {}
  local function selectCategory(index)
    for i, cat in ipairs(categories) do
      cat.frame:SetShown(i == index)
      navButtons[i]:SetEnabled(i ~= index)
    end
    categories[index]:refresh()
    page.current = index
  end

  for i, cat in ipairs(categories) do
    local button = FP.Widgets.NewButton(page)
    button:SetSize(CATEGORY_LIST_WIDTH, 26)
    button:SetPoint("TOPLEFT", 16, -52 - (i - 1) * 30)
    button:SetText(cat.name)
    button:SetScript("OnClick", function() selectCategory(i) end)
    navButtons[i] = button
  end

  page:SetScript("OnShow", function() selectCategory(page.current or 1) end)
  return page
end
