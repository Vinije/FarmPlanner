local ADDON, FP = ...

SLASH_FARMPLANNER1 = "/farmplanner"
SLASH_FARMPLANNER2 = "/farm"
SLASH_FARMPLANNER3 = "/fp"

SlashCmdList["FARMPLANNER"] = function(raw)
  raw = (raw or ""):match("^%s*(.-)%s*$")
  local msg = raw:lower()
  if msg == "" or msg == "show" then
    FP.UI.Toggle()
  elseif FP.Plan.Slash(raw) then
    return
  elseif msg == "clear" then
    FP.Map.Clear()
    DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "map marks and waypoint cleared.")
  elseif msg == "debug" then
    local say = function(s) DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. s) end
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("LootInsight")
    say("LootInsight loaded: " .. tostring(loaded) .. ", data available: " .. tostring(FP.Data.IsAvailable()))
    local ok, zones = pcall(FP.Data.GetZones)
    say("zones: " .. (ok and #zones or ("error: " .. tostring(zones))))
    say("vendor data: " .. tostring(FP.VendorData ~= nil) .. ", gather data: " .. tostring(FP.GatherData ~= nil)
      .. ", drop data: " .. tostring(FP.DropData ~= nil))
  elseif msg == "where" then
    local m, x, y = FP.Vendors.PlayerPosition()
    if not m then
      DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "position unknown here.")
    else
      local n = 0
      for _, pts in pairs(FP.Data.GetSpawns(m)) do n = n + #pts end
      DEFAULT_CHAT_FRAME:AddMessage(string.format(FP.PREFIX .. "map %d (%s) at %.1f, %.1f; %d known spawn points on this map.",
        m, FP.Data.ZoneName(m) or "?", x * 100, y * 100, n))
    end
  elseif msg == "path" then
    local ok, lines = pcall(function() return FP.Paths.Status() end)
    if not ok then lines = { "path report failed: " .. tostring(lines) } end
    for _, line in ipairs(lines) do DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. line) end
  elseif msg == "export" then
    FP.Export.Run()
  elseif msg == "hud" then
    FP.Session.ToggleHUD()
  elseif msg == "stop" then
    if not FP.Session.Stop() then DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. "no active session.") end
  elseif msg == "history" then
    FP.History.Toggle()
  elseif msg == "history chat" then
    FP.Session.PrintHistory(5)
  elseif msg == "help" then
    local say = function(s) DEFAULT_CHAT_FRAME:AddMessage(FP.PREFIX .. s) end
    say("/farm  open the window;  /farm <item name or link>  search an item worldwide;  /farm go <item>  guide me to the best spot")
    say("/farm journey  show or hide the journey on screen;  /farm next, /farm back  move between steps;  /farm stopjourney  cancel it;  /farm start  start a session now")
    say("/farm route <place>  fastest way there;  /farm travel  open the Travel tab;  /farm minimap  route display settings;  /farm fav <item>, /farm recent, /farm tooltip, /farm hud, /farm stop, /farm history, /farm clear, /farm export (save your recorded drops to share)")
  else
    FP.Plan.Search(raw)
  end
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
watcher:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
watcher:SetScript("OnEvent", function(_, event)
  FP.Data.Record(event == "PLAYER_TARGET_CHANGED" and "target" or "mouseover")
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  FP.DB.Get()
  self:UnregisterEvent("ADDON_LOADED")

  -- Build the big lookup tables in small slices shortly after login, so the first /farm is instant.
  if C_Timer and C_Timer.After then
    C_Timer.After(10, function()
      FP.Jobs.Run(function()
        FP.Data.Warm()
        FP.Jobs.Yield()
        FP.Data.GetZones()
        FP.Jobs.Yield()
        for _, z in ipairs(FP.Data.GetZones()) do
          FP.Data.GetSpawns(z.id)
          FP.Jobs.Yield()
        end
        FP.Data.GetAllItems()
      end, "Preparing item data...")
    end)
  end

  -- A LibDBIcon button is what One For All collects into its minimap list.
  local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
  local icon = LibStub and LibStub("LibDBIcon-1.0", true)
  if ldb and icon then
    local obj = ldb:NewDataObject("FarmPlanner", {   -- the key stays: it names the saved minimap position
      type = "launcher",
      text = FP.NAME,
      icon = "Interface\\AddOns\\FarmPlanner\\Media\\MinimapLogo.tga",
      OnClick = function(_, button)
        if button == "RightButton" then
          FP.Map.Clear()
        else
          FP.UI.Toggle()
        end
      end,
      OnTooltipShow = function(tt)
        tt:AddLine(FP.NAME)
        tt:AddLine("Left-click: open", 1, 1, 1)
        tt:AddLine("Right-click: clear map marks", 1, 1, 1)
      end,
    })
    local d = FP.DB.Get()
    d.minimap = d.minimap or {}
    icon:Register("FarmPlanner", obj, d.minimap)
  end
end)
