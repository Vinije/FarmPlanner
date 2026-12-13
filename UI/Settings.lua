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

  function c:note(text)
    local n = self.frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    n:SetWidth(COL_W)
    n:SetJustifyH("LEFT")
    place(n, 30)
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

local function journey() return FP.Journey.Settings() end

local function journeyCheck(c, text, key, tooltip)
  c:check(text, function() return journey()[key] end, function(v) journey()[key] = v end, tooltip)
end

function S.Create(parent)
  local R = FP.RouteView
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetPoint("TOPLEFT", 8, -(FP.Layout.HEADER_H + 2))
  p:SetPoint("BOTTOMRIGHT", -8, 8)
  p:SetFrameLevel(parent:GetFrameLevel() + 50)
  -- a fully opaque page: the tooltip texture is partly see-through, and the farm tab must not show behind this one
  local solid = p:CreateTexture(nil, "BACKGROUND")
  solid:SetAllPoints()
  solid:SetColorTexture(FP.Layout.PAGE_BG[1], FP.Layout.PAGE_BG[2], FP.Layout.PAGE_BG[3], 1)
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
  routeCheck(c, "Mark the stops with dots", "dots", "A dot on every stop that is inside the minimap; the first stop is green.")
  c:cycle("Minimap shape", "shape", R.SHAPES, function(i) return R.SHAPES[i] end,
    "Round or square, so the route is cut off at the edge of your minimap. Pick the one your minimap uses.")
  c:note("The minimap scale is estimated from the zoom level; if the route looks off on a custom minimap, report which one.")
  c:column()
  c:heading("Line")
  c:cycle("Colour", "color", R.COLORS, function(i) return R.COLORS[i].name end, "Colour of the route line.")
  c:cycle("Thickness", "width", R.WIDTHS, function(i) return R.WIDTHS[i] .. " px" end, "Thickness of the route line.")
  c:cycle("Opacity", "alpha", R.ALPHAS, function(i) return string.format("%d%%", R.ALPHAS[i] * 100) end, "How solid the route line is.")
  c:heading("Walking path of the journey")
  routeCheck(c, "On the minimap", "pathMinimap", "Draws the real walking path to the current journey step (the road, not a straight line) as a blue line. Needs the Shortest Path Forever addon.")
  routeCheck(c, "On the world map", "pathWorld", "The same path on the world map. Needs the Shortest Path Forever addon.")
  c:note(FP.Paths.API() and "Shortest Path Forever found." or "Install Shortest Path Forever to enable these.")
  c:heading("Also draw the route on")
  routeCheck(c, "The world map", "world", "Off by default: the route is then only on the minimap.")
  routeCheck(c, "The preview in this window", "preview", "Off by default.")

  -- ----- Map areas -----------------------------------------------------------------------------------
  c = category("Map areas")
  c:heading("Farm areas (world map and preview)")
  c:cycle("Fill opacity", "areaFill", R.AREA_FILLS, function(i) return string.format("%d%%", R.AREA_FILLS[i] * 100) end,
    "How strongly the inside of an area is coloured.")
  routeCheck(c, "Draw the outline", "areaEdge", "The edge line of the areas.")
  routeCheck(c, "Show labels and numbers", "areaLabels", "Names on the world map and numbers on the preview.")
  routeCheck(c, "Dim zone map behind the window", "backdrop", "Draws a faint, colourless map of the selected zone behind the whole window. Off keeps every page one flat dark colour.")
  c:column()
  c:heading("Colours")
  c:cycle("Colour mode", "areaMode", R.AREA_MODES, function(i) return R.AREA_MODES[i] end,
    "By type: drops yellow, gathering purple, vendors blue. Single colour: every area uses the route colour (Route category). The selected area is always green.")
  c:note("The selected area is always green.")

  -- ----- Journey -------------------------------------------------------------------------------------
  c = newCategory(p, "Journey", journey, function() FP.JourneyHud.Apply() end)
  cats[#cats + 1] = c
  c:heading("On screen")
  journeyCheck(c, "Show the journey on screen", "enabled", "The panel with the current step, the distance and direction to it, and the buttons. Off: you only get chat messages and the map waypoint.")
  c:cycle("View", "view", { 1, 2 }, function(i) return i == 1 and "one step at a time" or "all steps as a list" end,
    "One step at a time shows only the current step in large text; the list shows every step with the current one highlighted. Click a listed step to jump to it.")
  journeyCheck(c, "Show a hint for each step", "hint", "A line of help such as \"Board the boat at the dock\".")
  journeyCheck(c, "Show the next step", "preview", "A small line with what comes after the current step.")
  c:heading("Following")
  journeyCheck(c, "Set the map waypoint for each step", "waypoint",
    "Marks each step on your map and as the game's navigation point (the TomTom arrow too, if it is installed). Off: only the panel guides you.")
  journeyCheck(c, "Move on automatically when I arrive", "autoAdvance",
    "Off: use the Next button yourself. The farming session then starts when you press the last step's button.")
  c:column()
  c:heading("Position and size")
  c:slider("Horizontal position", "x", -960, 960, 10, function(v) return string.format("%d px", v) end,
    "Pixels right (positive) or left (negative) of the screen centre. You can also drag the panel.")
  c:slider("Distance from the top", "top", 0, 900, 10, function(v) return string.format("%d px", v) end,
    "How far below the top of the screen the panel sits.")
  c:slider("Size", "scale", 0.6, 1.6, 0.1, function(v) return string.format("%d%%", v * 100) end, "Size of the whole panel.")
  c:slider("Opacity", "alpha", 0.3, 1, 0.1, function(v) return string.format("%d%%", v * 100) end, "How see-through the panel is.")
  journeyCheck(c, "Lock the position", "lock", "Stops the panel from being dragged by accident.")
  c:button("Reset position and size", function() FP.JourneyHud.ResetPosition() end, "Back to the top centre at normal size.")

  -- ----- General -------------------------------------------------------------------------------------
  c = category("General")
  c:heading("Units")
  c:check("Show distances in meters (instead of yards)", function() return FP.Units.IsMetric() end,
    function(v)
      FP.Units.SetMetric(v)
      if FP.UI.frame then FP.UI.RenderDetails() end
      if FP.JourneyHud.RefreshInfo then FP.JourneyHud.RefreshInfo() end
    end,
    "The game works in yards. Turn this on to see meters (1 yard = 0.9144 m) in results, the Travel tab and the journey panel.")
  c:heading("Session window")
  c:cycle("Show the session window", "hudMode", FP.Session.HUD_MODES, function(i) return FP.Session.HUD_MODES[i] end,
    "When a session starts: shown when you navigate or start one (close it any time). Always: also shown at login. Never: only /farm hud opens it.",
    function() return FP.DB.Get() end)
  c:heading("Navigation")
  c:cycle("Navigation provider", "mode", FP.Nav.MODES, function(i) return FP.Nav.MODES[i] end,
    "Who plans walks and routes. Automatic: Shortest Path Forever (real terrain paths, its own tracker and arrow) when it is installed, otherwise this addon's built-in straight-line planner. Pick one to force it.",
    function() return FP.Nav.Settings() end)
  c:note(FP.Nav.Installed() and "Shortest Path Forever found." or "Shortest Path Forever is not installed.")
  local function nav() return FP.Nav.Settings() end
  c:check("Let it guide me when I press Navigate", function() return nav().guidance end, function(v) nav().guidance = v end,
    "On: its tracker, arrow and map routes guide you, and this addon's journey panel stays off. Off: this addon's own journey panel guides you.")
  c:check("Show its route in the Travel tab", function() return nav().plan end, function(v) nav().plan = v end,
    "On: the Travel tab shows its plan (real terrain, every flight point and teleport you have) instead of this addon's estimate.")
  c:check("Use real distances for ride times", function() return nav().rideTimes end, function(v) nav().rideTimes = v end,
    "On: rides inside one zone are timed from the real walking distance, not the straight line.")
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
