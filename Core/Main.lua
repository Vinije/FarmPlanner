local ADDON_NAME, FP = ...

_G.FP = FP

local function printChat(message)
  DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. message)
end

local function handleDebugCommand()
  printChat("data available: " .. tostring(FP.Data.IsAvailable()))
  local ok, zonesOrError = pcall(FP.Data.GetZones)
  printChat("zones: " .. (ok and #zonesOrError or ("error: " .. tostring(zonesOrError))))
  printChat(string.format(
    "vendor data: %s, gather data: %s, drop data: %s, spawn data: %s",
    tostring(FP.VendorData ~= nil),
    tostring(FP.GatherData ~= nil),
    tostring(FP.DropData ~= nil),
    tostring(FP.SpawnData ~= nil)
  ))
end

local function handleWhereCommand()
  local mapId, x, y = FP.Vendors.PlayerPosition()
  if not mapId then
    printChat("position unknown here.")
    return
  end

  local spawnCount = 0
  for _, points in pairs(FP.Data.GetSpawns(mapId)) do
    spawnCount = spawnCount + #points
  end

  printChat(string.format(
    "map %d (%s) at %.1f, %.1f; %d known spawn points on this map.",
    mapId,
    FP.Data.ZoneName(mapId) or "?",
    x * 100,
    y * 100,
    spawnCount
  ))
end

local function handleHelpCommand()
  printChat("/farm  open the window;  /farm <item>  search an item;  /farm go <item>  navigate to best spot;  /farm shop  farm plan;  /farm lists  manage farm lists")
  printChat("/farm need <qty> <item>, /farm craft <qty> <item>, /farm list, /farm start, /farm minimap, /farm nav, /farm fav <item>, /farm hud, /farm stop, /farm history, /farm clear, /farm export")
end

local SLASH_HANDLERS = {
  [""] = function() FP.UI.Toggle() end,
  show = function() FP.UI.Toggle() end,
  shop = function() FP.UI.ShowShoppingList() end,
  shopping = function() FP.UI.ShowShoppingList() end,
  plan = function() FP.UI.ShowShoppingList() end,
  clear = function()
    FP.Map.Clear()
    printChat("map marks and waypoint cleared.")
  end,
  debug = handleDebugCommand,
  where = handleWhereCommand,
  map = function()
    local ok, lines = pcall(function() return FP.RouteView.Status() end)
    if not ok then lines = { "map report failed: " .. tostring(lines) } end
    for _, line in ipairs(lines) do printChat(line) end
  end,
  nav = function()
    for _, line in ipairs(FP.Nav.Status()) do printChat(line) end
  end,
  export = function() FP.Export.Run() end,
  hud = function() FP.Session.ToggleHUD() end,
  stop = function()
    if not FP.Session.Stop() then printChat("no active session.") end
  end,
  history = function() FP.History.Toggle() end,
  ["history chat"] = function() FP.Session.PrintHistory(5) end,
  help = handleHelpCommand,
}

SLASH_FARMPLANNER1 = "/farmplanner"
SLASH_FARMPLANNER2 = "/farm"
SLASH_FARMPLANNER3 = "/fp"

SlashCmdList["FARMPLANNER"] = function(rawInput)
  local trimmed = (rawInput or ""):match("^%s*(.-)%s*$")
  local command = trimmed:lower()

  local handler = SLASH_HANDLERS[command]
  if handler then
    handler()
    return
  end

  if FP.Plan.Slash(trimmed) then
    return
  end

  FP.Plan.Search(trimmed)
end

local function registerMinimapButton()
  local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
  local icon = LibStub and LibStub("LibDBIcon-1.0", true)
  if not (ldb and icon) then return end

  local dataObject = ldb:NewDataObject("FarmPlanner", {
    type = "launcher",
    text = FP.NAME,
    icon = "Interface\\AddOns\\FarmPlanner\\Media\\Logo.tga",
    OnClick = function(_, button)
      if button == "RightButton" then
        FP.Map.Clear()
      else
        FP.UI.Toggle()
      end
    end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine(FP.NAME)
      tooltip:AddLine("Left-click: open", 1, 1, 1)
      tooltip:AddLine("Right-click: clear map marks", 1, 1, 1)
    end,
  })

  local db = FP.DB.Get()
  db.minimap = db.minimap or {}
  icon:Register("FarmPlanner", dataObject, db.minimap)
end

local function warmDataCaches()
  FP.Jobs.Run(function()
    FP.Data.Warm()
    FP.Jobs.Yield()
    local zones = FP.Data.GetZones()
    FP.Jobs.Yield()
    for _, zone in ipairs(zones) do
      FP.Data.GetSpawns(zone.id)
      FP.Jobs.Yield()
    end
    FP.Data.GetAllItems()
  end, "Preparing item data...")
end

local unitWatcher = CreateFrame("Frame")
unitWatcher:RegisterEvent("PLAYER_TARGET_CHANGED")
unitWatcher:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
unitWatcher:SetScript("OnEvent", function(_, event)
  FP.Data.Record(event == "PLAYER_TARGET_CHANGED" and "target" or "mouseover")
end)

local addonLoader = CreateFrame("Frame")
addonLoader:RegisterEvent("ADDON_LOADED")
addonLoader:SetScript("OnEvent", function(self, _, loadedAddon)
  if loadedAddon ~= ADDON_NAME then return end
  FP.DB.Get()
  self:UnregisterEvent("ADDON_LOADED")

  FP.Compat.After(10, warmDataCaches)
  registerMinimapButton()
end)
