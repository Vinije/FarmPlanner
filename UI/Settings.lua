local ADDON, FP = ...

-- The settings page inside the main window: categories on the left, compact two-column controls on the right.
-- To add a setting, add one line to the category it belongs to in S.Create (or add a category).
local S = {}
FP.Settings = S

local COL_W, ROW_H = 330, 24
local LIST_W = 150

local function tip(w, text)
  w:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  w:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function route() return FP.RouteView.Settings() end

-- A category page: widgets are placed top to bottom in the current column; cat:column() starts the next one.
-- store() returns the table the category's settings live in (default: the route settings); apply() redraws
-- whatever shows them (default: the route display).
local function newCategory(parent, name, store, apply)
  local c = { name = name, refreshers = {}, col = 0, y = -4, store = store or route, apply = apply or function() FP.RouteView.Apply() end }
  c.frame = CreateFrame("Frame", nil, parent)
  c.frame:SetPoint("TOPLEFT", LIST_W + 24, -52)
  c.frame:SetPoint("BOTTOMRIGHT", -16, 12)
  c.frame:Hide()

  local function place(w, height, indent)
    w:SetPoint("TOPLEFT", c.frame, "TOPLEFT", c.col * (COL_W + 24) + (indent or 0), c.y)
    c.y = c.y - height
  end

  function c:column()
    self.col, self.y = self.col + 1, -4
  end

  function c:heading(text)
    if self.y < -4 then self.y = self.y - 8 end
    local h = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    place(h, 22)
    h:SetText(text)
  end

  function c:note(text, height)
    local n = self.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    n:SetWidth(COL_W)
    n:SetJustifyH("LEFT")
    place(n, height or 30)
    n:SetText(text)
  end

  -- get/set read and write the value; tooltip is optional
  function c:check(text, get, set, tooltip)
    local cb = CreateFrame("CheckButton", nil, self.frame, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    place(cb, ROW_H - 2, 0)
    local label = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    label:SetText(text)
    cb:SetScript("OnClick", function(box)
      set(box:GetChecked() and true or false)
      c.apply()
    end)
    if tooltip then tip(cb, tooltip) end
    self.refreshers[#self.refreshers + 1] = function() cb:SetChecked(get() and true or false) end
  end

  -- a button that steps through list; fmt(index) names the current choice
  function c:cycle(label, key, list, fmt, tooltip, store)
    store = store or c.store
    local b = FP.Widgets.NewButton(self.frame)
    b:SetSize(COL_W - 10, 22)
    place(b, ROW_H + 2)
    b:SetScript("OnClick", function()
      local s = store()
      s[key] = (s[key] or 1) % #list + 1
      c.apply()
      b:SetText(label .. ": " .. fmt(s[key]))
    end)
    if tooltip then tip(b, tooltip) end
    self.refreshers[#self.refreshers + 1] = function() b:SetText(label .. ": " .. fmt(store()[key] or 1)) end
  end

  -- a slider for a number setting; fmt(value) writes the value
  function c:slider(label, key, min, max, step, fmt, tooltip)
    local sl = FP.Widgets.Slider(self.frame, self.col * (COL_W + 24), self.y, COL_W - 10, label, min, max, step,
      function() return c.store()[key] end,
      function(v) c.store()[key] = v; c.apply() end, fmt, tooltip)
    self.y = self.y - 44
    self.refreshers[#self.refreshers + 1] = function() sl:Refresh() end
  end

  -- a drop-down with a label above it; options is { { text = "..." }, ... }, get() the chosen index, set(index) stores it
  function c:dropdown(label, options, get, set, tooltip)
    local h = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    place(h, 16)
    h:SetText(label)
    local d = FP.Widgets.Dropdown(self.frame, self.col * (COL_W + 24), self.y, COL_W - 10, options, function(i)
      set(i)
      c.apply()
    end, tooltip)
    self.y = self.y - 30
    self.refreshers[#self.refreshers + 1] = function() d:SetSelected(get()) end
    return d
  end

  -- a plain button; the page is refreshed afterwards
  function c:button(text, onClick, tooltip)
    local b = FP.Widgets.NewButton(self.frame)
    b:SetSize(COL_W - 10, 22)
    place(b, ROW_H + 2)
    b:SetText(text)
    b:SetScript("OnClick", function() onClick(); c:refresh() end)
    if tooltip then tip(b, tooltip) end
  end

  function c:refresh()
    for _, f in ipairs(self.refreshers) do f() end
  end
  return c
end

local function routeCheck(c, text, key, tooltip)
  c:check(text, function() return route()[key] end, function(v) route()[key] = v end, tooltip)
end

function S.Create(parent)
  local R = FP.RouteView
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetPoint("TOPLEFT", 8, -(FP.Layout.HEADER_H + 2))
  p:SetPoint("BOTTOMRIGHT", -8, 8)
  p:SetFrameLevel(parent:GetFrameLevel() + 50)
  -- no background of its own: the window's shows, and the farm tab is hidden while this page is open
  p:EnableMouse(true)
  p:Hide()

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -8)
  title:SetText("Settings")

  local back = FP.Widgets.NewButton(p)
  back:SetSize(120, 24)
  back:SetPoint("TOPRIGHT", -14, -8)
  back:SetText("Close settings")
  back:SetScript("OnClick", function() parent.selectTab("farm") end)

  local cats = {}
  local function category(name)
    local c = newCategory(p, name)
    cats[#cats + 1] = c
    return c
  end

  -- ----- Route ---------------------------------------------------------------------------------------
  local c = category("Route")
  c:heading("Minimap")
  routeCheck(c, "Show the route on the minimap", "minimap",
    "Draws the walking loop of the selected area on your minimap. Select an area and press Navigate or Show on map first.")
  routeCheck(c, "Walk the loops over real terrain", "walkLoops", "Orders the stops of a farm area by real walking cost and draws the loop along the walkable path, not straight lines. Needs the Shortest Path Forever addon.")
  c:note(FP.Nav.Installed() and "Shortest Path Forever found." or "Install Shortest Path Forever to enable the real-terrain loops.")
  routeCheck(c, "Mark the stops with dots", "dots", "A dot on every stop that is inside the minimap; the first stop is green.")
  c:cycle("Minimap shape", "shape", R.SHAPES, function(i) return R.SHAPES[i] end,
    "Round or square, so the route is cut off at the edge of your minimap. Pick the one your minimap uses.")
  c:note("The minimap scale is estimated from the zoom level; if the route looks off on a custom minimap, report which one.")
  c:column()
  c:heading("Line")
  c:cycle("Colour", "color", R.COLORS, function(i) return R.COLORS[i].name end, "Colour of the route line.")
  c:cycle("Thickness", "width", R.WIDTHS, function(i) return R.WIDTHS[i] .. " px" end, "Thickness of the route line.")
  c:cycle("Opacity", "alpha", R.ALPHAS, function(i) return string.format("%d%%", R.ALPHAS[i] * 100) end, "How solid the route line is.")
  c:heading("Also draw the route on")
  routeCheck(c, "The world map", "world", "Off by default: the route is then only on the minimap.")

  -- ----- Map areas -----------------------------------------------------------------------------------
  c = category("Map areas")
  c:heading("Farm areas (world map and preview)")
  c:cycle("Fill colour", "fillColor", R.AREA_COLORS, function(i) return R.AREA_COLORS[i].name end,
    "Colour of the inside of the areas. Automatic follows the type of the area (see Colour mode).")
  c:cycle("Fill opacity", "areaFill", R.AREA_FILLS, function(i) return string.format("%d%%", R.AREA_FILLS[i] * 100) end,
    "How strongly the inside of an area is coloured.")
  routeCheck(c, "Draw the outline", "areaEdge", "The edge line of the areas.")
  c:cycle("Border colour", "edgeColor", R.AREA_COLORS, function(i) return R.AREA_COLORS[i].name end,
    "Colour of the border line of the areas. Automatic follows the type of the area.")
  c:cycle("Border thickness", "edgeWidth", R.EDGE_WIDTHS, function(i) return R.EDGE_WIDTHS[i] .. " px" end,
    "Thickness of the bright border line.")
  c:cycle("Border glow", "edgeGlow", R.GLOWS, function(i) return R.GLOWS[i].name end,
    "The soft light around the border.")
  routeCheck(c, "Show labels and numbers", "areaLabels", "Names on the world map and numbers on the preview.")
  routeCheck(c, "Dim zone map behind the window", "backdrop", "Draws a faint, colourless map of the selected zone behind the whole window. Off keeps every page one flat dark colour.")
  c:column()
  c:heading("Colours")
  c:cycle("Colour mode", "areaMode", R.AREA_MODES, function(i) return R.AREA_MODES[i] end,
    "By type: drops yellow, gathering purple, vendors blue. Single colour: every area uses the route colour (Route category). The selected area is always green.")
  c:note("The selected area is always green.")

  -- ----- General -------------------------------------------------------------------------------------
  c = category("General")
  c:heading("Units")
  c:check("Show distances in meters (instead of yards)", function() return FP.Units.IsMetric() end,
    function(v)
      FP.Units.SetMetric(v)
      if FP.UI.frame then FP.UI.RenderDetails() end
    end,
    "The game works in yards. Turn this on to see meters (1 yard = 0.9144 m) in the results.")
  c:heading("Minimap button")
  c:check("Show the Farm & Travel Advisor button on the minimap", function()
      local m = FP.DB.Get().minimap
      return not (m and m.hide)
    end,
    function(v)
      local d = FP.DB.Get()
      d.minimap = d.minimap or {}
      d.minimap.hide = not v
      local icon = LibStub and LibStub("LibDBIcon-1.0", true)
      if icon then
        if v then icon:Show("FarmPlanner") else icon:Hide("FarmPlanner") end
      end
    end,
    "Left-click the button to open the planner, right-click to clear the map marks. Drag it to move it around the minimap.")
  c:heading("Session window")
  c:check("Count quest experience in sessions", function() return FP.DB.Get().countQuestXP == true end,
    function(v) FP.DB.Get().countQuestXP = v or nil end,
    "Off by default: experience from turning in quests is left out of the XP and XP/hour of a session, so only farming counts.")
  c:cycle("Show the session window", "hudMode", FP.Session.HUD_MODES, function(i) return FP.Session.HUD_MODES[i] end,
    "When a session starts: shown when you navigate or start one (close it any time). Always: also shown at login. Never: only /farm hud opens it.",
    function() return FP.DB.Get() end)
  c:heading("Navigation")
  local function status(name, installed) return installed and name or (name .. " (not installed)") end
  c:dropdown("Navigation addon", {
    { text = "Automatic" },
    { text = status("Shortest Path Forever", FP.Nav.Installed() ~= nil) },
    { text = status("TomTom", _G.TomTom ~= nil) },
    { text = "Map pin" },
  }, function() return FP.Nav.Settings().mode end, function(i) FP.Nav.Settings().mode = i end,
    "Who guides you when you press Navigate. Automatic: Shortest Path Forever when it is installed (real terrain, its own tracker and arrow), else TomTom, else the game's map pin. Pick one to use it whenever it is installed.")
  c:check("Navigate to every map pin I place", function() return FP.Nav.Settings().autoPin end,
    function(v) FP.Nav.Settings().autoPin = v end,
    "When on, placing a pin on the world map (Ctrl + click, or the game's own pin) starts navigating to it with the addon chosen above. The session window opens with the way.")
  c:note("Without a pathfinding addon this addon only suggests steps (shown in the Details of the farm window) from straight lines between known points, not walkable paths. For precise navigation install Shortest Path Forever or a similar addon and select it here.", 64)
  c:heading("Tooltips")
  c:check("Show a \"farm here\" line on item tooltips", function() return not FP.DB.Get().noTooltip end,
    function(v) FP.DB.Get().noTooltip = (not v) or nil end,
    "Adds the best known farming spot to item tooltips (hold Shift on an item once to look it up).")

  -- category list on the left
  local buttons = {}
  local function select(i)
    for k, cat in ipairs(cats) do
      cat.frame:SetShown(k == i)
      buttons[k]:SetEnabled(k ~= i)
    end
    cats[i]:refresh()
    p.current = i
  end
  for i, cat in ipairs(cats) do
    local b = FP.Widgets.NewButton(p)
    b:SetSize(LIST_W, 26)
    b:SetPoint("TOPLEFT", 16, -52 - (i - 1) * 30)
    b:SetText(cat.name)
    b:SetScript("OnClick", function() select(i) end)
    buttons[i] = b
  end

  p:SetScript("OnShow", function() select(p.current or 1) end)
  return p
end
