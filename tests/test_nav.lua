-- Navigation: the provider (Shortest Path Forever, TomTom or the map pin), the session that starts on arrival, and the
-- farm loops walked over real terrain.
dofile(ROOT .. "/tests/boot.lua")
local N, Planner = FP.Nav, FP.Planner

print("nav")

local silk = { id = 4306, name = "Silk Cloth" }

local function farmArea()
  return Planner.Find(ZONE["Arathi Highlands"], 4306).areas[1]
end

local function reset()
  N.Cancel()
  FP.Session.Stop(true)
  FP.DB.Get().nav = nil
  _G.ShortestPathForever, _G.TomTom = nil, nil
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Stormwind City"], 0.66, 0.62
end

local function spf(navigate)
  return { API = { version = 2, minor = 18, Navigate = navigate, Cancel = function() return true end,
    WalkPath = function(o, f, to, cb) cb({ waypoints = { f, to }, yards = 7 }) return function() end end } }
end

test("the provider follows the setting and what is installed", function()
  reset()
  eq(N.Provider(), "pin")
  _G.TomTom = { AddWaypoint = function() return {} end }
  eq(N.Provider(), "tomtom")
  _G.ShortestPathForever = spf(function() return true end)
  eq(N.Provider(), "spf", "Automatic prefers Shortest Path Forever")
  ok(N.Precise())
  local nav = FP.DB.Section("nav", {})
  nav.mode = 3
  eq(N.Provider(), "tomtom", "TomTom can be forced")
  nav.mode = 4
  eq(N.Provider(), "pin", "the map pin can be forced")
  ok(not N.Precise())
  nav.mode = 2
  eq(N.Provider(), "spf")
  reset()
end)

test("Go hands the destination to Shortest Path Forever, and falls back when it refuses", function()
  reset()
  local asked
  _G.ShortestPathForever = spf(function(owner, map, x, y, title) asked = { owner = owner, map = map, title = title } return true end)
  local area = farmArea()
  eq(N.Go(area, "Farm Silk"), "Shortest Path Forever")
  eq(asked.owner, "FarmPlanner")
  eq(asked.map, ZONE["Arathi Highlands"])
  _G.ShortestPathForever = spf(function() return false end)
  ok(N.Go(area, "Farm Silk") ~= "Shortest Path Forever", "refused: another way is used")
  reset()
end)

test("cancelling takes a route back even when the first cancel is refused", function()
  reset()
  local owned = false
  local log = {}
  _G.ShortestPathForever = { API = { version = 2, minor = 18,
    Navigate = function() owned = true log[#log + 1] = "nav" return true end,
    Cancel = function() log[#log + 1] = "cancel" if owned then owned = false return true end return false end } }
  N.Go(farmArea(), "x")
  owned = false   -- the route ended or the player took it over: our cancel is refused
  log = {}
  N.Cancel()
  eq(table.concat(log, ","), "cancel,nav,cancel", "it takes the route over and cancels it")
  reset()
end)
test("navigating to a point of the world map opens the session window with the way, and ends on arrival", function()
  reset()
  FP.Session.ShowHUD(true)
  N.StartPoint(ZONE["Arathi Highlands"], 0.5, 0.5)
  ok(N.target and N.target.free, "a free destination is remembered")
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.title:GetText(), "Navigating")
  contains(FarmPlannerHUD.text:GetText(), "Arathi Highlands")
  contains(FarmPlannerHUD.text:GetText(), "not walkable paths")
  PLAYER.map, PLAYER.x, PLAYER.y = ZONE["Arathi Highlands"], 0.5, 0.5
  FP.Session.RefreshHUD()
  eq(N.target, nil, "arriving ends the navigation")
  reset()
end)
test("a map pin the player places is navigated to when the setting is on, but the addon's own pin is not", function()
  reset()
  local nav = FP.DB.Section("nav", {})
  local pin
  local savedMap = _G.C_Map
  _G.C_Map = setmetatable({ GetUserWaypoint = function() return pin end, ClearUserWaypoint = function() end }, { __index = savedMap })
  pin = { uiMapID = ZONE["Arathi Highlands"], position = { x = 0.4, y = 0.6 } }
  nav.autoPin = false
  N.OnUserWaypoint()
  eq(N.target, nil, "off: nothing happens")
  nav.autoPin = true
  N.OnUserWaypoint()
  ok(N.target and N.target.free and N.target.area.tx == 0.4, "on: the pin becomes the destination")
  N.Cancel()
  _G.C_Map = savedMap
  nav.autoPin = false
  reset()
end)
test("while heading to a farm area the session window shows the way there", function()
  reset()
  FP.Session.ShowHUD(true)
  N.Start(farmArea(), silk)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "Farm Silk Cloth")
  contains(FarmPlannerHUD.text:GetText(), "The timer starts when you arrive")
  contains(FarmPlannerHUD.text:GetText(), "Fastest")
  FP.Session.Stop(true)
  reset()
end)
test("when Shortest Path Forever cannot walk the way, the windows fall back to this addon's own steps", function()
  reset()
  local failure
  _G.ShortestPathForever = { API = { version = 2, minor = 18, Navigate = function() return true end, Cancel = function() return true end,
    JourneyState = function() return { failure = failure } end } }
  FP.Session.ShowHUD(true)
  N.StartPoint(ZONE["Arathi Highlands"], 0.5, 0.5)
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "Follow its tracker")
  ok(not FarmPlannerHUD.text:GetText():find("Fastest", 1, true))
  failure = "unreachable"
  FP.Session.RefreshHUD()
  contains(FarmPlannerHUD.text:GetText(), "found no walkable way")
  contains(FarmPlannerHUD.text:GetText(), "Fastest")
  N.Cancel()
  reset()
end)
test("stopping the session also takes the navigation back, but starting a new one does not", function()
  reset()
  local cancelled = 0
  _G.ShortestPathForever = { API = { version = 2, minor = 18, Navigate = function() return true end,
    Cancel = function() cancelled = cancelled + 1 return true end } }
  N.Start(farmArea(), silk)
  FP.Session.Start()
  eq(FP.Session.State(), "running")
  local before = cancelled
  N.Start(farmArea(), silk)   -- replaces the running session
  ok(N.target, "the new navigation is not cancelled by the old session ending")
  eq(FP.Session.State(), "pending")
  FP.Session.Stop(true)
  ok(cancelled > before, "stopping the session cancelled the navigation")
  eq(N.target, nil)
  reset()
end)
test("a different destination takes the old one back first, and a refusal is reported", function()
  reset()
  local log = {}
  _G.ShortestPathForever = { API = { version = 2, minor = 18,
    Navigate = function(owner, map, x, y) log[#log + 1] = "nav " .. x return true end,
    Cancel = function() log[#log + 1] = "cancel" return true end } }
  local a = farmArea()
  local b = { mapId = a.mapId, tx = 0.9, ty = 0.9, x = 0.9, y = 0.9, kind = "drop" }
  N.Go(a, "one")
  N.Go(a, "one again")
  N.Go(b, "two")
  eq(table.concat(log, ","), "nav " .. (a.tx or a.x) .. ",nav " .. (a.tx or a.x) .. ",cancel,nav 0.9", "cancelled only when the place changed")
  _G.ShortestPathForever.API.Navigate = function() return false end
  N.Go(a, "three")
  ok(N.lastError, "the refusal is remembered")
  reset()
end)
test("Start prepares a session that begins on arrival, and a vendor has none", function()
  reset()
  N.Start(farmArea(), silk)
  eq(FP.Session.State(), "pending")
  ok(N.target and N.target.item.id == 4306)
  FP.Session.Stop(true)
  N.Start({ kind = "vendor", mapId = ZONE["Westfall"], x = 0.5, y = 0.5, vendor = { name = "Bob", id = 1 } }, silk)
  eq(FP.Session.State(), nil, "no farming session for a vendor")
  N.Cancel()
  eq(N.target, nil)
  reset()
end)
test("a farm loop is reordered by real walking cost and walked along the paths", function()
  reset()
  FP.DB.Section("route", {}).walkLoops = true
  local function d(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end
  _G.ShortestPathForever = { API = { version = 2, minor = 18,
    EstimateWalks = function(owner, from, targets, cb)
      local costs = {}
      for k, t in ipairs(targets) do costs[k] = d(from, t) end
      cb(costs)
      return function() end
    end,
    WalkPath = function(owner, from, to, cb)
      cb({ waypoints = { from, { map = from.map, x = (from.x + to.x) / 2, y = (from.y + to.y) / 2 + 0.01 }, to }, yards = 1 })
      return function() end
    end } }
  local area = { kind = "drop", mapId = 1, route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 }, { x = 0.5, y = 0.5 } } }
  local done = false
  FP.WalkLoops.Refine(area, function() done = true end)
  ok(done and area.walk, "the loop was refined")
  eq(area.route[1].x, 0.1)
  eq(area.route[2].x, 0.2, "the nearest stop now comes second")
  ok(#area.walk > #area.route, "bends were added")
  eq(area.walk[1].x, 0.1)
  -- the setting can switch it off
  local again = { kind = "drop", mapId = 1, route = { { x = 0.1, y = 0.1 }, { x = 0.9, y = 0.1 }, { x = 0.2, y = 0.1 } } }
  FP.DB.Section("route", {}).walkLoops = false
  FP.WalkLoops.Refine(again, function() error("should not run") end)
  FP.DB.Section("route", {}).walkLoops = true
  reset()
end)

test("pit-stop triggers on full bags, pauses session to visit nearest vendor, and resumes on return", function()
  reset()
  local S = FP.Session
  local savedBags, savedDur = _G.GetContainerNumFreeSlots, _G.GetInventoryItemDurability
  local savedVendors = FP.VendorData

  -- Put the player inside the Arathi Highlands farm area with 1 free bag slot and a nearby vendor
  local area = farmArea()
  PLAYER.map, PLAYER.x, PLAYER.y = area.mapId, area.x, area.y
  FP.VendorData = {
    items = {}, names = {},
    npcs = { [777001] = "Field Repair Bot|a|" .. area.mapId .. ":H0H0" },
  }
  _G.GetContainerNumFreeSlots = function(bag) return bag == 0 and 1 or 0, 0 end
  _G.GetInventoryItemDurability = function() return 100, 100 end

  S.ShowHUD(true)
  S.StartNow(area, 4306, "Silk Cloth")
  eq(S.State(), "running")
  contains(FarmPlannerHUD.pitstop:GetText(), "Pit Stop:")
  ok(FarmPlannerHUD.pitstop:IsShown(), "pit-stop button is shown on HUD")

  -- Clicking Pit Stop pauses the session and routes to the nearest vendor
  FarmPlannerHUD.pitstop:Click()
  eq(S.State(), "paused", "session pauses while travelling to vendor")
  contains(FarmPlannerHUD.pitstop:GetText(), "Return to Farm Loop")

  -- Closing the merchant window flips to returning, and clicking returns to the farm area
  S.OnMerchantClosed()
  FarmPlannerHUD.pitstop:Click()
  contains(FarmPlannerHUD.pitstop:GetText(), "Heading back to farm")

  -- Arrival ticker resumes the session automatically once back in the farm circle
  ADVANCE(1.0)
  eq(S.State(), "running", "session auto-resumes upon returning to the farm area")
  ok(not FarmPlannerHUD.pitstop:IsShown(), "pit-stop button hides once back at farm")

  S.Stop(true)
  FP.VendorData = savedVendors
  _G.GetContainerNumFreeSlots, _G.GetInventoryItemDurability = savedBags, savedDur
  reset()
end)

local passed, failed = test_summary()
if failed > 0 then error(failed .. " test(s) failed") end